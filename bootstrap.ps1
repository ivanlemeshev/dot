[CmdletBinding()]
param([switch]$DryRun, [switch]$NoShell, [switch]$UpdatePackages, [switch]$SystemSetup)

$ErrorActionPreference = 'Stop'
$originalLocation = Get-Location

try {
    . (Join-Path $PSScriptRoot 'windows/helpers.ps1')
    . (Join-Path $PSScriptRoot 'windows/toolchains.ps1')
    $consoleMode = Disable-ConsoleQuickEdit
    if ($null -ne $consoleMode) {
        Write-Host 'Console selection pause is disabled during bootstrap.'
    }
    Assert-Windows
    $MiseRoot = $PSScriptRoot
    $env:MISE_CONFIG_DIR = $MiseRoot
    $env:MISE_STATE_DIR = Join-Path $env:LOCALAPPDATA $(if ($SystemSetup) { 'mise/state-system' } else { 'mise/state' })
    Set-Location $MiseRoot

    if ($DryRun) {
        Write-Host 'Bootstrap installs missing packages and skips package upgrades by default.'
        Write-BootstrapStep 'Check package and link changes'
        Update-ProcessPath
        $mise = Find-Mise
        if ($null -eq $mise) { throw 'Install mise before the dry run.' }
        $env:MISE_TRUSTED_CONFIG_PATHS = $MiseRoot
        if ($UpdatePackages) {
            Write-Host 'The update switch also updates the MSYS2 toolchain packages.'
            Invoke-Checked $mise @('bootstrap', 'packages', 'upgrade', '--manager', 'winget', '--dry-run')
        }
        Invoke-Checked $mise @('bootstrap', '--dry-run', '--only', 'packages')
        if (-not (Test-WindowsMsys2)) {
            if (Test-Path -LiteralPath 'C:\msys64') { throw 'C:\msys64 exists but its MSYS2 runtime is incomplete.' }
            Invoke-Checked $mise @('bootstrap', 'packages', 'apply', 'winget:MSYS2.MSYS2', '--dry-run')
        }
        Invoke-Checked $mise @('dot', 'apply', '--dry-run', '--force')
        return
    }

    $target = Join-Path $HOME '.config/mise'
    if ($SystemSetup) {
        if (-not (Test-Administrator)) { throw 'System setup requires an elevated PowerShell.' }
        Update-ProcessPath
        $mise = Find-Mise
        if ($null -eq $mise) { throw 'The mise command is missing.' }
        $env:MISE_TRUSTED_CONFIG_PATHS = $MiseRoot
        Set-RepositoryLink $MiseRoot $target
        Backup-ConflictingDotfiles $mise
        Invoke-Checked $mise @('dot', 'apply', '--yes')
        $systemArguments = @('exec', '--', 'pwsh', '-NoProfile', '-File', (Join-Path $MiseRoot 'windows/configure.ps1'), '-SystemSetup')
        if ($UpdatePackages) { $systemArguments += '-UpdatePackages' }
        Invoke-Checked $mise $systemArguments
        return
    }
    if (Test-Administrator) { throw 'Start bootstrap from a non-administrator PowerShell so WinGet can update user packages.' }
    Repair-MiseStateAccess

    Write-BootstrapStep 'Prepare Windows package manager'
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Install-PackageProvider -Name NuGet -Force -Scope CurrentUser | Out-Null
        Install-Module Microsoft.WinGet.Client -Repository PSGallery -Scope CurrentUser -Force -AllowClobber
        Import-Module Microsoft.WinGet.Client
        Repair-WinGetPackageManager -Force -Latest
    }
    Update-ProcessPath
    Write-BootstrapStep 'Install Git, PowerShell, and mise'
    Install-WinGetPackage 'Git.Git'
    Install-WinGetPackage 'Microsoft.PowerShell'
    Install-WinGetPackage 'jdx.mise'
    $mise = Find-Mise
    if ($null -eq $mise) { throw 'WinGet does not provide a working mise command.' }
    $miseVersion = & $mise --version | Out-String
    if ($miseVersion -notmatch '(\d+\.\d+\.\d+)' -or [version]$Matches[1] -lt [version]'2026.11.1') {
        Update-RequiredPackage 'jdx.mise'
        $mise = Find-Mise
    }
    Invoke-Checked $mise @('--version')

    $miseDirectory = Split-Path -Parent $mise
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    if (($userPath -split ';') -notcontains $miseDirectory) {
        [Environment]::SetEnvironmentVariable('Path', "$miseDirectory;$userPath", 'User')
    }
    $env:PATH = "$miseDirectory;$env:PATH"

    Write-BootstrapStep 'Configure Git and trust mise configuration'
    Set-LocalGitConfig
    Invoke-Checked $mise @('trust', (Join-Path $MiseRoot 'config.toml'))
    if ($UpdatePackages) {
        Write-BootstrapStep 'Update declared system packages'
        Invoke-CheckedWithProgress $mise @('--verbose', 'bootstrap', 'packages', 'upgrade', '--manager', 'winget', '--yes') 'WinGet package update'
    }
    Write-BootstrapStep 'Install missing system packages'
    Invoke-CheckedWithProgress $mise @('--verbose', 'bootstrap', '--yes', '--only', 'packages') 'System package installation'
    Write-BootstrapStep 'Install language tools'
    Invoke-CheckedWithProgress $mise @('--verbose', 'install') 'Language tool installation'
    Write-BootstrapStep 'Prepare terminal palette'
    Invoke-Checked pwsh @('-NoProfile', '-File', (Join-Path $MiseRoot 'scripts/palette.ps1'), 'prepare')
    Write-BootstrapStep 'Apply links and system settings with administrator rights'
    $systemLog = [IO.Path]::GetTempFileName()
    try {
        $runner = Join-Path $MiseRoot 'windows/run-system.ps1'
        $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$runner`"", '-LogPath', "`"$systemLog`"")
        if ($UpdatePackages) { $arguments += '-UpdatePackages' }
        if ($PSBoundParameters.ContainsKey('Verbose')) { $arguments += '-Verbose' }
        $process = Start-Process -FilePath (Get-Process -Id $PID).Path -ArgumentList $arguments -Verb RunAs -WorkingDirectory $MiseRoot -PassThru -WindowStyle Hidden
        Wait-ProcessWithProgress $process 'Windows system configuration' -LogPath $systemLog
    } finally {
        Remove-Item -LiteralPath $systemLog -ErrorAction SilentlyContinue
    }
    $env:MISE_CONFIG_DIR = $target
    Update-ProcessPath
    if ($UpdatePackages) {
        $env:DOTFILES_UPDATE_PACKAGES = '1'
    }
    try {
        Write-BootstrapStep 'Configure Windows tools and settings'
        Invoke-Checked $mise @('run', 'configure')
    } finally {
        Remove-Item Env:DOTFILES_UPDATE_PACKAGES -ErrorAction SilentlyContinue
    }
    Write-BootstrapStep 'Verify the Windows setup'
    Invoke-Checked $mise @('run', 'verify')
    if (-not $NoShell) {
        Restore-ConsoleMode $consoleMode
        $consoleMode = $null
        Invoke-Checked pwsh @('-NoLogo', '-NoExit')
    }
} catch {
    Write-Host "Bootstrap fails: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace
    if (-not $NoShell -and [Environment]::UserInteractive -and -not [Console]::IsInputRedirected) {
        Read-Host 'Press Enter to close this window' | Out-Null
    }
    throw
} finally {
    Restore-ConsoleMode $consoleMode
    Set-Location $originalLocation
}

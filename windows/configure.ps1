param([switch]$SystemSetup, [switch]$UpdatePackages)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'helpers.ps1')
. (Join-Path $PSScriptRoot 'toolchains.ps1')
. (Join-Path $PSScriptRoot 'fonts.ps1')
. (Join-Path $PSScriptRoot 'keyboard.ps1')
. (Join-Path $PSScriptRoot 'terminal.ps1')
Assert-Windows
if ($SystemSetup) {
    if (-not (Test-Administrator)) { throw 'System setup requires an elevated PowerShell.' }
    Update-ProcessPath
    Install-WindowsLua -UpdatePackages:$UpdatePackages
    Install-WindowsCompiler
    Set-CapsLockMapping
    if ($env:WINDOWS_TIMEZONE -and (Get-TimeZone).Id -ne $env:WINDOWS_TIMEZONE) {
        Set-TimeZone -Id $env:WINDOWS_TIMEZONE
    }
    if ($env:MACHINE_NAME -and $env:COMPUTERNAME -ne $env:MACHINE_NAME) {
        Rename-Computer -NewName $env:MACHINE_NAME -Force
        Write-Host 'The computer name changes after the next restart.'
    }
    return
}
if (Test-Administrator) { throw 'Run user configuration from a non-administrator PowerShell.' }
Update-ProcessPath
Write-BootstrapStep 'Check media tools'
$null = Invoke-Checked ffmpeg @('-version')
$null = Invoke-Checked ffprobe @('-version')
Write-BootstrapStep 'Check editor versions'
Assert-EditorVersions -Upgrade
Write-BootstrapStep 'Configure Git, fonts, and editor extensions'
Set-LocalGitConfig
Install-NerdFont
Invoke-Checked gh @('config', 'set', 'editor', 'nvim')
Invoke-Checked gh @('config', 'set', 'pager', 'less')
Invoke-Checked gh @('config', 'set', 'git_protocol', 'ssh', '--host', 'github.com')
Invoke-Checked bat @('cache', '--build')
$extensions = @(& code --list-extensions)
if ($LASTEXITCODE -ne 0) {
    throw 'The VS Code extension list is unavailable.'
}
foreach ($extension in Get-RequiredVSCodeExtensions) {
    if ($extensions -notcontains $extension) {
        Invoke-CheckedWithProgress code @('--install-extension', $extension) "Install VS Code extension $extension"
    }
}
Write-BootstrapStep 'Install and verify global Node.js tools'
foreach ($package in @(
        @{ name = '@openai/codex'; arguments = @() },
        @{ name = '@earendil-works/pi-coding-agent'; arguments = @('--ignore-scripts') }
    )) {
    & npm list --global --depth=0 $package.name *> $null
    $installed = $LASTEXITCODE -eq 0
    if (-not $installed -or $env:DOTFILES_UPDATE_PACKAGES -eq '1') {
        Invoke-CheckedWithProgress npm (@('install', '--global') + $package.arguments + $package.name) "Install $($package.name)"
    }
    Invoke-Checked npm (@('list', '--global', '--depth=0', $package.name))
}
$previousGoBin = $env:GOBIN
try {
    $env:GOBIN = Join-Path $HOME '.local/bin'
    Invoke-CheckedWithProgress go @('install', 'github.com/fullstorydev/grpcurl/cmd/grpcurl@latest') 'Install grpcurl'
} finally {
    $env:GOBIN = $previousGoBin
}
Invoke-CheckedWithProgress julia @('-e', 'using Pkg; Pkg.Apps.add("Runic")') 'Install Runic'

Write-BootstrapStep 'Install and verify Antigravity CLI'
$antigravity = Join-Path $env:LOCALAPPDATA 'agy/bin/agy.exe'
if (-not (Test-Path -LiteralPath $antigravity)) {
    $installer = Join-Path ([IO.Path]::GetTempPath()) "antigravity-install-$PID.ps1"
    try {
        Invoke-WebRequest -Uri 'https://antigravity.google/cli/install.ps1' -OutFile $installer
        Invoke-Checked pwsh @('-NoProfile', '-File', $installer)
    } finally {
        Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
    }
    Update-ProcessPath
}
if (-not (Test-Path -LiteralPath $antigravity)) { throw 'Antigravity CLI is missing.' }
Invoke-Checked $antigravity @('--version')

Write-BootstrapStep 'Configure Windows Terminal'
$terminal = Get-WindowsTerminalSettingsDirectory
if ($null -eq $terminal) {
    throw 'Windows Terminal settings directory is unavailable.'
}
Set-WindowsTerminalSettings $terminal (Join-Path $PSScriptRoot 'terminal/settings.json')

$env:MISE_NVIM_INSTALL = '1'
try {
    Write-BootstrapStep 'Install Neovim plugins'
    Invoke-CheckedWithProgress nvim @('--headless', '-u', 'NONE', '-l', (Join-Path $MiseRoot 'nvim/bootstrap.lua')) 'Install Neovim plugins'
} finally {
    Remove-Item Env:MISE_NVIM_INSTALL -ErrorAction SilentlyContinue
}

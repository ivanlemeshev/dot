$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'helpers.ps1')
. (Join-Path $PSScriptRoot 'toolchains.ps1')
. (Join-Path $PSScriptRoot 'fonts.ps1')
. (Join-Path $PSScriptRoot 'keyboard.ps1')
. (Join-Path $PSScriptRoot 'terminal.ps1')
Assert-Windows
if (-not (Test-Administrator)) {
    throw 'Run Windows configuration from an elevated PowerShell.'
}
Update-ProcessPath
Write-BootstrapStep 'Check media tools'
$null = Invoke-Checked ffmpeg @('-version')
$null = Invoke-Checked ffprobe @('-version')
Write-BootstrapStep 'Check editor versions and install toolchains'
Assert-EditorVersions -Upgrade
Install-WindowsLua -UpdatePackages:($env:DOTFILES_UPDATE_PACKAGES -eq '1')
Install-WindowsCompiler
Write-BootstrapStep 'Configure Git, fonts, keyboard, and editor extensions'
Set-LocalGitConfig
Install-NerdFont
Set-CapsLockMapping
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

Write-BootstrapStep 'Configure Windows Terminal'
$terminal = Get-WindowsTerminalSettingsDirectory
if ($null -eq $terminal) {
    throw 'Windows Terminal settings directory is unavailable.'
}
Set-WindowsTerminalSettings $terminal (Join-Path $PSScriptRoot 'terminal/settings.json')

if ($env:WINDOWS_TIMEZONE -and (Get-TimeZone).Id -ne $env:WINDOWS_TIMEZONE) {
    Set-TimeZone -Id $env:WINDOWS_TIMEZONE
}
if ($env:MACHINE_NAME -and $env:COMPUTERNAME -ne $env:MACHINE_NAME) {
    Rename-Computer -NewName $env:MACHINE_NAME -Force
    Write-Host 'The computer name changes after the next restart.'
}

$env:MISE_NVIM_INSTALL = '1'
try {
    Write-BootstrapStep 'Install Neovim plugins'
    Invoke-CheckedWithProgress nvim @('--headless', '-u', 'NONE', '-l', (Join-Path $MiseRoot 'nvim/bootstrap.lua')) 'Install Neovim plugins'
} finally {
    Remove-Item Env:MISE_NVIM_INSTALL -ErrorAction SilentlyContinue
}

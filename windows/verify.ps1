$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'helpers.ps1')
. (Join-Path $PSScriptRoot 'toolchains.ps1')
. (Join-Path $PSScriptRoot 'keyboard-map.ps1')
. (Join-Path $PSScriptRoot 'terminal.ps1')
Assert-Windows
Update-ProcessPath
$env:MISE_STATE_DIR = Join-Path $env:LOCALAPPDATA 'mise/state'
Assert-WindowsMsys2
Assert-EditorVersions
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
if (-not (Test-Path -LiteralPath $vswhere)) { throw 'Visual Studio Build Tools is missing.' }
$components = @(
    'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
    'Microsoft.VisualStudio.Component.VC.Llvm.Clang',
    'Microsoft.VisualStudio.Component.VC.Llvm.ClangToolset'
)
$compiler = & $vswhere -latest -products '*' -requires $components -property installationPath
if ($LASTEXITCODE -ne 0 -or -not $compiler) { throw 'The Visual Studio C++ compiler or Clang component is missing.' }
$clang = Join-Path $compiler 'VC/Tools/Llvm/bin/clang-cl.exe'
if (-not (Test-Path -LiteralPath $clang)) { $clang = Join-Path $compiler 'VC/Tools/Llvm/x64/bin/clang-cl.exe' }
if (-not (Test-Path -LiteralPath $clang)) { throw 'Visual Studio clang-cl is missing.' }
$clangVersion = & $clang --version | Out-String
if ($LASTEXITCODE -ne 0 -or $clangVersion -notmatch 'clang version (\d+)') { throw 'Cannot read the Visual Studio clang-cl version.' }
if ([int]$Matches[1] -lt 19) { throw 'Visual Studio clang-cl 19 or later is required.' }
if (-not $env:VULKAN_SDK) {
    $env:VULKAN_SDK = [Environment]::GetEnvironmentVariable('VULKAN_SDK', 'Machine')
}
if (-not $env:VULKAN_SDK) {
    $env:VULKAN_SDK = [Environment]::GetEnvironmentVariable('VULKAN_SDK', 'User')
}
if (-not $env:VULKAN_SDK -or -not (Test-Path -LiteralPath (Join-Path $env:VULKAN_SDK 'Include/vulkan/vulkan.h'))) {
    throw 'The Vulkan SDK or its VULKAN_SDK environment variable is missing.'
}
$mise = Find-Mise
if ($null -eq $mise) { throw 'The mise command is missing.' }
Invoke-Checked $mise @('bootstrap', 'packages', 'status', '--missing')
Invoke-Checked $mise @('dot', 'status', '--missing')
foreach ($tool in @('go', 'golangci-lint', 'julia', 'node', 'pnpm', 'python', 'rust', 'uv', 'zig')) {
    Invoke-Checked $mise @('where', $tool)
}
foreach ($command in @('agy', 'git', 'gh', 'code', 'pwsh', 'nvim', 'bat', 'rg', 'fd', 'fzf', 'tree-sitter', 'psmux', 'git-wt', 'oh-my-posh', 'ffmpeg', 'yt-dlp', 'jq', 'less', 'qpdf', 'lua', 'luarocks', 'gcc', 'gdb', 'clang', 'clang-format', 'clang-tidy', 'clangd', 'cmake', 'grpcurl', 'rtk', 'runic', 'codex', 'claude', 'pi')) {
    if (-not (Get-Command $command -ErrorAction SilentlyContinue)) { throw "Required command is missing: $command" }
}
Invoke-Checked $mise @('exec', '--', 'node', '--version')
Invoke-Checked $mise @('exec', '--', 'python', '--version')
Invoke-Checked $mise @('exec', '--', 'go', 'version')
Invoke-Checked $mise @('exec', '--', 'rustc', '--version')
Invoke-Checked lua @('-v')
Invoke-Checked luarocks @('--version')
Invoke-Checked qpdf @('--version')
Invoke-Checked gcc @('--version')
Invoke-Checked clang-format @('--version')
Invoke-Checked ffmpeg @('-version')
Invoke-Checked ffprobe @('-version')
Invoke-Checked pwsh @('-NoProfile', '-Command', '$PSVersionTable.PSVersion.ToString()')
Invoke-Checked nvim @('--version')
Invoke-Checked tree-sitter @('--version')
Invoke-Checked psmux @('-V')
$extensions = @(& code --list-extensions)
if ($LASTEXITCODE -ne 0) { throw 'The VS Code extension list is unavailable.' }
foreach ($extension in Get-RequiredVSCodeExtensions) {
    if ($extensions -notcontains $extension) { throw "Required VS Code extension is missing: $extension" }
}
Invoke-Checked git-wt @('--version')
Invoke-Checked grpcurl @('-version')
Invoke-Checked rtk @('--version')
Invoke-Checked runic @('--help')
Invoke-Checked codex @('--version')
Invoke-Checked claude @('--version')
Invoke-Checked pi @('--version')
Invoke-Checked agy @('--version')
$batTheme = if ($env:DOTFILES_HIGHLIGHT_MODE -eq 'min') { 'custom-min' } else { 'custom' }
if ($env:BAT_THEME -ne $batTheme -or $env:GH_ACCESSIBLE_COLORS -ne '1' -or (Test-Path Env:NO_COLOR) -or (Test-Path Env:GH_COLOR_LABELS)) {
    throw 'The activated terminal color environment is invalid.'
}
$batThemes = @(& bat --list-themes)
if ($batThemes -notcontains 'custom' -or $batThemes -notcontains 'custom-min') { throw 'A custom bat theme is missing.' }
if ((& git config --get color.diff.old) -ne 'red') { throw 'Git does not load the shared color roles.' }
if (-not ((& gh help environment | Out-String).Contains('GH_ACCESSIBLE_COLORS'))) { throw 'GitHub CLI does not support accessible colors.' }
if (-not $env:FZF_DEFAULT_OPTS.StartsWith('--color=16,')) { throw 'fzf does not use the ANSI palette.' }
$map = (Get-Item 'HKLM:\System\CurrentControlSet\Control\Keyboard Layout').GetValue('Scancode Map', $null)
if ($null -eq $map -or -not (Test-ByteArrayEqual $map ([byte[]](Get-CapsLockScancodeMap $map)))) { throw 'Caps Lock does not map to Ctrl.' }
$font = Join-Path $env:LOCALAPPDATA 'Microsoft/Windows/Fonts/JetBrainsMonoNLNerdFontMono-Regular.ttf'
if (-not (Test-Path -LiteralPath $font)) { throw 'The configured Nerd Font is missing.' }
$terminalDirectory = Get-WindowsTerminalSettingsDirectory
if ($null -eq $terminalDirectory) { throw 'Windows Terminal is missing.' }
$terminal = Get-Content (Join-Path $terminalDirectory 'settings.json') -Raw | ConvertFrom-Json
. (Join-Path $MiseRoot 'scripts/palette.ps1')
$shared = Get-Content (Join-Path (Get-PaletteDirectory (Get-PaletteName)) 'windows-terminal.json') -Raw |
    ConvertFrom-Json
$scheme = @($terminal.schemes | Where-Object name -EQ 'custom')
if ($scheme.Count -ne 1) { throw 'The custom Windows Terminal palette is missing or duplicated.' }
foreach ($property in $shared.schemes[0].PSObject.Properties) {
    if ($scheme[0].PSObject.Properties[$property.Name].Value -ne $property.Value) { throw "Windows Terminal palette differs: $($property.Name)" }
}
$env:MISE_NVIM_VERIFY = '1'
try {
    Invoke-Checked nvim @('--headless', '-u', 'NONE', '-l', (Join-Path $MiseRoot 'nvim/bootstrap.lua'))
} finally { Remove-Item Env:MISE_NVIM_VERIFY -ErrorAction SilentlyContinue }
Write-Host 'Windows tools, links, keyboard mapping, colors, and Neovim checks pass.'

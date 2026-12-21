[CmdletBinding()]
param([Parameter(Mandatory)][string]$LogPath, [switch]$UpdatePackages)

$ErrorActionPreference = 'Stop'
$stream = [IO.File]::Open($LogPath, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::ReadWrite)
$writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
$writer.AutoFlush = $true
try {
    $arguments = @{ SystemSetup = $true; NoShell = $true; UpdatePackages = $UpdatePackages }
    if ($PSBoundParameters.ContainsKey('Verbose')) { $arguments.Verbose = $true }
    & (Join-Path (Split-Path -Parent $PSScriptRoot) 'bootstrap.ps1') @arguments *>&1 |
        ForEach-Object { $writer.WriteLine($_.ToString()) }
} catch {
    $writer.WriteLine($_.ToString())
    $writer.WriteLine($_.ScriptStackTrace)
    exit 1
} finally {
    $writer.Dispose()
}

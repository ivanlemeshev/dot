param([Parameter(Mandatory)][string]$UserSid)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'helpers.ps1')
if (-not (Test-Administrator)) { throw 'State access repair requires administrator rights.' }
$sid = [Security.Principal.SecurityIdentifier]::new($UserSid)
$state = Join-Path $env:LOCALAPPDATA 'mise/state'
Invoke-Checked icacls @($state, '/grant', "*$($sid.Value):(OI)(CI)F", '/T', '/Q')

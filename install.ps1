# Autonomous Delivery Mode (ADM) installer for Windows (Windows PowerShell 5.1 or PowerShell 7).
#
#   powershell -ExecutionPolicy Bypass -File install.ps1 [install|update|verify|doctor|uninstall|check-update|rollback|version] [options]
#   powershell -ExecutionPolicy Bypass -File install.ps1 -Help      all actions and options
#
# The installer and the resident updater are one program: skill\adm\tools\adm-update.ps1, which is also installed
# with the skill. This file only runs it for the release folder it sits in. See docs\INSTALL.md.
[CmdletBinding()]
param(
  [Parameter(Position = 0)][string]$Action,
  [switch]$Claude, [switch]$Codex, [switch]$CodexLegacy, [switch]$Force, [switch]$DryRun, [switch]$AllowMajor,
  [switch]$FromRelease, [string]$FromZip, [string]$Sha256, [switch]$Help,
  [string]$HomeDir,
  [string]$TestReleaseSource, [string]$TestFault, [string]$TestGh
)
$engine = Join-Path $PSScriptRoot 'skill\adm\tools\adm-update.ps1'
if (-not (Test-Path -LiteralPath $engine -PathType Leaf)) {
  Write-Output 'ERROR: the package is incomplete or altered (expected skill\adm\tools\adm-update.ps1 next to this script).'
  exit 1
}
$forward = @{} + $PSBoundParameters
& $engine @forward -PackageRoot $PSScriptRoot
exit $LASTEXITCODE

# Autonomous Delivery Mode (ADM) installer for Windows (Windows PowerShell 5.1 or PowerShell 7).
#
#   powershell -ExecutionPolicy Bypass -File install.ps1 [install|update|verify|uninstall] [-Claude] [-Codex]
#                                                       [-CodexLegacy] [-Force] [-DryRun]
#
# It only creates or removes the skill folder "adm" (plus a small marker file inside it) in:
#   Claude Code: %CLAUDE_CONFIG_DIR% or %USERPROFILE%\.claude, then \skills\adm
#   Codex:       %USERPROFILE%\.agents\skills\adm   (or %CODEX_HOME% / %USERPROFILE%\.codex \skills\adm with -CodexLegacy)
# It never edits instruction files, settings, permissions, hooks or MCP configuration, never contacts the network,
# and never touches ADM progress records in your projects. See docs\INSTALL.md.
[CmdletBinding()]
param(
  [Parameter(Position = 0)][ValidateSet('install', 'update', 'verify', 'uninstall')][string]$Action = 'install',
  [switch]$Claude, [switch]$Codex, [switch]$CodexLegacy, [switch]$Force, [switch]$DryRun,
  [string]$HomeDir = $env:USERPROFILE
)
$ErrorActionPreference = 'Stop'
$Dist = 'autonomous-delivery-mode'
$MarkerName = '.adm-install'
$Src = Join-Path $PSScriptRoot 'skill\adm'
$Version = 'unknown'
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'VERSION')) {
  $Version = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'VERSION') -Raw).Trim()
}
if (-not $HomeDir) { Write-Output 'ERROR: no home folder (USERPROFILE is not set).'; exit 1 }

$ClaudeBase = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HomeDir '.claude' }
$CodexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HomeDir '.codex' }
$AgentsSkill = Join-Path $HomeDir '.agents\skills\adm'
$LegacySkill = Join-Path $CodexHome 'skills\adm'
if ($CodexLegacy) { $CodexT = $LegacySkill; $CodexOther = $AgentsSkill } else { $CodexT = $AgentsSkill; $CodexOther = $LegacySkill }
$ClaudeT = Join-Path $ClaudeBase 'skills\adm'

function Get-Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

# "<sha256> <relative path>" lines for every file except the marker, sorted ordinally (same as the shell installer).
# Relative paths are built from item names, not by trimming FullName: a path given in short (8.3) form, such as
# C:\Users\RUNNER~1, and the long form that Get-ChildItem returns would not line up.
function Get-RelFiles([string]$Dir, [string]$Prefix) {
  foreach ($i in @(Get-ChildItem -LiteralPath $Dir -Force)) {
    if ($i.PSIsContainer) { Get-RelFiles $i.FullName "$Prefix$($i.Name)/" } else { "$Prefix$($i.Name)" }
  }
}
function Get-Manifest([string]$Dir) {
  $rels = @(Get-RelFiles $Dir '' | Where-Object { $_ -ne $MarkerName })
  [Array]::Sort($rels, [StringComparer]::Ordinal)
  ($rels | ForEach-Object { "$(Get-Sha (Join-Path $Dir $_)) $_" }) -join "`n"
}
function Get-MarkerLines([string]$Dir, [string]$Key) {
  $m = Join-Path $Dir $MarkerName
  if (-not (Test-Path -LiteralPath $m)) { return @() }
  @(Get-Content -LiteralPath $m | Where-Object { $_.StartsWith("$Key=") } | ForEach-Object { $_.Substring($Key.Length + 1) })
}
function Test-Ours([string]$Dir) { (Get-MarkerLines $Dir 'dist') -contains $Dist }
function Get-Recorded([string]$Dir) { (Get-MarkerLines $Dir 'file') -join "`n" }
function Get-MarkerVersion([string]$Dir) { @(Get-MarkerLines $Dir 'version')[0] }

function Invoke-Step([string]$Text, [scriptblock]$Block) {
  if ($DryRun) { Write-Output "  (dry run) $Text" } else { & $Block | Out-Null }
}
function Backup-Skill([string]$Dir, [string]$Label) {
  $bk = Join-Path $HomeDir (".adm-backups\" + (Get-Date -Format 'yyyyMMdd-HHmmss') + "-$Label")
  Invoke-Step "back up $Dir to $bk" { New-Item -ItemType Directory -Force -Path $bk; Copy-Item -LiteralPath $Dir -Destination $bk -Recurse }
  Write-Output "  backed up $Dir -> $bk\adm"
}
function Write-Marker([string]$Dir, [string[]]$Created) {
  $lines = @('# Autonomous Delivery Mode install marker, written by the installer. Do not edit or delete it:',
    '# update and uninstall use it to recognize this installation and detect local changes.',
    "dist=$Dist", "version=$Version")
  $lines += @($Created | Where-Object { $_ } | ForEach-Object { "created=$_" })
  $lines += @((Get-Manifest $Dir) -split "`n" | ForEach-Object { "file=$_" })
  [IO.File]::WriteAllText((Join-Path $Dir $MarkerName), (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
}

function Test-Source {
  $ok = (Test-Path -LiteralPath (Join-Path $Src 'SKILL.md')) -and (Test-Path -LiteralPath (Join-Path $Src 'agents\openai.yaml')) -and
    (Test-Path -LiteralPath (Join-Path $Src 'references\ADM-SPEC.md')) -and (Test-Path -LiteralPath (Join-Path $Src 'references\ADM-RECORD-FORMAT.md'))
  if ($ok) {
    $ok = ((Get-Content -LiteralPath (Join-Path $Src 'SKILL.md') -Raw) -match '(?m)^disable-model-invocation: true') -and
      ((Get-Content -LiteralPath (Join-Path $Src 'agents\openai.yaml') -Raw) -match '(?m)^\s+allow_implicit_invocation: false')
  }
  if (-not $ok) { Write-Output 'ERROR: the package is incomplete or altered (expected skill\adm next to this script).'; exit 1 }
}

function Install-One([string]$Label, [string]$T) {
  $created = @()
  if (Test-Path -LiteralPath $T) {
    if (-not (Test-Ours $T)) {
      if ($Force) { Backup-Skill $T $Label; Invoke-Step "remove $T" { Remove-Item -LiteralPath $T -Recurse -Force } }
      else {
        Write-Output "REFUSED ${Label}: an 'adm' skill that this package did not install exists at $T."
        Write-Output '  It was left untouched. Inspect it; re-run with -Force to back it up and replace it.'
        return $false
      }
    } else {
      $cur = Get-Manifest $T; $rec = Get-Recorded $T
      if ($cur -ne $rec) {
        if ($Force) { Backup-Skill $T $Label }
        else {
          Write-Output "REFUSED ${Label}: the installed skill at $T has local changes:"
          $a = @($rec -split "`n"); $b = @($cur -split "`n")
          @($a | Where-Object { $b -notcontains $_ }) + @($b | Where-Object { $a -notcontains $_ }) |
            ForEach-Object { ($_ -split ' ', 2)[1] } | Sort-Object -Unique | ForEach-Object { "    $_" }
          Write-Output '  Nothing was overwritten. Keep a copy of your changes, then re-run with -Force (it backs them up first).'
          return $false
        }
      } elseif (($cur -eq (Get-Manifest $Src)) -and ((Get-MarkerVersion $T) -eq $Version)) {
        Write-Output "up to date ${Label}: $T (v$Version)"
        return $true
      }
      $created = @(Get-MarkerLines $T 'created')
      Write-Output "updating ${Label}: v$(Get-MarkerVersion $T) -> v$Version"
      Invoke-Step "remove $T" { Remove-Item -LiteralPath $T -Recurse -Force }
    }
  } else {
    if ($Action -eq 'update') { Write-Output "not installed ${Label}: $T (skipped)"; return $true }
    $p = Split-Path $T -Parent
    while (-not (Test-Path -LiteralPath $p)) { $created += $p; $p = Split-Path $p -Parent }
  }
  Invoke-Step "copy package to $T" {
    New-Item -ItemType Directory -Force -Path (Split-Path $T -Parent)
    Copy-Item -LiteralPath $Src -Destination $T -Recurse
  }
  if ($DryRun) { Write-Output "  (dry run) write $T\$MarkerName" } else { Write-Marker $T $created }
  Write-Output "installed ${Label}: $T (v$Version)"
  return $true
}

function Uninstall-One([string]$Label, [string]$T) {
  if (-not (Test-Path -LiteralPath $T)) { Write-Output "not installed ${Label}: $T"; return $true }
  if (-not (Test-Ours $T)) {
    Write-Output "LEFT UNTOUCHED ${Label}: $T was not installed by this package. Remove it by hand if you want it gone."
    return $false
  }
  if ((Get-Manifest $T) -ne (Get-Recorded $T)) {
    if ($Force) { Backup-Skill $T $Label }
    else { Write-Output "REFUSED ${Label}: $T has local changes. Nothing was removed. Re-run with -Force to back them up and remove it."; return $false }
  }
  $dirs = @(Get-MarkerLines $T 'created')
  Invoke-Step "remove $T" { Remove-Item -LiteralPath $T -Recurse -Force }
  foreach ($d in $dirs) {
    if ($d -and (Test-Path -LiteralPath $d) -and -not (Get-ChildItem -LiteralPath $d -Force)) {
      Invoke-Step "remove empty folder $d" { Remove-Item -LiteralPath $d -Force }
    }
  }
  Write-Output "removed ${Label}: $T"
  return $true
}

# Returns 'missing', 'pass' or 'fail'.
function Verify-One([string]$Label, [string]$T) {
  if (-not (Test-Path -LiteralPath $T)) { Write-Output "-     ${Label}: not installed ($T)"; return 'missing' }
  $script:bad = $false
  function Check([bool]$Ok, [string]$Text) { if ($Ok) { Write-Output "PASS  ${Label}: $Text" } else { Write-Output "FAIL  ${Label}: $Text"; $script:bad = $true } }
  function Read-Text([string]$P) { if (Test-Path -LiteralPath $P) { Get-Content -LiteralPath $P -Raw } else { '' } }
  $ours = Test-Ours $T
  Check $ours 'installed by this package'
  Check ((Read-Text (Join-Path $T 'SKILL.md')) -match '(?m)^disable-model-invocation: true') 'manual-only flag for Claude Code'
  Check ((Read-Text (Join-Path $T 'agents\openai.yaml')) -match '(?m)^\s+allow_implicit_invocation: false') 'manual-only policy for Codex'
  Check ((Read-Text (Join-Path $T 'references\ADM-SPEC.md')) -match '(?m)^version: 1\.') 'bundled specification 1.x present'
  if ($ours) {
    $cur = Get-Manifest $T
    Check ($cur -eq (Get-Recorded $T)) 'no local changes since install'
    if ($cur -eq (Get-Manifest $Src)) { Write-Output "PASS  ${Label}: matches this package (v$Version)" }
    else { Write-Output "INFO  ${Label}: differs from this package (installed v$(Get-MarkerVersion $T), package v$Version); run update" }
  }
  if ($script:bad) { 'fail' } else { 'pass' }
}

switch ($Action) {
  { $_ -in 'install', 'update' } {
    Test-Source
    $doClaude = [bool]$Claude; $doCodex = [bool]$Codex
    if (-not $doClaude -and -not $doCodex) {
      if ($Action -eq 'update') { $doClaude = $true; $doCodex = $true }
      else {
        $doClaude = Test-Path -LiteralPath $ClaudeBase
        $doCodex = (Test-Path -LiteralPath $CodexHome) -or (Test-Path -LiteralPath (Join-Path $HomeDir '.agents'))
      }
      if (-not $doClaude -and -not $doCodex) {
        Write-Output "No Claude Code or Codex configuration found (looked for $ClaudeBase and $CodexHome)."
        Write-Output 'Install a provider first, or choose explicitly with -Claude and/or -Codex.'
        exit 1
      }
    }
    $ok = $true
    if ($doClaude) { $r = Install-One 'claude' $ClaudeT; $r | Where-Object { $_ -isnot [bool] }; if (@($r)[-1] -ne $true) { $ok = $false } }
    if ($doCodex) { $r = Install-One 'codex' $CodexT; $r | Where-Object { $_ -isnot [bool] }; if (@($r)[-1] -ne $true) { $ok = $false } }
    if ($doCodex -and (Test-Path -LiteralPath $CodexOther)) { Write-Output "WARNING: another 'adm' skill exists at $CodexOther; Codex may list two." }
    if ($ok -and $Action -eq 'install' -and -not $DryRun) {
      Write-Output ''
      Write-Output 'Done. Start a NEW session, then type:  /adm <your task>  (Claude Code)  or  $adm <your task>  (Codex).'
    }
    if ($ok) { exit 0 } else { exit 1 }
  }
  'uninstall' {
    $doClaude = [bool]$Claude; $doCodex = [bool]$Codex
    if (-not $doClaude -and -not $doCodex) { $doClaude = $true; $doCodex = $true }
    $ok = $true
    if ($doClaude) { $r = Uninstall-One 'claude' $ClaudeT; $r | Where-Object { $_ -isnot [bool] }; if (@($r)[-1] -ne $true) { $ok = $false } }
    if ($doCodex) { $r = Uninstall-One 'codex' $CodexT; $r | Where-Object { $_ -isnot [bool] }; if (@($r)[-1] -ne $true) { $ok = $false } }
    Write-Output 'ADM progress records in your projects (.adm folders) were not touched.'
    if ($ok) { exit 0 } else { exit 1 }
  }
  'verify' {
    $doClaude = [bool]$Claude; $doCodex = [bool]$Codex
    if (-not $doClaude -and -not $doCodex) { $doClaude = $true; $doCodex = $true }
    $results = @()
    foreach ($pair in @(@($doClaude, 'claude', $ClaudeT), @($doCodex, 'codex', $CodexT))) {
      if ($pair[0]) { $r = @(Verify-One $pair[1] $pair[2]); $r[0..($r.Count - 2)] | Where-Object { $_ }; $results += $r[-1] }
    }
    foreach ($o in @($CodexOther, (Join-Path $ClaudeBase 'commands\adm.md'), (Join-Path $CodexHome 'prompts\adm.md'))) {
      if (Test-Path -LiteralPath $o) { Write-Output "WARN  another 'adm' definition exists at $o (it may compete with this one)" }
    }
    if (-not ($results | Where-Object { $_ -ne 'missing' })) { Write-Output 'VERIFY: FAIL (ADM is not installed)'; exit 1 }
    if ($results -contains 'fail') { Write-Output 'VERIFY: FAIL'; exit 1 }
    Write-Output 'VERIFY: PASS'; exit 0
  }
}

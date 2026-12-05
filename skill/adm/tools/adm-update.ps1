# Autonomous Delivery Mode (ADM) installer and resident updater for Windows (Windows PowerShell 5.1 or PowerShell 7).
#
# As the resident updater (this file inside an installed skill folder, adm\tools\adm-update.ps1):
#   powershell -ExecutionPolicy Bypass -File adm-update.ps1 [ACTION] [-Claude] [-Codex] [-CodexLegacy]
#                                                           [-AllowMajor] [-Force] [-DryRun]
#
#   version                  show the installed versions and where ADM is installed (offline, changes nothing)
#   check-update             show whether a newer official release exists (changes nothing)
#   update                   download the latest official release, verify it, then update every installed copy
#                            (-FromRelease is accepted and means the same)
#   update -FromZip FILE     update from a downloaded release archive (.zip or .tar.gz), checked against the
#                            SHA256SUMS file next to it (or -Sha256 HASH)
#   rollback                 restore the previous version kept by the last update (-DryRun shows what)
#   verify | doctor          check the installation (doctor adds hints about your environment)
#
# As the installer (install.ps1 in a release folder; it runs this file):
#   powershell -ExecutionPolicy Bypass -File install.ps1 [install|update|uninstall|...] [options as above]
#   install (default) and update install from that folder; update -FromRelease and the actions above also work.
#
# It only creates, replaces or removes the skill folder "adm" (with a marker file inside it) in:
#   Claude Code: %CLAUDE_CONFIG_DIR% or %USERPROFILE%\.claude, then \skills\adm
#   Codex:       %USERPROFILE%\.agents\skills\adm   (or %CODEX_HOME% / %USERPROFILE%\.codex \skills\adm with -CodexLegacy)
# and keeps backups in %USERPROFILE%\.adm-backups. It never edits instruction files, settings, permissions, hooks,
# MCP or plugin configuration, and never touches ADM progress records in your projects. Only check-update and update
# use the network, and only to reach the official GitHub repository. Downloaded files are treated as data and never
# executed. After installing, updating or rolling back, start a NEW session.
[CmdletBinding()]
param(
  [Parameter(Position = 0)]
  [ValidateSet('install', 'update', 'verify', 'doctor', 'uninstall', 'check-update', 'rollback', 'version')][string]$Action,
  [switch]$Claude, [switch]$Codex, [switch]$CodexLegacy, [switch]$Force, [switch]$DryRun, [switch]$AllowMajor,
  [switch]$FromRelease, [string]$FromZip, [string]$Sha256, [switch]$Help,
  [string]$HomeDir = $env:USERPROFILE,
  # Set by install.ps1: run as the installer for that release folder. Without it, this is the resident updater.
  [string]$PackageRoot,
  # Test-only parameters, used by tests/test_install.py. They are never read from the environment.
  [string]$TestReleaseSource, [string]$TestFault, [string]$TestGh, [switch]$TestBlockNetwork
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$Dist = 'autonomous-delivery-mode'
$MarkerName = '.adm-install'
# The official release source is fixed here on purpose. No environment variable or project file can change it.
$RepoSlug = 'Darjjj/autonomous-delivery-mode'
$OfficialApi = "https://api.github.com/repos/$RepoSlug/releases/latest"
$OfficialDl = "https://github.com/$RepoSlug/releases/download"
$KeepPrevious = 2
if ($PackageRoot) {
  $Mode = 'package'; $Trouble = 'docs\TROUBLESHOOTING.md'; $Me = 'powershell -ExecutionPolicy Bypass -File install.ps1'
  if (-not $Action) { $Action = 'install' }
} else {
  $Mode = 'resident'; $Trouble = "https://github.com/$RepoSlug/blob/main/docs/TROUBLESHOOTING.md"
  $Me = "powershell -ExecutionPolicy Bypass -File `"$PSCommandPath`""
  if (-not $Action) { $Action = 'version' }
  if ($Action -in 'install', 'uninstall') {
    Write-Output "The resident updater only checks, updates and rolls back ADM. To $Action, run install.ps1 from a release"
    Write-Output "folder (see https://github.com/$RepoSlug#quick-start)."
    exit 2
  }
  if ($Action -eq 'update' -and -not $FromZip) { $FromRelease = [switch]$true }
}

if ($Help) {
  foreach ($line in @(Get-Content -LiteralPath $PSCommandPath | Select-Object -Skip 1)) {
    if ($line -notmatch '^#') { break }
    $line -replace '^# ?', ''
  }
  exit 0
}
# Prints everything a function returned except its last item, then exits with that last item.
# Runs a release function, printing its output as it comes, and exits with the number it returned.
function Invoke-AndExit([scriptblock]$Block) { $rc = 1; & $Block | ForEach-Object { if ($_ -is [int]) { $rc = $_ } else { $_ } }; exit $rc }
function Stop-Usage([string]$Text) { Write-Output $Text; Write-Output "Run $Me -Help for the options."; exit 2 }
if ($FromRelease -or $FromZip) {
  if ($Action -ne 'update') { Stop-Usage '-FromRelease and -FromZip only work with: update' }
  if ($FromRelease -and $FromZip) { Stop-Usage 'Use either -FromRelease or -FromZip, not both.' }
}
if ($Sha256) {
  if ($Sha256 -notmatch '^[0-9a-fA-F]{64}$') { Stop-Usage '-Sha256 must be a 64-character hexadecimal SHA-256 hash.' }
  $Sha256 = $Sha256.ToLowerInvariant()
}
# Test-only options work only when the test suite also sets ADM_UPDATER_TEST=1. While any is active, the run says
# TEST MODE and never reports anything as verified.
$TestMode = $false
# The test suite may also name its release source in ADM_UPDATER_TEST_RELEASE_SOURCE, honored only together with
# ADM_UPDATER_TEST=1 and under the same rules as -TestReleaseSource (loopback only, TEST MODE).
if (-not $TestReleaseSource -and $env:ADM_UPDATER_TEST_RELEASE_SOURCE) {
  if ($env:ADM_UPDATER_TEST -eq '1') { $TestReleaseSource = $env:ADM_UPDATER_TEST_RELEASE_SOURCE }
  else { Write-Output 'NOTE: ADM_UPDATER_TEST_RELEASE_SOURCE is ignored outside the test suite; the official release source is used.' }
}
if ($TestReleaseSource -or $TestFault -or $TestGh -or $TestBlockNetwork) {
  if ($env:ADM_UPDATER_TEST -ne '1') { Stop-Usage 'Test-only options are refused outside the test suite (they need ADM_UPDATER_TEST=1).' }
  $TestMode = $true
  Write-Output 'TEST MODE: test-only options are active; nothing this run reports counts as verification.'
}
if ($TestReleaseSource -and $TestReleaseSource -notmatch '^http://(127\.0\.0\.1|localhost):[0-9]{1,5}$') {
  # Loopback only: the test hook can never point the updater at another host.
  Stop-Usage '-TestReleaseSource accepts only http://127.0.0.1:PORT or http://localhost:PORT (tests only).'
}

# Relative paths are resolved against the current folder once, here. .NET calls use the process folder, which can
# differ from PowerShell's current location, so every path below is absolute.
$Cwd = (Get-Location -PSProvider FileSystem).ProviderPath
[Environment]::CurrentDirectory = $Cwd
function Get-Full([string]$P) { if ([IO.Path]::IsPathRooted($P)) { [IO.Path]::GetFullPath($P) } else { [IO.Path]::GetFullPath((Join-Path $Cwd $P)) } }
if (-not $HomeDir) { Write-Output 'ERROR: no home folder (USERPROFILE is not set).'; exit 1 }
$HomeDir = Get-Full $HomeDir
$Version = 'unknown'
if ($Mode -eq 'package') {
  $PackageRoot = Get-Full $PackageRoot
  $Src = Join-Path $PackageRoot 'skill\adm'
  if (Test-Path -LiteralPath (Join-Path $PackageRoot 'VERSION')) { $Version = (Get-Content -LiteralPath (Join-Path $PackageRoot 'VERSION') -Raw).Trim() }
} else {
  $Src = Split-Path $PSScriptRoot -Parent
  $mv = @(Get-Content -LiteralPath (Join-Path $Src '.adm-install') -ErrorAction SilentlyContinue | Where-Object { $_.StartsWith('version=') })
  if ($mv.Count) { $Version = $mv[0].Substring(8) }
}
$ClaudeBase = Get-Full $(if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HomeDir '.claude' })
$CodexHome = Get-Full $(if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $HomeDir '.codex' })
$AgentsSkill = Join-Path $HomeDir '.agents\skills\adm'
$LegacySkill = Join-Path $CodexHome 'skills\adm'
if ($CodexLegacy) { $CodexT = $LegacySkill; $CodexOther = $AgentsSkill } else { $CodexT = $AgentsSkill; $CodexOther = $LegacySkill }
$ClaudeT = Join-Path $ClaudeBase 'skills\adm'
$Backups = Join-Path $HomeDir '.adm-backups'
function Get-Label([string]$T) { if ($T -eq $ClaudeT) { 'claude' } elseif ($T -eq $AgentsSkill) { 'codex' } else { 'codex-legacy' } }

# -- helpers ----------------------------------------------------------------------------------------------------
function Get-Sha([string]$Path) { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }

# "<sha256> <relative path>" lines for every file except the marker, sorted ordinally (same as the shell installer).
# Relative paths are built from item names, not by trimming FullName: a path given in short (8.3) form, such as
# C:\Users\RUNNER~1, and the long form that Get-ChildItem returns would not line up.
# A link or junction inside the folder is listed as "link <path>" and never followed, so it shows up as a change
# instead of being read (or copied) through.
$script:LinkTag = '?link?'
function Get-RelFiles([string]$Dir, [string]$Prefix) {
  foreach ($i in @(Get-ChildItem -LiteralPath $Dir -Force)) {
    if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { "$script:LinkTag$Prefix$($i.Name)" }
    elseif ($i.PSIsContainer) { Get-RelFiles $i.FullName "$Prefix$($i.Name)/" } else { "$Prefix$($i.Name)" }
  }
}
function Get-Manifest([string]$Dir, [switch]$FilesOnly) {
  $rels = @(Get-RelFiles $Dir '' | Where-Object { $_ -ne $MarkerName -and -not ($FilesOnly -and $_.StartsWith($script:LinkTag)) })
  $keys = @($rels | ForEach-Object { $_.Replace($script:LinkTag, '') })
  $items = [string[]]$rels; [Array]::Sort([string[]]$keys, $items, [StringComparer]::Ordinal)
  ($items | ForEach-Object {
    if ($_.StartsWith($script:LinkTag)) { "link $($_.Substring($script:LinkTag.Length))" } else { "$(Get-Sha (Join-Path $Dir $_)) $_" }
  }) -join "`n"
}
function Get-MarkerLines([string]$Dir, [string]$Key) {
  $m = Join-Path $Dir $MarkerName
  if (-not (Test-Path -LiteralPath $m -PathType Leaf)) { return @() }
  @(Get-Content -LiteralPath $m | Where-Object { $_.StartsWith("$Key=") } | ForEach-Object { $_.Substring($Key.Length + 1) })
}
function Test-Ours([string]$Dir) { (Get-MarkerLines $Dir 'dist') -contains $Dist }
# The recorded manifest, sorted by path like Get-Manifest. The 1.0.0 PowerShell installer wrote its marker in culture
# order (not ordinal), so the order on disk differs between installers and versions.
function Get-Recorded([string]$Dir) {
  [string[]]$lines = @(Get-MarkerLines $Dir 'file')
  if (-not $lines.Count) { return '' }
  [string[]]$keys = @($lines | ForEach-Object { ($_ -split ' ', 2)[-1] })
  [Array]::Sort($keys, $lines, [StringComparer]::Ordinal)
  $lines -join "`n"
}
function Get-MarkerVersion([string]$Dir) { @(Get-MarkerLines $Dir 'version')[0] }
# Entries are checked without following links, so a dangling link or junction is still seen.
function Test-Entry([string]$P) { try { $null = [IO.File]::GetAttributes($P); $true } catch { $false } }
function Test-Link([string]$P) { try { ([IO.File]::GetAttributes($P) -band [IO.FileAttributes]::ReparsePoint) -ne 0 } catch { $false } }
function Read-Text([string]$P) { if (Test-Path -LiteralPath $P -PathType Leaf) { Get-Content -LiteralPath $P -Raw } else { '' } }
function Get-SpecVersion([string]$Dir) {
  $m = [regex]::Match((Read-Text (Join-Path $Dir 'references\ADM-SPEC.md')), '(?m)^version: ([0-9][0-9.]*)')
  if ($m.Success) { $m.Groups[1].Value } else { '' }
}
function Get-Major([string]$V) { $m = [regex]::Match([string]$V, '^[0-9]+'); if ($m.Success) { [int]$m.Value } else { 0 } }
function Test-VersionLower([string]$A, [string]$B) { # $A lower than $B (numeric X.Y.Z)
  $pa = @(([string]$A).Split('.')); $pb = @(([string]$B).Split('.'))
  for ($i = 0; $i -lt 3; $i++) {
    $x = 0; $y = 0
    if ($i -lt $pa.Count) { $m = [regex]::Match($pa[$i], '^[0-9]+'); if ($m.Success) { $x = [int]$m.Value } }
    if ($i -lt $pb.Count) { $m = [regex]::Match($pb[$i], '^[0-9]+'); if ($m.Success) { $y = [int]$m.Value } }
    if ($x -lt $y) { return $true }; if ($x -gt $y) { return $false }
  }
  $false
}
# A new major version (1.x -> 2.x) can change the rules for new tasks. 0.x versions were never stable releases.
function Test-MajorChange([string]$Old, [string]$New) { ((Get-Major $Old) -ge 1) -and ((Get-Major $Old) -ne (Get-Major $New)) }
$script:Summary = @()
function Add-Note([string]$Text) { $script:Summary += "  $Text" }
function Test-Fault([string]$Name) { $TestFault -and ($TestFault -eq $Name) }
# Release text is data: print it without control characters, so it cannot drive the terminal.
function Get-Clean([string]$Text) { $Text -replace '[\x00-\x08\x0B-\x1F\x7F]', '' }

# Deletes a folder tree. A link or junction is removed as a link: what it points to is never deleted.
function Remove-Tree([string]$P) {
  if (-not (Test-Entry $P)) { return }
  if (Test-Link $P) { [IO.Directory]::Delete($P); return }
  foreach ($e in [IO.Directory]::GetFileSystemEntries($P)) {
    $a = [IO.File]::GetAttributes($e)
    if (($a -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
      if (($a -band [IO.FileAttributes]::Directory) -ne 0) { [IO.Directory]::Delete($e) } else { [IO.File]::Delete($e) }
    } elseif (($a -band [IO.FileAttributes]::Directory) -ne 0) { Remove-Tree $e }
    else { [IO.File]::SetAttributes($e, [IO.FileAttributes]::Normal); [IO.File]::Delete($e) }
  }
  [IO.Directory]::Delete($P)
}

# Creates a new, uniquely named folder "<parent>\<prefix><date-time>-NN<suffix>" and returns its path.
function New-UniqueDir([string]$Parent, [string]$Prefix, [string]$Suffix) {
  [void][IO.Directory]::CreateDirectory($Parent)
  $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')
  for ($n = 1; $n -lt 1000; $n++) {
    $d = Join-Path $Parent ('{0}{1}-{2:D2}{3}' -f $Prefix, $stamp, $n, $Suffix)
    if (Test-Entry $d) { continue }
    try { [void](New-Item -ItemType Directory -Path $d); return $d } catch { if (-not (Test-Entry $d)) { throw } }
  }
  throw "could not create a unique folder in $Parent"
}

# Returns '' when the folder is a valid adm skill, otherwise the first problem.
function Test-Skill([string]$Dir) {
  foreach ($f in 'SKILL.md', 'agents\openai.yaml', 'references\ADM-SPEC.md', 'references\ADM-RECORD-FORMAT.md') {
    if (-not (Test-Path -LiteralPath (Join-Path $Dir $f) -PathType Leaf)) { return "missing $($f -replace '\\', '/')" }
  }
  $skill = Read-Text (Join-Path $Dir 'SKILL.md')
  if ($skill -notmatch '(?m)^name: adm\s*$') { return 'SKILL.md is not the adm skill' }
  if ($skill -notmatch '(?m)^disable-model-invocation: true') { return 'the manual-only flag for Claude Code is missing' }
  if ((Read-Text (Join-Path $Dir 'agents\openai.yaml')) -notmatch '(?m)^\s+allow_implicit_invocation: false') { return 'the manual-only policy for Codex is missing' }
  if (-not (Get-SpecVersion $Dir)) { return 'the specification has no version' }
  if (@(Get-ChildItem -LiteralPath $Dir -Recurse -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count) { return 'it contains links or junctions' }
  ''
}
function Test-Source {
  $why = Test-Skill $Src
  if ($why) { Write-Output "ERROR: the package is incomplete or altered (expected skill\adm next to this script): $why"; exit 1 }
}

function Write-Marker([string]$Dir, [string[]]$Created, [string]$Ver) {
  $lines = @('# Autonomous Delivery Mode install marker, written by the installer. Do not edit or delete it:',
    '# update and uninstall use it to recognize this installation and detect local changes.',
    "dist=$Dist", "version=$Ver")
  $lines += @($Created | Where-Object { $_ } | ForEach-Object { "created=$_" })
  # Same line order as the 1.0.0 PowerShell installer wrote (this exact statement sorts in culture order), so a 1.0.0
  # installer still recognizes the copy, for example after a rollback to it. Comparisons don't depend on the order.
  $rels = @(Get-RelFiles $Dir '' | Where-Object { $_ -ne $MarkerName })
  [Array]::Sort($rels, [StringComparer]::Ordinal)
  $lines += @($rels | ForEach-Object { "file=$(Get-Sha (Join-Path $Dir $_)) $_" })
  [IO.File]::WriteAllText((Join-Path $Dir $MarkerName), (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding $false))
}

function Copy-Checked([string]$From, [string]$Dest) { # copies the regular files of a folder and checks them
  [void][IO.Directory]::CreateDirectory($Dest)
  foreach ($r in @(Get-RelFiles $From '')) {
    if ($r.StartsWith($script:LinkTag)) { continue }
    $to = Join-Path $Dest $r
    [void][IO.Directory]::CreateDirectory((Split-Path $to -Parent))
    [IO.File]::Copy((Join-Path $From $r), $to)
  }
  if ((Get-Manifest $From -FilesOnly) -ne (Get-Manifest $Dest -FilesOnly)) { throw "the copy in $Dest does not match $From" }
}
function Test-ValidCopy([string]$D) { (Test-Entry $D) -and -not (Test-Link $D) -and (Test-Ours $D) -and ((Get-Manifest $D) -eq (Get-Recorded $D)) }
# Backups of edited or foreign copies are never deleted automatically. A failed backup is removed again.
function Backup-Forced([string]$Dir, [string]$Label) {
  if ($DryRun) { Write-Output "  (dry run) back up $Dir to $Backups\"; return }
  $bk = $null
  try { $bk = New-UniqueDir $Backups '' "-$Label"; Copy-Checked $Dir (Join-Path $bk 'adm') }
  catch {
    if ($bk) { try { Remove-Tree $bk } catch {} }
    Write-Output "ERROR ${Label}: the backup of $Dir failed ($($_.Exception.Message)). Nothing was changed."; $script:BackupOk = $false; return
  }
  $links = @(Get-RelFiles $Dir '' | Where-Object { $_.StartsWith($script:LinkTag) } | ForEach-Object { $_.Substring($script:LinkTag.Length) })
  if ($links.Count) { Write-Output "  note: links inside $Dir were not backed up (what they point to is outside it): $($links -join ' ')" }
  Write-Output "  backed up $Dir -> $bk\adm"
}
function Save-Previous([string]$Dir, [string]$Label) { # the copy that rollback restores
  $d = New-UniqueDir (Join-Path $Backups "previous\$Label") '' ''
  try { Copy-Checked $Dir (Join-Path $d 'adm') } catch { try { Remove-Tree $d } catch {}; throw }
}
function Get-PreviousDirs([string]$Label) { # newest first
  $root = Join-Path $Backups "previous\$Label"
  if (-not (Test-Path -LiteralPath $root -PathType Container)) { return @() }
  $names = @(Get-ChildItem -LiteralPath $root -Directory -Force | Where-Object { $_.Name -match '^[0-9]{8}-[0-9]{6}-[0-9]+$' } | ForEach-Object { $_.Name })
  [Array]::Sort($names, [StringComparer]::Ordinal); [Array]::Reverse($names)
  @($names | ForEach-Object { Join-Path $root $_ })
}
function Limit-Previous([string]$Label) { # keep the newest intact copies; damaged ones don't count
  $n = 0
  foreach ($d in @(Get-PreviousDirs $Label)) {
    if ($n -lt $KeepPrevious -and (Test-ValidCopy (Join-Path $d 'adm'))) { $n++ } else { Remove-Tree $d }
  }
}
function Get-NewestPrevious([string]$Label) { # the newest intact kept copy, or ''
  foreach ($d in @(Get-PreviousDirs $Label)) { if (Test-ValidCopy (Join-Path $d 'adm')) { return $d } }
  ''
}

# Staging happens next to the provider's skills folder (for example ~\.claude\.adm-staging-...), never inside it,
# so no provider can discover a second "adm" skill while an update is in progress. Same parent folder, so the
# final step is a rename on one volume.
function Get-StageRoot([string]$T) {
  $skills = Split-Path $T -Parent
  try {
    $it = Get-Item -LiteralPath $skills -Force -ErrorAction Stop
    if ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) {
      $tg = @($it.Target)[0]
      if ($tg) {
        if (-not [IO.Path]::IsPathRooted($tg)) { $tg = Join-Path (Split-Path $skills -Parent) $tg }
        return (Split-Path ([IO.Path]::GetFullPath($tg)) -Parent)
      }
    }
  } catch {}
  Split-Path $skills -Parent
}
function New-Stage([string]$T) {
  $d = New-UniqueDir (Get-StageRoot $T) '.adm-staging-' ''
  [IO.File]::WriteAllText((Join-Path $d '.adm-staging'), "target=$T`n")
  $d
}
function Clear-Stale([string]$T, [string]$Label) {
  try { Clear-StaleCore $T $Label }
  catch { Write-Output "WARNING ${Label}: could not clean up after an interrupted update ($($_.Exception.Message)); it was left as it is." }
}
function Clear-StaleCore([string]$T, [string]$Label) { # finish or remove what an interrupted run left behind
  $root = Get-StageRoot $T
  if (-not (Test-Path -LiteralPath $root -PathType Container)) { return }
  foreach ($s in @(Get-ChildItem -LiteralPath $root -Directory -Force -Filter '.adm-staging-*')) {
    $sent = Join-Path $s.FullName '.adm-staging'
    if (-not (Test-Path -LiteralPath $sent -PathType Leaf)) { continue }
    if ((Get-Content -LiteralPath $sent | Where-Object { $_ -eq "target=$T" }).Count -eq 0) { continue }
    if ($DryRun) { Write-Output "  (dry run) clean up the interrupted update at $($s.FullName)"; continue }
    $old = Join-Path $s.FullName 'old'
    if ((Test-Path -LiteralPath $old -PathType Container) -and (Test-Ours $old)) {
      if (-not (Test-Entry $T)) {
        try { [IO.Directory]::Move($old, $T) } catch {
          Write-Output "WARNING ${Label}: an interrupted update left the previous copy in $old and it could not be put back; it was kept."; continue
        }
        Write-Output "recovered ${Label}: an interrupted update had moved the installed copy aside; it was put back at $T"
      } elseif (-not (Test-ValidCopy $T)) {
        Write-Output "WARNING ${Label}: an interrupted update left the previous copy in $old, and $T is not intact; both were kept."
        Write-Output "  Run 'rollback', or move $old back to $T yourself. See $Trouble#an-update-was-interrupted"
        continue
      }
    }
    Remove-Tree $s.FullName
  }
}

# Runs $Body (a Deploy-One or Uninstall-One call) for target $T under an exclusive lock folder next to the skills
# folder. A first install, whose folders don't exist yet, and a dry run need no lock.
function Invoke-Locked([scriptblock]$LockedBody, [string]$LockTarget, [string]$LockLabel) {
  $lockRoot = Get-StageRoot $LockTarget
  if ($DryRun -or -not (Test-Path -LiteralPath $lockRoot -PathType Container)) { & $LockedBody; return }
  $lockDir = Join-Path $lockRoot ".adm-lock-$LockLabel"
  try { [void](New-Item -ItemType Directory -Path $lockDir -ErrorAction Stop) }
  catch {
    $lockStale = $false
    try { $lockStale = (Get-Item -LiteralPath $lockDir -Force -ErrorAction Stop).LastWriteTime -lt (Get-Date).AddMinutes(-60) } catch {}
    if ($lockStale) {
      Remove-Tree $lockDir; [void](New-Item -ItemType Directory -Path $lockDir)
      Write-Output "  note: removed a lock older than an hour that an interrupted run left behind ($lockDir)"
    } else {
      Write-Output "REFUSED ${LockLabel}: another installer or updater run is working on $LockTarget (lock: $lockDir)."
      Write-Output '  Nothing was changed. Try again when it has finished; if none is running, remove that folder.'
      Add-Note "${LockLabel}: refused (another run is active)"; $script:DeployOk = $false; return
    }
  }
  try { & $LockedBody } finally { try { [IO.Directory]::Delete($lockDir) } catch {} }
}
function Undo-Created([string[]]$Created) { # removes, if empty, the parent folders a failed fresh install created
  foreach ($d in $Created) {
    if ($d -and (Test-Path -LiteralPath $d -PathType Container) -and -not (Get-ChildItem -LiteralPath $d -Force)) { try { [IO.Directory]::Delete($d) } catch {} }
  }
}
function Show-Refused-Changes([string]$Label, [string]$T, [string]$Rec, [string]$Cur) {
  Write-Output "REFUSED ${Label}: the installed skill at $T has local changes:"
  $a = @($Rec -split "`n"); $b = @($Cur -split "`n")
  @($a | Where-Object { $b -notcontains $_ }) + @($b | Where-Object { $a -notcontains $_ }) |
    ForEach-Object { ($_ -split ' ', 2)[1] } | Sort-Object -Unique | ForEach-Object { "    $_" }
  Write-Output '  Nothing was overwritten. Keep a copy of your changes, then re-run with -Force (it backs them up first).'
  Write-Output "  See $Trouble#update-refused-local-changes"
}

# Installs, updates or rolls back one provider through a staged swap. Mode: install | update | rollback.
# The existing copy stays in place until the new one is complete and checked. Any failure leaves the previous copy
# installed. Sets $script:DeployOk.
$script:ConsumeAfter = ''
function Deploy-One([string]$Label, [string]$T, [string]$From, [string]$Ver, [string]$Mode) {
  $script:DeployOk = $false
  $created = @(); $keep = $false; $old = ''
  Clear-Stale $T $Label
  if (Test-Link $T) {
    Write-Output "REFUSED ${Label}: $T is a symbolic link or junction. The installer does not write through links."
    Write-Output '  Nothing was changed. Remove the link yourself (that does not delete what it points to), then re-run.'
    Write-Output "  See $Trouble#the-skill-folder-is-a-link"
    Add-Note "${Label}: refused (the skill folder is a link)"; return
  }
  if (Test-Entry $T) {
    if (-not (Test-Ours $T)) {
      if ($Force) { $script:BackupOk = $true; Backup-Forced $T $Label; if (-not $script:BackupOk) { return } }
      else {
        Write-Output "REFUSED ${Label}: an 'adm' skill that this package did not install exists at $T."
        Write-Output '  It was left untouched. Inspect it; re-run with -Force to back it up and replace it.'
        Write-Output "  See $Trouble#refused-an-adm-skill-that-this-package-did-not-install"
        Add-Note "${Label}: refused (not installed by this package)"; return
      }
    } else {
      $old = Get-MarkerVersion $T; $cur = Get-Manifest $T; $rec = Get-Recorded $T
      if ($cur -ne $rec) {
        if ($Force) { $script:BackupOk = $true; Backup-Forced $T $Label; if (-not $script:BackupOk) { return } }
        else { Show-Refused-Changes $Label $T $rec $cur; Add-Note "${Label}: refused (local changes)"; return }
      } else {
        if ($Mode -ne 'rollback' -and $old -eq $Ver -and $cur -eq (Get-Manifest $From)) {
          Write-Output "up to date ${Label}: $T (v$Ver)"; Add-Note "${Label}: up to date (v$Ver)"; $script:DeployOk = $true; return
        }
        $keep = $true
      }
      $created = @(Get-MarkerLines $T 'created')
      if ($Mode -ne 'rollback') {
        $specOld = Get-SpecVersion $T; $specNew = Get-SpecVersion $From
        if ((Test-MajorChange $old $Ver) -or ((Get-Major $specOld) -ne (Get-Major $specNew))) {
          if (-not $AllowMajor) {
            Write-Output "REFUSED ${Label}: v$Ver is a new MAJOR version (installed: v$old, specification $specOld -> $specNew)."
            Write-Output '  Major versions can change the rules for new tasks. Read the compatibility notes, then re-run with -AllowMajor.'
            Write-Output "  See $Trouble#major-version-updates"
            Add-Note "${Label}: refused (major version needs -AllowMajor)"; return
          }
        }
        if (Test-VersionLower $Ver $old) {
          Write-Output "WARNING ${Label}: this is a DOWNGRADE from v$old to v$Ver. To return to the version kept by the last update, use 'rollback'."
        }
      }
      if ($Mode -eq 'rollback') { Write-Output "rolling back ${Label}: v$old -> v$Ver" } else { Write-Output "updating ${Label}: v$old -> v$Ver" }
    }
  } else {
    if ($Mode -eq 'update') { Write-Output "not installed ${Label}: $T (skipped)"; Add-Note "${Label}: not installed (skipped)"; $script:DeployOk = $true; return }
    if ($Mode -eq 'rollback') { $created = @(Get-MarkerLines $From 'created') }
    else {
      $p = Split-Path $T -Parent
      while ($p -and -not (Test-Path -LiteralPath $p)) { $created += $p; $p = Split-Path $p -Parent }
    }
  }
  if ($DryRun) {
    Write-Output "  (dry run) stage v$Ver in $(Get-StageRoot $T)\.adm-staging-..., check it, then swap it into $T"
    Add-Note "${Label}: dry run (v$Ver)"; $script:DeployOk = $true; return
  }
  $stg = $null; $why = ''
  try {
    [void][IO.Directory]::CreateDirectory((Split-Path $T -Parent))
    $stg = New-Stage $T
    $new = Join-Path $stg 'new'
    Copy-Item -LiteralPath $From -Destination $new -Recurse
    $m = Join-Path $new $MarkerName
    if (Test-Path -LiteralPath $m) { Remove-Item -LiteralPath $m -Force }
    Write-Marker $new $created $Ver
    if ((Get-Manifest $new) -ne (Get-Manifest $From)) { $why = 'the copied files do not match the source' }
    elseif ((Get-Manifest $new) -ne (Get-Recorded $new)) { $why = 'the marker does not match the files' }
    else { $why = Test-Skill $new }
  } catch { $why = "preparing the files failed: $($_.Exception.Message)" }
  if ($why) {
    if ($stg) { try { Remove-Tree $stg } catch {} }
    if (-not $keep -and -not $old) { Undo-Created $created }
    Write-Output "FAILED ${Label}: could not prepare v$Ver ($why). The installed copy was not changed."
    Add-Note "${Label}: FAILED ($why); installed copy unchanged"; return
  }
  if (Test-Fault "stage:$Label") { Write-Output '(test) simulated interruption after staging'; exit 9 }
  if ($keep) {
    try { Save-Previous $T $Label } catch {
      try { Remove-Tree $stg } catch {}
      Write-Output "FAILED ${Label}: could not keep a copy of the installed version in $Backups\previous. Nothing was changed."
      Add-Note "${Label}: FAILED (backup); installed copy unchanged"; return
    }
  }
  $oldDir = Join-Path $stg 'old'
  if (Test-Entry $T) {
    try { [IO.Directory]::Move($T, $oldDir) } catch {
      try { Remove-Tree $stg } catch {}
      Write-Output "FAILED ${Label}: could not move the installed copy aside ($($_.Exception.Message)). It was not changed."
      Add-Note "${Label}: FAILED (swap); installed copy unchanged"; return
    }
    if (Test-Fault "after-move-old:$Label") { Write-Output '(test) simulated interruption during the swap'; exit 9 }
    $moved = $false
    if (-not (Test-Fault "swap:$Label")) { try { [IO.Directory]::Move($new, $T); $moved = $true } catch {} }
    if (-not $moved) {
      try {
        [IO.Directory]::Move($oldDir, $T); try { Remove-Tree $stg } catch {}
        Write-Output "FAILED ${Label}: could not put v$Ver in place. The previous version was restored."
        Add-Note "${Label}: FAILED; previous version restored"
      } catch {
        Write-Output "FAILED ${Label}: could not put v$Ver in place, and restoring failed. Your previous copy is in $oldDir."
        Write-Output "  Run this installer's 'rollback' or 'install' to repair it. See $Trouble#an-update-was-interrupted"
        Add-Note "${Label}: FAILED; previous copy kept in $oldDir"
      }
      return
    }
  } else {
    try { [IO.Directory]::Move($new, $T) } catch {
      try { Remove-Tree $stg } catch {}
      Undo-Created $created
      Write-Output "FAILED ${Label}: could not put v$Ver in place ($($_.Exception.Message))."; Add-Note "${Label}: FAILED"; return
    }
  }
  try { Remove-Tree $stg } catch { Write-Output "  note: could not remove the staging folder $stg; the next run cleans it up." }
  if ($script:ConsumeAfter) { try { Remove-Tree $script:ConsumeAfter } catch {}; $script:ConsumeAfter = '' }
  if ($keep) { try { Limit-Previous $Label } catch {} }
  if ($Mode -eq 'rollback') { Write-Output "rolled back ${Label}: $T (v$Ver)"; Add-Note "${Label}: rolled back v$old -> v$Ver" }
  elseif ($old) { Write-Output "installed ${Label}: $T (v$Ver)"; Add-Note "${Label}: updated v$old -> v$Ver" }
  else { Write-Output "installed ${Label}: $T (v$Ver)"; Add-Note "${Label}: installed v$Ver" }
  $script:DeployOk = $true
}

function Uninstall-One([string]$Label, [string]$T) {
  $script:DeployOk = $false
  Clear-Stale $T $Label
  if (-not (Test-Entry $T)) { Write-Output "not installed ${Label}: $T"; $script:DeployOk = $true; return }
  if (Test-Link $T) {
    Write-Output "LEFT UNTOUCHED ${Label}: $T is a symbolic link or junction. Remove the link by hand if you want it gone."; return
  }
  if (-not (Test-Ours $T)) {
    Write-Output "LEFT UNTOUCHED ${Label}: $T was not installed by this package. Remove it by hand if you want it gone."; return
  }
  if ((Get-Manifest $T) -ne (Get-Recorded $T)) {
    if ($Force) { $script:BackupOk = $true; Backup-Forced $T $Label; if (-not $script:BackupOk) { return } }
    else { Write-Output "REFUSED ${Label}: $T has local changes. Nothing was removed. Re-run with -Force to back them up and remove it."; return }
  }
  $dirs = @(Get-MarkerLines $T 'created')
  if ($DryRun) { Write-Output "  (dry run) remove $T" }
  else { try { Remove-Tree $T } catch { Write-Output "FAILED ${Label}: could not remove $T completely ($($_.Exception.Message))."; return } }
  # The lock sits in a folder that may be removed next.
  $ownLock = Join-Path (Get-StageRoot $T) ".adm-lock-$Label"
  if (-not $DryRun -and (Test-Path -LiteralPath $ownLock -PathType Container)) { try { [IO.Directory]::Delete($ownLock) } catch {} }
  foreach ($d in $dirs) {
    if ($d -and (Test-Path -LiteralPath $d -PathType Container) -and -not (Get-ChildItem -LiteralPath $d -Force)) {
      if ($DryRun) { Write-Output "  (dry run) remove empty folder $d" } else { Remove-Item -LiteralPath $d -Force }
    }
  }
  Write-Output "removed ${Label}: $T"
  $script:DeployOk = $true
}

# Returns 'missing', 'pass' or 'fail' as the last output line.
function Verify-One([string]$Label, [string]$T) {
  if (-not (Test-Entry $T)) { Write-Output "-     ${Label}: not installed ($T)"; return 'missing' }
  $script:bad = $false
  function Check([bool]$Ok, [string]$Text) { if ($Ok) { Write-Output "PASS  ${Label}: $Text" } else { Write-Output "FAIL  ${Label}: $Text"; $script:bad = $true } }
  if (Test-Link $T) { Write-Output "WARN  ${Label}: $T is a symbolic link or junction; update and uninstall will not work through it" }
  $ours = Test-Ours $T
  Check $ours 'installed by this package'
  Check ((Read-Text (Join-Path $T 'SKILL.md')) -match '(?m)^disable-model-invocation: true') 'manual-only flag for Claude Code'
  Check ((Read-Text (Join-Path $T 'agents\openai.yaml')) -match '(?m)^\s+allow_implicit_invocation: false') 'manual-only policy for Codex'
  Check ((Read-Text (Join-Path $T 'references\ADM-SPEC.md')) -match '(?m)^version: 1\.') 'bundled specification 1.x present'
  if ($ours) {
    $cur = Get-Manifest $T
    Check ($cur -eq (Get-Recorded $T)) 'no local changes since install'
    Write-Output "INFO  ${Label}: installed v$(Get-MarkerVersion $T), specification $(Get-SpecVersion $T)"
    if ($Mode -eq 'package') {
      if ($cur -eq (Get-Manifest $Src)) { Write-Output "PASS  ${Label}: matches this package (v$Version)" }
      else { Write-Output "INFO  ${Label}: differs from this package (installed v$(Get-MarkerVersion $T), package v$Version); run update" }
    }
    if (-not "$(Get-MarkerVersion $T)".StartsWith('1.0.') -and -not ((Test-Path -LiteralPath (Join-Path $T 'tools\adm-update.ps1')) -and (Test-Path -LiteralPath (Join-Path $T 'tools\adm-update.sh')))) {
      Write-Output "WARN  ${Label}: the resident updater (tools\adm-update.ps1, tools\adm-update.sh) is missing"
    }
  }
  if ($script:bad) { 'fail' } else { 'pass' }
}

# -- Claude Code plugin detection ---------------------------------------------------------------------------------
# Reads provider files only (no network, no provider CLI). They are Claude Code internals, not a stable interface,
# so anything unexpected means "could not check". The installer never edits, disables or removes a plugin install.
function Get-PluginInfo {
  $f = Join-Path $ClaudeBase 'plugins\installed_plugins.json'
  if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return $null }
  try { $j = (Get-Content -LiteralPath $f -Raw) | ConvertFrom-Json } catch { return $null }
  $holder = if ($j.PSObject.Properties['plugins']) { $j.plugins } else { $j }
  $prop = @($holder.PSObject.Properties | Where-Object { $_.Name -like 'adm@*' })[0]
  if (-not $prop) { return $null }
  $entry = @($prop.Value)[0]
  $info = [ordered]@{ Key = $prop.Name; Version = [string]$entry.version; Path = [string]$entry.installPath; IsAdm = $false; Disabled = $false; AutoUpdate = $false }
  if ($info.Path -and ((Read-Text (Join-Path $info.Path 'adm\references\ADM-SPEC.md')) -match 'Autonomous Delivery Mode')) { $info.IsAdm = $true }
  $sf = Join-Path $ClaudeBase 'settings.json'
  if (Test-Path -LiteralPath $sf -PathType Leaf) {
    try {
      $st = (Get-Content -LiteralPath $sf -Raw) | ConvertFrom-Json
      if ($st.enabledPlugins -and $st.enabledPlugins.PSObject.Properties[$info.Key] -and $st.enabledPlugins.($info.Key) -eq $false) { $info.Disabled = $true }
      $mkt = $info.Key.Substring(4)
      if ($st.extraKnownMarketplaces -and $st.extraKnownMarketplaces.PSObject.Properties[$mkt] -and $st.extraKnownMarketplaces.$mkt.autoUpdate -eq $true) { $info.AutoUpdate = $true }
    } catch {}
  }
  [pscustomobject]$info
}
function Show-PluginReport([string]$ScriptVersion) {
  $pl = Get-PluginInfo
  if (-not $pl) { return }
  $v = if ($pl.Version) { $pl.Version } else { 'unknown' }
  if (-not $pl.IsAdm) { Write-Output "WARN  another Claude Code plugin named adm is installed ($($pl.Key)); it competes for /adm." }
  elseif ($ScriptVersion) {
    Write-Output "WARN  ADM is also installed as a Claude Code plugin ($($pl.Key) v$v; script copy v$ScriptVersion). Keep one."
    Write-Output '      /adm runs the script copy; /adm:adm runs the plugin copy. They update separately.'
    if ($pl.Version -and $pl.Version -ne $ScriptVersion) { Write-Output "WARN  version mismatch: plugin copy v$($pl.Version), script copy v$ScriptVersion" }
  } else {
    Write-Output "INFO  claude: installed as a Claude Code plugin ($($pl.Key) v$v), not by this installer. Use /adm:adm."
    Write-Output "      Update (your decision): claude plugin marketplace update $($pl.Key.Substring(4)), then claude plugin update $($pl.Key)."
    Write-Output "      Uninstall: claude plugin uninstall $($pl.Key)"
  }
  if ($pl.Disabled) { Write-Output "INFO  the plugin $($pl.Key) is installed but disabled." }
  if ($pl.AutoUpdate) { Write-Output "WARN  auto-update is on for the marketplace of $($pl.Key): the plugin may update without asking, against ADM's update policy. Turn it off under /plugin > Marketplaces." }
}
function Show-VersionMismatch {
  $v1 = if ((Test-Entry $ClaudeT) -and (Test-Ours $ClaudeT)) { Get-MarkerVersion $ClaudeT } else { '' }
  $v2 = if ((Test-Entry $CodexT) -and (Test-Ours $CodexT)) { Get-MarkerVersion $CodexT } else { '' }
  if ($v1 -and $v2 -and $v1 -ne $v2) { Write-Output "WARN  version mismatch: Claude Code has v$v1, Codex has v$v2. Run update so both use the same version." }
}
function Get-FmVersion([string]$File) { $m = [regex]::Match((Read-Text $File), '(?m)^version: ([0-9][0-9.]*)'); if ($m.Success) { $m.Groups[1].Value } else { '' } }
function Show-Version {
  if ($Mode -eq 'resident') { Write-Output "ADM resident updater in $Src" } else { Write-Output "ADM package v$Version" }
  $any = $false
  foreach ($t in @($ClaudeT, $AgentsSkill, $LegacySkill)) {
    if (-not (Test-Entry $t)) { continue }
    $any = $true
    $how = if (Test-Ours $t) { "script install v$(Get-MarkerVersion $t)" } else { 'not installed by this installer' }
    Write-Output "  $(Get-Label $t): $t ($how)"
    $ad = [regex]::Match((Read-Text (Join-Path $t 'SKILL.md')), '(?m)^# ADM adapter v([0-9][0-9.]*)')
    Write-Output "    adapter $(if ($ad.Success) { $ad.Groups[1].Value }), spec $(Get-SpecVersion $t), record format $(Get-FmVersion (Join-Path $t 'references\ADM-RECORD-FORMAT.md')), commands $(Get-FmVersion (Join-Path $t 'references\ADM-COMMANDS.md'))"
  }
  $pl = Get-PluginInfo
  if ($pl -and $pl.IsAdm) { $any = $true; Write-Output "  claude plugin: $($pl.Key) v$(if ($pl.Version) { $pl.Version } else { 'unknown' }) (/adm:adm)" }
  if (-not $any) { Write-Output '  ADM is not installed in the standard locations.' }
  Show-VersionMismatch
  Write-Output 'Nothing was changed (offline).'
}
function Test-OnPath([string]$Name) { [bool](Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue) }
function Show-Detection {
  Write-Output 'Looking for Claude Code and Codex:'
  $c = @(); if (Test-Path -LiteralPath $ClaudeBase -PathType Container) { $c += "$ClaudeBase exists" }
  if (Test-OnPath 'claude') { $c += "'claude' command on PATH" }
  if ($c.Count) { Write-Output "  Claude Code: $($c -join '; ')" } else { Write-Output "  Claude Code: not found (no $ClaudeBase folder, no 'claude' command)" }
  $x = @(); if (Test-Path -LiteralPath $CodexHome -PathType Container) { $x += "$CodexHome exists" }
  if (Test-Path -LiteralPath (Join-Path $HomeDir '.agents') -PathType Container) { $x += "$(Join-Path $HomeDir '.agents') exists" }
  if (Test-OnPath 'codex') { $x += "'codex' command on PATH" }
  if ($x.Count) { Write-Output "  Codex:       $($x -join '; ')" } else { Write-Output "  Codex:       not found (no $CodexHome or $(Join-Path $HomeDir '.agents') folder, no 'codex' command)" }
}
function Show-DoctorHints {
  Write-Output ''
  Write-Output 'Environment hints:'
  Show-Detection | ForEach-Object { "  $_" }
  foreach ($t in @($ClaudeT, $AgentsSkill, $LegacySkill)) {
    $l = Get-Label $t; $root = Get-StageRoot $t
    if (Test-Path -LiteralPath $root -PathType Container) {
      foreach ($s in @(Get-ChildItem -LiteralPath $root -Directory -Force -Filter '.adm-staging-*')) {
        if (Test-Path -LiteralPath (Join-Path $s.FullName '.adm-staging')) {
          Write-Output "  - An interrupted update left $($s.FullName). Run install or update again to finish or clean it up ($Trouble#an-update-was-interrupted)."
        }
      }
    }
    $prev = @(Get-PreviousDirs $l)
    if ($prev.Count -and (Test-Path -LiteralPath (Join-Path $prev[0] 'adm'))) { Write-Output "  - ${l}: a previous version (v$(Get-MarkerVersion (Join-Path $prev[0] 'adm'))) is kept for 'rollback'." }
  }
  foreach ($o in '.claude\skills\adm', '.claude\commands\adm.md', '.agents\skills\adm') {
    if (Test-Entry (Join-Path $Cwd $o)) { Write-Output "  - This folder has $o`: in this project it takes over a bare /adm (`$adm in Codex). With the Claude Code plugin, /adm:adm still reaches ADM." }
  }
  if ((Read-Text (Join-Path $CodexHome 'config.toml')) -match '(?m)^\[plugins\."adm@') {
    Write-Output "  - Codex has a plugin named adm configured in $(Join-Path $CodexHome 'config.toml'); ADM ships no Codex plugin, so it was installed from elsewhere."
  }
  Write-Output "  - Codex on Windows: its default sandbox can block reading skill files; if `$adm stops because it cannot read the specification, see $Trouble#codex-on-windows-blocks-every-read."
  Write-Output '  - ADM never changes permission modes. Avoid bypass modes (for example --dangerously-skip-permissions, or Codex''s'
  Write-Output '    full-access/no-approval modes) with ADM: they remove the runtime safety net ADM relies on (docs\LIMITATIONS.md).'
  Write-Output '  - After installing or updating, start a NEW session: open sessions keep the version they loaded.'
}

# -- releases ---------------------------------------------------------------------------------------------------
function Show-OfflineHint {
  Write-Output '  Offline path: on any connection, download autonomous-delivery-mode-v<version>.zip and SHA256SUMS from'
  Write-Output "  https://github.com/$RepoSlug/releases/latest into one folder, then run:"
  Write-Output "    $Me update -FromZip <folder>\autonomous-delivery-mode-v<version>.zip"
}
# Downloads $Url to $Out. Sets $script:GetOk.
function Invoke-Get([string]$Url, [string]$Out) {
  $script:GetOk = $false
  if ($TestBlockNetwork) { Write-Output "TEST MODE: blocked network request to $Url. Nothing was changed."; return }
  try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
  if (-not $TestReleaseSource -and -not $Url.StartsWith('https://')) { Write-Output "ERROR: refusing a non-HTTPS URL: $Url"; return }
  try {
    $resp = Invoke-WebRequest -Uri $Url -OutFile $Out -UseBasicParsing -TimeoutSec 120 -MaximumRedirection 5 -PassThru `
      -Headers @{ 'User-Agent' = 'adm-installer'; 'Accept' = 'application/vnd.github+json' }
    $final = $null
    try { $final = $resp.BaseResponse.ResponseUri } catch {}
    if (-not $final) { try { $final = $resp.BaseResponse.RequestMessage.RequestUri } catch {} }
    if (-not $TestReleaseSource -and $final -and $final.Scheme -ne 'https') {
      Remove-Item -LiteralPath $Out -Force -ErrorAction SilentlyContinue
      Write-Output "ERROR: the download was redirected to a non-HTTPS address ($final). Nothing was changed."; return
    }
    $script:GetOk = $true; return
  } catch {
    $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch {}
    $body = ''; try { $body = [string]$_.ErrorDetails.Message } catch {}
    if (($code -eq 403 -or $code -eq 429) -and $body -match 'rate limit') {
      Write-Output "ERROR: GitHub's API rate limit was reached (about 60 checks per hour without signing in). Nothing was changed."
      Write-Output "  Try again later. See $Trouble#update-cannot-reach-github"
    } elseif ($code -eq 404) { Write-Output "ERROR: not found on GitHub (HTTP 404): $Url. Nothing was changed."; return }
    elseif ($code) { Write-Output "ERROR: the download failed (HTTP $code): $Url. Nothing was changed. See $Trouble#update-cannot-reach-github" }
    else {
      Write-Output "ERROR: could not reach GitHub (offline, proxy or firewall?): $(Get-Clean $_.Exception.Message)"
      Write-Output "  Nothing was changed. See $Trouble#update-cannot-reach-github"
    }
    Show-OfflineHint
  }
}
# Sets $script:RelTag / $script:RelVer, or returns $false.
function Get-Latest([string]$Tmp) {
  $api = if ($TestReleaseSource) { "$TestReleaseSource/releases/latest" } else { $OfficialApi }
  $out = Join-Path $Tmp 'latest.json'
  Invoke-Get $api $out
  if (-not $script:GetOk) { $script:LatestOk = $false; return }
  try { $j = (Get-Content -LiteralPath $out -Raw) | ConvertFrom-Json } catch { Write-Output 'ERROR: GitHub returned something that is not release information. Nothing was changed.'; $script:LatestOk = $false; return }
  $tag = [string]$j.tag_name
  if ($tag -notmatch '^v[0-9]+\.[0-9]+\.[0-9]+$') { Write-Output "ERROR: the latest release has an unexpected tag ($(Get-Clean $tag)). Nothing was changed."; $script:LatestOk = $false; return }
  if ($j.draft -eq $true -or $j.prerelease -eq $true) { Write-Output 'ERROR: the release offered as latest is a draft or pre-release; only stable releases are installed. Nothing was changed.'; $script:LatestOk = $false; return }
  $script:RelTag = $tag; $script:RelVer = $tag.Substring(1); $script:LatestOk = $true
}
function Get-AssetUrl([string]$Name) { if ($TestReleaseSource) { "$TestReleaseSource/download/$script:RelTag/$Name" } else { "$OfficialDl/$script:RelTag/$Name" } }

function Test-Checksum([string]$Archive, [string]$Name, [string]$Sums) { # sets $script:Checks; returns via $script:SumOk
  $script:SumOk = $false
  $actual = Get-Sha $Archive
  if ($Sha256) { $expected = $Sha256; $from = '-Sha256' }
  else {
    if (-not (Test-Path -LiteralPath $Sums -PathType Leaf)) {
      Write-Output "REFUSED: no SHA256SUMS file next to $Archive, so the archive cannot be verified. Nothing was changed."
      Write-Output '  Download SHA256SUMS from the same release into the same folder, or pass -Sha256 <hash>.'; return
    }
    $expected = ''
    foreach ($line in (Get-Content -LiteralPath $Sums)) {
      $parts = $line.Trim() -split '\s+', 2
      if ($parts.Count -eq 2 -and $parts[1].TrimStart('*') -eq $Name) { $expected = $parts[0].ToLowerInvariant(); break }
    }
    $from = 'SHA256SUMS'
    if (-not $expected) { Write-Output "REFUSED: SHA256SUMS has no entry for $Name. Nothing was changed."; return }
  }
  if ($actual -ne $expected) {
    Write-Output "REFUSED: checksum mismatch for $Name (expected $expected, got $actual)."
    Write-Output "  The download is corrupt or has been tampered with. Nothing was changed. See $Trouble#checksum-mismatch"; return
  }
  $script:Checks = "SHA-256 checksum matched ($from)"; $script:SumOk = $true
}

# Releases from this version on are built in CI with a GitHub artifact attestation.
$FirstAttested = '1.0.1'
# Official archives published before attestations existed, by SHA-256. An archive that claims an older version must
# be one of these, so a doctored archive can't avoid the attestation rule by calling itself an old version.
$PreAttested = @{ '1.0.0' = 'fdbef15f8fa8e9b34573c04e10d1973dafd01533e650543ad53150f1ab4c70a4' }
function Test-PreAttested([string]$Archive, [string]$Ver) { # sets $script:PreOk
  $script:PreOk = $true
  if (-not (Test-VersionLower $Ver $FirstAttested)) { return }
  $d = Get-Sha $Archive
  if ($PreAttested[$Ver] -eq $d) { return }
  Write-Output "REFUSED: this archive says it is v$Ver, but it is not the official v$Ver archive (unknown SHA-256 $d). Nothing was changed."
  Write-Output "  See $Trouble#attestation-failed"
  $script:PreOk = $false
}
# When gh can query GitHub: a release that should have an attestation must have one that verifies, otherwise the
# update is aborted. When gh is missing or can't query, that is disclosed.
function Test-Attestation([string]$Archive, [string]$Ver) {
  $script:AttOk = $true
  $gh = ''
  if ($TestGh) { if ($TestGh -ne 'none') { $gh = $TestGh } }
  elseif ($TestReleaseSource) { $script:Checks += '; attestation NOT CHECKED (test release source)'; return }
  elseif (Test-OnPath 'gh') { $gh = 'gh' }
  if (-not $gh) {
    Write-Output 'NOTE: attestation not checked: the GitHub CLI (gh) is not installed. Integrity rests on the checksum over HTTPS.'
    $script:Checks += '; attestation NOT CHECKED (gh not installed)'; return
  }
  $ErrorActionPreference = 'Continue'
  & $gh attestation verify --help *> $null
  if ($LASTEXITCODE -ne 0) {
    Write-Output "NOTE: attestation not checked: this gh version has no 'attestation' command."
    $script:Checks += '; attestation NOT CHECKED (gh too old)'; return
  }
  $digest = Get-Sha $Archive
  $out = (& $gh api "repos/$RepoSlug/attestations/sha256:$digest" 2>&1 | Out-String)
  $apiOk = ($LASTEXITCODE -eq 0)
  if (-not $apiOk -and $out -notmatch 'HTTP 404') {
    Write-Output 'NOTE: attestation not checked: gh could not query GitHub (not signed in, or offline).'
    $script:Checks += '; attestation NOT CHECKED (gh could not query GitHub)'; return
  }
  if ($apiOk -and $out -match '"bundle"') {
    # Pinned to this repository's release workflow and to the release's own tag.
    & $gh attestation verify $Archive --repo $RepoSlug --signer-workflow "$RepoSlug/.github/workflows/release.yml" --source-ref "refs/tags/v$Ver" *> $null
    if ($LASTEXITCODE -eq 0) {
      if ($TestMode) {
        Write-Output 'TEST MODE: the stand-in attestation check passed (this is not a verification)'
        $script:Checks += '; attestation stand-in passed (TEST MODE, not a verification)'; return
      }
      Write-Output "attestation: verified with gh attestation verify ($RepoSlug, release workflow, tag v$Ver)"
      $script:Checks += '; GitHub artifact attestation verified'; return
    }
    Write-Output 'ABORTED: this archive has a GitHub artifact attestation, but it did NOT verify. Nothing was changed.'
    Write-Output "  Do not install this file. See $Trouble#attestation-failed"
    $script:AttOk = $false; return
  }
  if (-not (Test-VersionLower $Ver $FirstAttested)) {
    Write-Output "ABORTED: v$Ver should have a GitHub artifact attestation, but none exists for this archive. Nothing was changed."
    Write-Output "  The file may not be the official build. Do not install it. See $Trouble#attestation-failed"
    $script:AttOk = $false; return
  }
  Write-Output "NOTE: v$Ver was published before releases carried attestations; the archive matched the official v$Ver SHA-256."
  $script:Checks += "; attestation NOT AVAILABLE for v$Ver"
}

function Get-ArchiveNames([string]$Archive) {
  if ($Archive -like '*.zip') {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $z = [IO.Compression.ZipFile]::OpenRead($Archive)
    try { @($z.Entries | ForEach-Object { $_.FullName }) } finally { $z.Dispose() }
  } else {
    $tarExe = Join-Path $env:SystemRoot 'System32\tar.exe'
    if (-not (Test-Path -LiteralPath $tarExe)) { throw 'tar.exe is not available; use the .zip archive' }
    @(& $tarExe -tzf $Archive)
  }
}
function Test-ArchiveKinds([string]$Archive) { # true when every entry is a regular file or a folder
  if ($Archive -like '*.zip') {
    $z = [IO.Compression.ZipFile]::OpenRead($Archive)
    try {
      foreach ($e in $z.Entries) {
        $type = ($e.ExternalAttributes -shr 16) -band 0xF000
        if ($type -ne 0 -and $type -ne 0x8000 -and $type -ne 0x4000) { return $false }
      }
    } finally { $z.Dispose() }
    return $true
  }
  $lines = @(& (Join-Path $env:SystemRoot 'System32\tar.exe') -tvzf $Archive)
  if ($LASTEXITCODE -ne 0 -or -not $lines.Count) { return $false }
  -not ($lines | Where-Object { $_ -and $_ -notmatch '^[-d]' })
}
# Lists, checks and unpacks a release archive into $Tmp\x. Sets $script:RelRoot / $script:RelVer, or $script:OpenOk = $false.
function Open-Release([string]$Archive, [string]$Tmp) {
  $script:OpenOk = $false
  try { $names = @(Get-ArchiveNames $Archive) } catch { $names = @() }
  if (-not $names.Count) { Write-Output "REFUSED: $Archive is not a readable .zip or .tar.gz archive. Nothing was changed."; return }
  $top = ($names[0] -split '/')[0]
  if ($top -notmatch "^$Dist-v[0-9]+\.[0-9]+\.[0-9]+$") { Write-Output "REFUSED: $Archive is not an ADM release archive (unexpected top folder '$(Get-Clean $top)'). Nothing was changed."; return }
  foreach ($n in $names) {
    if (-not ($n -eq $top -or $n.StartsWith("$top/"))) { Write-Output "REFUSED: $Archive contains files outside its release folder. Nothing was changed."; return }
    if ($n -match '(^|/)\.\.(/|$)' -or $n.StartsWith('/') -or $n.Contains('\') -or $n -match '^[A-Za-z]:') { Write-Output "REFUSED: $Archive contains unsafe paths. Nothing was changed."; return }
  }
  if (-not (Test-ArchiveKinds $Archive)) { Write-Output "REFUSED: $Archive contains links or other special entries; only files and folders are accepted. Nothing was changed."; return }
  $ver = $top.Substring("$Dist-v".Length)
  if ($script:RelVer -and $ver -ne $script:RelVer) { Write-Output "REFUSED: the archive is v$ver but the release is v$($script:RelVer). Nothing was changed."; return }
  $script:RelVer = $ver
  $x = Join-Path $Tmp 'x'; [void][IO.Directory]::CreateDirectory($x)
  try {
    if ($Archive -like '*.zip') { [IO.Compression.ZipFile]::ExtractToDirectory($Archive, $x) }
    else { & (Join-Path $env:SystemRoot 'System32\tar.exe') -xzf $Archive -C $x; if ($LASTEXITCODE -ne 0) { throw 'tar failed' } }
  } catch { Write-Output "ERROR: unpacking $Archive failed ($($_.Exception.Message)). Nothing was changed."; return }
  if (@(Get-ChildItem -LiteralPath $x -Recurse -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count) {
    Write-Output 'REFUSED: the archive contains links. Nothing was changed.'; return
  }
  $root = Join-Path $x $top
  if ((Read-Text (Join-Path $root 'VERSION')).Trim() -ne $ver) { Write-Output "REFUSED: the archive's VERSION file does not say $ver. Nothing was changed."; return }
  $why = Test-Skill (Join-Path $root 'skill\adm')
  if ($why) { Write-Output "REFUSED: the skill in the archive failed validation ($why). Nothing was changed."; return }
  if (Test-Path -LiteralPath (Join-Path $root "skill\adm\$MarkerName")) { Write-Output 'REFUSED: the archive contains an install marker. Nothing was changed.'; return }
  $script:RelRoot = $root; $script:OpenOk = $true
}

function Show-ChangelogSince([string]$File, [string]$OldVer) { # the sections newer than $OldVer (max 40 lines)
  if (-not (Test-Path -LiteralPath $File -PathType Leaf)) { return }
  $out = @(); $on = $false
  foreach ($line in (Get-Content -LiteralPath $File)) {
    if ($line.StartsWith('## ')) { if ($line -eq "## $OldVer" -or $line.StartsWith("## $OldVer ")) { break }; $on = $true }
    if ($on) { $out += "  | $(Get-Clean $line)" }
    if ($out.Count -ge 40) { break }
  }
  $out
}

function Get-UpdateTargets { # the copies an update / rollback applies to
  if (-not $Claude -and -not $Codex) {
    $l = @($ClaudeT, $AgentsSkill); if (Test-Entry $LegacySkill) { $l += $LegacySkill }; $l
  } else { $l = @(); if ($Claude) { $l += $ClaudeT }; if ($Codex) { $l += $CodexT }; $l }
}
function New-TempDir { $d = Join-Path ([IO.Path]::GetTempPath()) ("adm-" + [guid]::NewGuid().ToString('N')); [void][IO.Directory]::CreateDirectory($d); $d }

function Invoke-ReleaseUpdate {
  $targets = @(Get-UpdateTargets); $any = $false; $need = $false; $oldest = ''
  foreach ($t in $targets) { Clear-Stale $t (Get-Label $t) }
  foreach ($t in $targets) {
    if (-not (Test-Entry $t)) { continue }
    $any = $true
    if ((Test-Ours $t) -and -not (Test-Link $t)) { $v = Get-MarkerVersion $t; if (-not $oldest -or (Test-VersionLower $v $oldest)) { $oldest = $v } }
    else { $need = $true }
  }
  if (-not $any) {
    Write-Output 'ADM is not installed in the selected locations, so there is nothing to update.'
    Write-Output '  Install it first with install.ps1 from a release folder (README, Quick start).'; return 1
  }
  $tmp = New-TempDir
  try {
    $script:Checks = ''; $script:RelVer = ''
    if ($FromZip) {
      $archive = Get-Full $FromZip
      if (-not (Test-Path -LiteralPath $archive -PathType Leaf)) { Write-Output "ERROR: $FromZip does not exist."; return 1 }
      $name = Split-Path $archive -Leaf
      Write-Output "Updating from the archive $archive"
      Test-Checksum $archive $name (Join-Path (Split-Path $archive -Parent) 'SHA256SUMS'); if (-not $script:SumOk) { return 1 }
      Write-Output 'checksum: OK'
    } else {
      if ($TestReleaseSource) { Write-Output "Checking the TEST release source $TestReleaseSource (tests only)" }
      else { Write-Output "Checking the latest official release of $RepoSlug on GitHub" }
      Get-Latest $tmp; if (-not $script:LatestOk) { return 1 }
      Write-Output "latest stable release: v$($script:RelVer); installed: v$oldest"
      if (-not $need -and $oldest -and -not (Test-VersionLower $oldest $script:RelVer)) {
        Write-Output "Already up to date (installed v$oldest, latest v$($script:RelVer)). Nothing was changed."; return 0
      }
      $name = "$Dist-v$($script:RelVer).zip"; $archive = Join-Path $tmp $name
      Write-Output "downloading $name and SHA256SUMS"
      Invoke-Get (Get-AssetUrl $name) $archive; if (-not $script:GetOk) { return 1 }
      Invoke-Get (Get-AssetUrl 'SHA256SUMS') (Join-Path $tmp 'SHA256SUMS'); if (-not $script:GetOk) { return 1 }
      Test-Checksum $archive $name (Join-Path $tmp 'SHA256SUMS'); if (-not $script:SumOk) { return 1 }
      Write-Output 'checksum: OK'
    }
    Open-Release $archive $tmp; if (-not $script:OpenOk) { return 1 }
    Test-PreAttested $archive $script:RelVer; if (-not $script:PreOk) { return 1 }
    Test-Attestation $archive $script:RelVer; if (-not $script:AttOk) { return 1 }
    $relVer = $script:RelVer; $root = $script:RelRoot
    if ($oldest -and (Test-MajorChange $oldest $relVer)) {
      Write-Output ''
      Write-Output "v$relVer is a new MAJOR version. Compatibility notes from its CHANGELOG:"
      Show-ChangelogSince (Join-Path $root 'CHANGELOG.md') $oldest
      if (-not $AllowMajor) { Write-Output "Nothing was changed. To install it anyway, re-run with -AllowMajor. See $Trouble#major-version-updates"; return 1 }
    }
    $rc = 0
    foreach ($t in $targets) {
      $l = Get-Label $t
      if ((Test-Entry $t) -and (Test-Ours $t) -and -not (Test-Link $t) -and (Test-VersionLower $relVer (Get-MarkerVersion $t))) {
        Write-Output "left as is ${l}: v$(Get-MarkerVersion $t) is newer than v$relVer"; Add-Note "${l}: left as is (newer than the release)"; continue
      }
      Invoke-Locked { Deploy-One $l $t (Join-Path $root 'skill\adm') $relVer 'update' } $t $l
      if (-not $script:DeployOk) { $rc = 1 }
    }
    Write-Output ''
    Write-Output 'Summary:'; $script:Summary
    Write-Output "Checks: $($script:Checks)"
    if ($oldest -and (Test-VersionLower $oldest $relVer)) {
      Write-Output "What changed since v$oldest (from the release's CHANGELOG):"
      Show-ChangelogSince (Join-Path $root 'CHANGELOG.md') $oldest
    }
    Write-Output "The release's own scripts were not run. Only its skill folder was installed."
    if ($rc -eq 0) { Write-Output 'Next: start a NEW Claude Code or Codex session. Sessions that are already open keep the old version until restarted.' }
    else { Write-Output 'Some providers were not updated (see above). Providers that failed keep their previous version.' }
    return $rc
  } finally { try { Remove-Tree $tmp } catch {} }
}

function Invoke-CheckUpdate {
  Write-Output 'Installed:'
  $oldest = ''
  foreach ($t in @($ClaudeT, $AgentsSkill, $LegacySkill)) {
    $from = ''; $note = ''
    if ((Test-Entry $t) -and (Test-Ours $t)) { $from = $t }
    elseif (-not (Test-Entry $t) -and (Test-Path -LiteralPath (Get-StageRoot $t) -PathType Container)) {
      foreach ($s in @(Get-ChildItem -LiteralPath (Get-StageRoot $t) -Directory -Force -Filter '.adm-staging-*')) {
        $sent = Join-Path $s.FullName '.adm-staging'; $old = Join-Path $s.FullName 'old'
        if ((Test-Path -LiteralPath $sent) -and ((Get-Content -LiteralPath $sent) -contains "target=$t") -and (Test-Ours $old)) {
          $from = $old; $note = ' - moved aside by an interrupted update; run update or rollback to restore it'
        }
      }
    }
    if ($from) {
      $v = Get-MarkerVersion $from; Write-Output "  $(Get-Label $t): v$v ($t$note)"
      if (-not $oldest -or (Test-VersionLower $v $oldest)) { $oldest = $v }
    }
  }
  if (-not $oldest) { Write-Output '  (no copy installed by this package was found)' }
  if ($TestReleaseSource) { Write-Output "Checking the TEST release source $TestReleaseSource (tests only)" }
  else { Write-Output "Checking the latest official release of $RepoSlug on GitHub" }
  $tmp = New-TempDir
  try { Get-Latest $tmp } finally { try { Remove-Tree $tmp } catch {} }
  if (-not $script:LatestOk) { return 1 }
  Write-Output "Latest stable release: v$($script:RelVer) (https://github.com/$RepoSlug/releases/tag/$($script:RelTag))"
  if (-not $oldest) { Write-Output 'Install it with the instructions in README.md.' }
  elseif (Test-VersionLower $oldest $script:RelVer) {
    if (Test-MajorChange $oldest $script:RelVer) { Write-Output 'A new MAJOR version is available. Read its release notes; updating needs -AllowMajor.' }
    else { Write-Output 'An update is available.' }
    if ($Mode -eq 'resident') { Write-Output "To update: $Me update" } else { Write-Output "To update: $Me update -FromRelease" }
  } else { Write-Output 'You are up to date.' }
  Write-Output 'Nothing was changed.'
  0
}

function Invoke-Rollback {
  $rc = 0; $any = $false
  foreach ($t in @(Get-UpdateTargets)) {
    $l = Get-Label $t
    $prev = @(Get-NewestPrevious $l | Where-Object { $_ })
    if (-not $prev.Count) {
      if (Test-Entry $t) { Write-Output "nothing to roll back ${l}: no previous version is kept in $Backups\previous\$l" }
      continue
    }
    $any = $true
    $from = Join-Path $prev[0] 'adm'
    if (-not (Test-Ours $from) -or (Get-Manifest $from) -ne (Get-Recorded $from) -or (Test-Skill $from)) {
      Write-Output "FAILED ${l}: the kept copy in $($prev[0]) is damaged or incomplete; nothing was changed."; $rc = 1; continue
    }
    $rv = Get-MarkerVersion $from
    $cv = if ((Test-Entry $t) -and (Test-Ours $t)) { Get-MarkerVersion $t } else { '' }
    if ($cv -and -not $AllowMajor -and ((Test-MajorChange $cv $rv) -or (Test-MajorChange $rv $cv) -or ((Get-Major (Get-SpecVersion $from)) -ne (Get-Major (Get-SpecVersion $t))))) {
      Write-Output "REFUSED ${l}: rolling back from v$cv to v$rv crosses a major version. Records written under v$cv may"
      Write-Output "  not be resumable under v$rv. Re-run with -AllowMajor to roll back anyway. Nothing was changed."
      Add-Note "${l}: refused (rollback across a major version needs -AllowMajor)"; $rc = 1; continue
    }
    $script:ConsumeAfter = $prev[0]
    Invoke-Locked { Deploy-One $l $t $from $rv 'rollback' } $t $l
    $script:ConsumeAfter = ''
    if (-not $script:DeployOk) { $rc = 1 }
    elseif (-not $DryRun -and -not (Test-Path -LiteralPath (Join-Path $t 'tools\adm-update.ps1'))) {
      Write-Output "  note: v$rv has no resident updater. To update again, run the one-command update from the README, or"
      Write-Output '  install.ps1 update -FromRelease from an extracted v1.0.1 or later release folder.'
    }
  }
  if (-not $any) { Write-Output 'Nothing to roll back: no previous version is kept. (Updates keep one from v1.0.1 on.)'; return 1 }
  Write-Output ''
  Write-Output 'Summary:'; $script:Summary
  if ($rc -eq 0) { Write-Output 'Next: start a NEW session so the agent loads the restored version.' }
  $rc
}

# -- main -------------------------------------------------------------------------------------------------------
switch ($Action) {
  { $_ -in 'install', 'update' } {
    if ($FromRelease -or $FromZip) { Invoke-AndExit { Invoke-ReleaseUpdate } }
    Test-Source
    $doClaude = [bool]$Claude; $doCodex = [bool]$Codex
    if (-not $doClaude -and -not $doCodex) {
      if ($Action -eq 'update') { $doClaude = $true; $doCodex = $true }
      else {
        Show-Detection
        $doClaude = Test-Path -LiteralPath $ClaudeBase -PathType Container
        $doCodex = (Test-Path -LiteralPath $CodexHome -PathType Container) -or (Test-Path -LiteralPath (Join-Path $HomeDir '.agents') -PathType Container)
        if (-not $doClaude -and -not $doCodex) {
          Write-Output "No Claude Code or Codex configuration found (looked for $ClaudeBase and $CodexHome)."
          Write-Output 'Install a provider and start it once, or choose explicitly with -Claude and/or -Codex.'
          exit 1
        }
        if (-not $doClaude) { Write-Output '  -> not installing for Claude Code (add -Claude to install anyway)' }
        if (-not $doCodex) { Write-Output '  -> not installing for Codex (add -Codex to install anyway)' }
      }
    }
    $ok = $true
    if ($doClaude) { Invoke-Locked { Deploy-One 'claude' $ClaudeT $Src $Version $Action } $ClaudeT 'claude'; if (-not $script:DeployOk) { $ok = $false } }
    if ($doCodex) { Invoke-Locked { Deploy-One (Get-Label $CodexT) $CodexT $Src $Version $Action } $CodexT (Get-Label $CodexT); if (-not $script:DeployOk) { $ok = $false } }
    if ($Action -eq 'update' -and $doCodex -and -not $CodexLegacy -and (Test-Entry $LegacySkill) -and (Test-Ours $LegacySkill)) {
      Invoke-Locked { Deploy-One 'codex-legacy' $LegacySkill $Src $Version 'update' } $LegacySkill 'codex-legacy'; if (-not $script:DeployOk) { $ok = $false }
    } elseif ($doCodex -and (Test-Entry $CodexOther)) { Write-Output "WARNING: another 'adm' skill exists at $CodexOther; Codex may list two." }
    if ($doClaude -and (Test-Entry $ClaudeT) -and (Test-Ours $ClaudeT)) { Show-PluginReport (Get-MarkerVersion $ClaudeT) }
    Write-Output ''
    Write-Output 'Result:'; $script:Summary
    if ($ok -and -not $DryRun) {
      Write-Output 'Done. Start a NEW session, then type:  /adm <your task>  (Claude Code)  or  $adm <your task>  (Codex).'
      Write-Output "Check the installation any time with: $Me doctor"
    } elseif (-not $ok) { Write-Output "Some providers were not changed (see above). Run $Me doctor for details." }
    if ($ok) { exit 0 } else { exit 1 }
  }
  'check-update' { Invoke-AndExit { Invoke-CheckUpdate } }
  'rollback' { Invoke-AndExit { Invoke-Rollback } }
  'version' { Show-Version; exit 0 }
  'uninstall' {
    $doClaude = [bool]$Claude; $doCodex = [bool]$Codex
    if (-not $doClaude -and -not $doCodex) { $doClaude = $true; $doCodex = $true }
    $ok = $true
    if ($doClaude) { Invoke-Locked { Uninstall-One 'claude' $ClaudeT } $ClaudeT 'claude'; if (-not $script:DeployOk) { $ok = $false } }
    if ($doCodex) { Invoke-Locked { Uninstall-One (Get-Label $CodexT) $CodexT } $CodexT (Get-Label $CodexT); if (-not $script:DeployOk) { $ok = $false } }
    Write-Output 'ADM progress records in your projects (.adm folders) were not touched.'
    if ($ok) { exit 0 } else { exit 1 }
  }
  { $_ -in 'verify', 'doctor' } {
    $doClaude = [bool]$Claude; $doCodex = [bool]$Codex
    if (-not $doClaude -and -not $doCodex) { $doClaude = $true; $doCodex = $true }
    $results = @()
    foreach ($pair in @(@($doClaude, 'claude', $ClaudeT), @($doCodex, (Get-Label $CodexT), $CodexT))) {
      if ($pair[0]) { $r = @(Verify-One $pair[1] $pair[2]); if ($r.Count -gt 1) { $r[0..($r.Count - 2)] }; $results += $r[-1] }
      if ($pair[1] -eq 'claude' -and $pair[0]) {
        $sv = if ((Test-Entry $ClaudeT) -and (Test-Ours $ClaudeT)) { Get-MarkerVersion $ClaudeT } else { '' }
        Show-PluginReport $sv
        if (-not $sv) { $pl = Get-PluginInfo; if ($pl -and $pl.IsAdm) { $results += 'pass' } }
      }
    }
    foreach ($o in @($CodexOther, (Join-Path $ClaudeBase 'commands\adm.md'), (Join-Path $CodexHome 'prompts\adm.md'))) {
      if (Test-Entry $o) { Write-Output "WARN  another 'adm' definition exists at $o (it may compete with this one)" }
    }
    Show-VersionMismatch
    if ($Action -eq 'doctor') { Show-DoctorHints }
    if (-not ($results | Where-Object { $_ -ne 'missing' })) { Write-Output 'VERIFY: FAIL (ADM is not installed)'; exit 1 }
    if ($results -contains 'fail') { Write-Output 'VERIFY: FAIL'; exit 1 }
    Write-Output 'VERIFY: PASS'; exit 0
  }
}

#!/bin/sh
# Autonomous Delivery Mode (ADM) installer for macOS, Linux and Git Bash on Windows.
#
#   sh install.sh [ACTION] [--claude] [--codex] [--codex-legacy] [--force] [--dry-run] [--allow-major]
#
#   install                  install ADM from this folder (the default action)
#   update                   update installed copies from this folder
#   update --from-release    download the latest official release, verify it, then update
#   update --from-zip FILE   update from a downloaded release archive (.tar.gz or .zip), checked against the
#                            SHA256SUMS file next to it (or --sha256 HASH)
#   check-update             show whether a newer official release exists (changes nothing)
#   rollback                 restore the previous version kept by the last update
#   verify | doctor          check the installation (doctor adds hints about your environment)
#   uninstall                remove what this installer installed
#
# It only creates, replaces or removes the skill folder "adm" (with a marker file inside it) in:
#   Claude Code: ${CLAUDE_CONFIG_DIR:-~/.claude}/skills/adm
#   Codex:       ~/.agents/skills/adm   (or ${CODEX_HOME:-~/.codex}/skills/adm with --codex-legacy)
# and keeps backups in ~/.adm-backups. It never edits instruction files, settings, permissions, hooks or MCP
# configuration, and never touches ADM progress records in your projects. Only check-update and
# update --from-release use the network, and only to reach the official GitHub repository. Downloaded files are
# treated as data and never executed. See docs/INSTALL.md.
set -eu

DIST=autonomous-delivery-mode
MARKER=.adm-install
# The official release source is fixed here on purpose. No environment variable or project file can change it.
REPO_SLUG=Darjjj/autonomous-delivery-mode
OFFICIAL_API="https://api.github.com/repos/$REPO_SLUG/releases/latest"
OFFICIAL_DL="https://github.com/$REPO_SLUG/releases/download"
KEEP_PREVIOUS=2
TROUBLE=docs/TROUBLESHOOTING.md

here=$(cd "$(dirname "$0")" && pwd)
src="$here/skill/adm"
version=$(tr -d ' \r\n' < "$here/VERSION" 2>/dev/null || echo unknown)

say() { printf '%s\n' "$*"; }
usage() { sed -n '2,/^set -eu/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; }
die_usage() { say "$1" >&2; say "Run 'sh install.sh --help' for the options." >&2; exit 2; }

action=install; want_claude=0; want_codex=0; legacy=0; force=0; dry=0; allow_major=0
from_release=0; from_zip=""; sha_arg=""
# Test-only parameters, used by tests/test_install.py. They are never read from the environment.
test_source=""; test_fault=""; test_gh=""
while [ $# -gt 0 ]; do
  case "$1" in
    install|update|verify|doctor|uninstall|check-update|rollback) action=$1 ;;
    --claude) want_claude=1 ;;
    --codex) want_codex=1 ;;
    --codex-legacy) legacy=1 ;;
    --force) force=1 ;;
    --dry-run) dry=1 ;;
    --allow-major) allow_major=1 ;;
    --from-release) from_release=1 ;;
    --from-zip) [ $# -ge 2 ] || die_usage "--from-zip needs a file name"; from_zip=$2; shift ;;
    --sha256) [ $# -ge 2 ] || die_usage "--sha256 needs a hash"; sha_arg=$2; shift ;;
    --test-release-source) [ $# -ge 2 ] || die_usage "--test-release-source needs a URL"; test_source=$2; shift ;;
    --test-fault) [ $# -ge 2 ] || die_usage "--test-fault needs a value"; test_fault=$2; shift ;;
    --test-gh) [ $# -ge 2 ] || die_usage "--test-gh needs a path"; test_gh=$2; shift ;;
    -h|--help) usage; exit 0 ;;
    *) say "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

if [ "$from_release" = 1 ] || [ -n "$from_zip" ]; then
  [ "$action" = update ] || die_usage "--from-release and --from-zip only work with: update"
  [ "$from_release" = 1 ] && [ -n "$from_zip" ] && die_usage "use either --from-release or --from-zip, not both"
fi
if [ -n "$sha_arg" ]; then
  printf '%s' "$sha_arg" | grep -Eq '^[0-9a-fA-F]{64}$' || die_usage "--sha256 must be a 64-character hexadecimal SHA-256 hash"
  sha_arg=$(printf '%s' "$sha_arg" | tr 'A-F' 'a-f')
fi
if [ -n "$test_source" ]; then
  # Loopback only: the test hook can never point the updater at another host.
  printf '%s' "$test_source" | grep -Eq '^http://(127\.0\.0\.1|localhost):[0-9]{1,5}$' \
    || die_usage "--test-release-source accepts only http://127.0.0.1:PORT or http://localhost:PORT (tests only)"
fi

abspath() { case "$1" in /*|[A-Za-z]:/*|[A-Za-z]:\\*) printf '%s' "$1" ;; *) printf '%s/%s' "$(pwd)" "$1" ;; esac; }
[ -n "${HOME:-}" ] || { say "ERROR: HOME is not set."; exit 1; }
home=$(abspath "$HOME")
claude_base=$(abspath "${CLAUDE_CONFIG_DIR:-$home/.claude}")
codex_home=$(abspath "${CODEX_HOME:-$home/.codex}")
claude_t="$claude_base/skills/adm"
agents_t="$home/.agents/skills/adm"
legacy_t="$codex_home/skills/adm"
if [ "$legacy" = 1 ]; then codex_t=$legacy_t; codex_other=$agents_t; else codex_t=$agents_t; codex_other=$legacy_t; fi
backups="$home/.adm-backups"

label_of() {
  if [ "$1" = "$claude_t" ]; then say claude
  elif [ "$1" = "$agents_t" ]; then say codex
  else say codex-legacy; fi
}

# -- helpers ----------------------------------------------------------------------------------------------------
# Hashes are read from stdin: sha256sum escapes some file names (a backslash makes it prefix the hash with "\").
sha() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum < "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 < "$1" | cut -d' ' -f1
  else openssl dgst -sha256 < "$1" | sed 's/.*= *//'; fi
}
# "<sha256> <relative path>" for every file in a folder except the marker, sorted bytewise. A link inside the folder
# is listed as "link <path>" and never followed, so it shows up as a change instead of being read through.
manifest() {
  (cd "$1" && find . \( -type f -o -type l \) ! -name "$MARKER" | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r f; do
    if [ -L "$f" ]; then printf 'link %s\n' "$f"; else printf '%s %s\n' "$(sha "$f")" "$f"; fi
  done)
}
files_manifest() { manifest "$1" | sed '/^link /d'; }
has() { grep -Eq "$1" "$2" 2>/dev/null; }
# The recorded manifest, sorted by path like manifest() (installers before 1.0.1 did not all write the same order).
recorded() { sed -n 's/^file=//p' "$1/$MARKER" | LC_ALL=C sort -t' ' -k2; }
ours() { [ -f "$1/$MARKER" ] && grep -q "^dist=$DIST\$" "$1/$MARKER"; }
marker_version() { sed -n 's/^version=//p' "$1/$MARKER" 2>/dev/null | head -n 1; }
created_lines() { sed -n '/^created=/p' "$1/$MARKER"; }
is_link() { [ -L "$1" ]; }
present() { [ -e "$1" ] || [ -L "$1" ]; }
spec_version() { sed -n 's/^version: \([0-9][0-9.]*\).*/\1/p' "$1/references/ADM-SPEC.md" 2>/dev/null | head -n 1; }
major_of() { printf '%s' "$1" | cut -d. -f1 | sed 's/[^0-9].*//'; }
ver_lt() { # true when version $1 is lower than version $2 (numeric X.Y.Z)
  for vi in 1 2 3; do
    va=$(printf '%s' "$1" | cut -d. -f$vi | sed 's/[^0-9].*//'); vb=$(printf '%s' "$2" | cut -d. -f$vi | sed 's/[^0-9].*//')
    va=${va:-0}; vb=${vb:-0}
    [ "$va" -lt "$vb" ] && return 0
    [ "$va" -gt "$vb" ] && return 1
  done
  return 1
}
# A new major version (1.x -> 2.x) can change the rules for new tasks. 0.x versions were never stable releases.
is_major_change() { iv_a=$(major_of "$1"); iv_b=$(major_of "$2"); [ "${iv_a:-0}" -ge 1 ] && [ "${iv_a:-0}" != "${iv_b:-0}" ]; }
summary=""
note() { summary="$summary
  $*"; }
fault() { [ -n "$test_fault" ] && [ "$test_fault" = "$1" ]; }
# Release text is data: print it without control characters, so it cannot drive the terminal.
clean_text() { tr -d '\000-\010\013-\037\177'; }

# Creates a new, uniquely named folder "<parent>/<prefix><date-time>-NN<suffix>" and prints its path. mkdir is
# atomic, so two runs in the same second never share a folder.
new_dir() {
  mkdir -p "$1" || return 1
  nd_stamp=$(date -u +%Y%m%d-%H%M%S); nd_n=1
  while [ "$nd_n" -lt 1000 ]; do
    nd_d="$1/$2$nd_stamp-$(printf '%02d' "$nd_n")$3"
    if mkdir "$nd_d" 2>/dev/null; then printf '%s' "$nd_d"; return 0; fi
    [ -e "$nd_d" ] || return 1
    nd_n=$((nd_n + 1))
  done
  return 1
}

validate_skill() { # $1 = folder; prints the first problem
  for vf in SKILL.md agents/openai.yaml references/ADM-SPEC.md references/ADM-RECORD-FORMAT.md; do
    [ -f "$1/$vf" ] || { say "missing $vf"; return 1; }
  done
  has '^name: adm[[:space:]]*$' "$1/SKILL.md" || { say "SKILL.md is not the adm skill"; return 1; }
  has '^disable-model-invocation: true' "$1/SKILL.md" || { say "the manual-only flag for Claude Code is missing"; return 1; }
  has '^[[:space:]]+allow_implicit_invocation: false' "$1/agents/openai.yaml" \
    || { say "the manual-only policy for Codex is missing"; return 1; }
  [ -n "$(spec_version "$1")" ] || { say "the specification has no version"; return 1; }
  [ -z "$(find "$1" -type l 2>/dev/null)" ] || { say "it contains symbolic links"; return 1; }
  return 0
}

check_source() {
  if ! cs_why=$(validate_skill "$src"); then
    say "ERROR: the package is incomplete or altered (expected skill/adm next to this script): $cs_why"
    exit 1
  fi
}

write_marker() { # $1 = folder, $2 = created= lines, $3 = version
  {
    say "# Autonomous Delivery Mode install marker, written by the installer. Do not edit or delete it:"
    say "# update and uninstall use it to recognize this installation and detect local changes."
    say "dist=$DIST"
    say "version=$3"
    printf '%s\n' "$2" | sed '/^$/d'
    manifest "$1" | sed 's/^/file=/'
  } > "$1/$MARKER"
}

copy_files() { # $1 -> $2: regular files only; links are neither followed nor copied
  (cd "$1" && find . -type f) | while IFS= read -r cf_f; do
    mkdir -p "$2/$(dirname "$cf_f")" && cp "$1/$cf_f" "$2/$cf_f" || exit 1
  done
}
backup_copy() { # $1 = folder to copy, $2 = new backup folder (removed again if the copy fails); checked file by file
  if ! mkdir "$2/adm" || ! copy_files "$1" "$2/adm" || [ "$(files_manifest "$1")" != "$(files_manifest "$2/adm")" ]; then
    rm -rf "$2"; return 1
  fi
  bc_links=$(manifest "$1" | sed -n 's/^link //p' | tr '\n' ' ')
  [ -n "$bc_links" ] && say "  note: links inside $1 were not backed up (what they point to is outside it): $bc_links"
  return 0
}
valid_copy() { ours "$1" && ! is_link "$1" && [ "$(manifest "$1")" = "$(recorded "$1")" ]; }
force_backup() { # $1 = folder, $2 = label. Backups of edited or foreign copies are never deleted automatically.
  if [ "$dry" = 1 ]; then say "  (dry run) back up $1 to $backups/"; return 0; fi
  fb_d=$(new_dir "$backups" "" "-$2") || { say "ERROR $2: could not create a backup folder in $backups. Nothing was changed."; return 1; }
  backup_copy "$1" "$fb_d" || { say "ERROR $2: the backup of $1 failed. Nothing was changed."; return 1; }
  say "  backed up $1 -> $fb_d/adm"
}
keep_previous() { # $1 = folder, $2 = label: the copy that rollback restores
  kp_d=$(new_dir "$backups/previous/$2" "" "") || return 1
  backup_copy "$1" "$kp_d"
}
previous_dirs() { # the kept copies for a label, newest first
  [ -d "$backups/previous/$1" ] || return 0
  ls -1 "$backups/previous/$1" | grep -E '^[0-9]{8}-[0-9]{6}-[0-9]+$' | LC_ALL=C sort -r
}
prune_previous() { # keep the newest KEEP_PREVIOUS intact copies per provider; damaged ones don't count
  pp_root="$backups/previous/$1"; pp_n=0
  for pp_x in $(previous_dirs "$1"); do
    if [ "$pp_n" -lt "$KEEP_PREVIOUS" ] && valid_copy "$pp_root/$pp_x/adm"; then pp_n=$((pp_n + 1))
    else rm -rf "${pp_root:?}/$pp_x"; fi
  done
}
newest_previous() { # prints the newest intact kept copy for a label, if any
  for np_x in $(previous_dirs "$1"); do
    if valid_copy "$backups/previous/$1/$np_x/adm"; then printf '%s' "$backups/previous/$1/$np_x"; return 0; fi
  done
  return 0
}

# Staging happens next to the provider's skills folder (for example ~/.claude/.adm-staging-...), never inside it,
# so no provider can discover a second "adm" skill while an update is in progress. Same parent folder, so the
# final step is a rename on one file system.
stage_root() {
  sr_p=$(dirname "$1")
  if [ -d "$sr_p" ]; then sr_p=$(cd "$sr_p" && pwd -P); fi
  dirname "$sr_p"
}
make_stage() { # $1 = target; prints the staging folder
  ms_d=$(new_dir "$(stage_root "$1")" ".adm-staging-" "") || return 1
  printf 'target=%s\n' "$1" > "$ms_d/.adm-staging" || return 1
  printf '%s' "$ms_d"
}
cleanup_stale() { # $1 = target, $2 = label: finish or remove what an interrupted run left behind
  cl_root=$(stage_root "$1")
  [ -d "$cl_root" ] || return 0
  for cl_s in "$cl_root"/.adm-staging-*; do
    [ -f "$cl_s/.adm-staging" ] || continue
    [ "$(sed -n 's/^target=//p' "$cl_s/.adm-staging")" = "$1" ] || continue
    if [ "$dry" = 1 ]; then say "  (dry run) clean up the interrupted update at $cl_s"; continue; fi
    if [ -d "$cl_s/old" ] && ours "$cl_s/old"; then
      if ! present "$1"; then
        if mv "$cl_s/old" "$1"; then say "recovered $2: an interrupted update had moved the installed copy aside; it was put back at $1"
        else say "WARNING $2: an interrupted update left the previous copy in $cl_s/old and it could not be put back; it was kept."; continue; fi
      elif ! valid_copy "$1"; then
        say "WARNING $2: an interrupted update left the previous copy in $cl_s/old, and $1 is not intact; both were kept."
        say "  Run 'rollback', or move $cl_s/old back to $1 yourself. See $TROUBLE#an-update-was-interrupted"
        continue
      fi
    fi
    rm -rf "$cl_s"
  done
  return 0
}

nested() { # true (and undone) when mv put the new copy inside an existing target, i.e. another run was active
  if [ ! -e "$1/new" ] && [ -f "$2/new/$MARKER" ]; then
    mv "$2/new" "$1/new" 2>/dev/null
    say "  another installer run changed $2 at the same time; run the installer again when it has finished."
    return 0
  fi
  return 1
}
undo_created() { # removes, if empty, the parent folders a failed fresh install created (deepest first)
  printf '%s
' "$1" | sed -n 's/^created=//p' | while IFS= read -r uc_d; do [ -n "$uc_d" ] && rmdir "$uc_d" 2>/dev/null; done
  return 0
}
refuse_changes() { # $1 = label, $2 = target, $3 = recorded, $4 = current
  say "REFUSED $1: the installed skill at $2 has local changes:"
  printf '%s\n%s\n' "$3" "$4" | LC_ALL=C sort | uniq -u | cut -d' ' -f2- | LC_ALL=C sort -u | sed 's/^/    /'
  say "  Nothing was overwritten. Keep a copy of your changes, then re-run with --force (it backs them up first)."
  say "  See $TROUBLE#update-refused-local-changes"
}

# Installs, updates or rolls back one provider through a staged swap.
#   $1 label, $2 target, $3 source skill folder, $4 version of the source, $5 mode: install | update | rollback
# The existing copy stays in place until the new one is complete and checked. Any failure leaves the previous
# copy installed. Returns 1 on failure.
consume_after=""
deploy_one() {
  dl=$1; dt=$2; dfrom=$3; dver=$4; dmode=$5; dcreated=""; dkeep=0; dold=""
  cleanup_stale "$dt" "$dl"
  if is_link "$dt"; then
    say "REFUSED $dl: $dt is a symbolic link or junction. The installer does not write through links."
    say "  Nothing was changed. Remove the link yourself (that does not delete what it points to), then re-run."
    say "  See $TROUBLE#the-skill-folder-is-a-link"
    note "$dl: refused (the skill folder is a link)"; return 1
  fi
  if [ -e "$dt" ]; then
    if ! ours "$dt"; then
      if [ "$force" = 1 ]; then force_backup "$dt" "$dl" || return 1
      else
        say "REFUSED $dl: an 'adm' skill that this package did not install exists at $dt."
        say "  It was left untouched. Inspect it; re-run with --force to back it up and replace it."
        say "  See $TROUBLE#refused-an-adm-skill-that-this-package-did-not-install"
        note "$dl: refused (not installed by this package)"; return 1
      fi
    else
      dold=$(marker_version "$dt"); dcur=$(manifest "$dt"); drec=$(recorded "$dt")
      if [ "$dcur" != "$drec" ]; then
        if [ "$force" = 1 ]; then force_backup "$dt" "$dl" || return 1
        else refuse_changes "$dl" "$dt" "$drec" "$dcur"; note "$dl: refused (local changes)"; return 1; fi
      else
        if [ "$dmode" != rollback ] && [ "$dold" = "$dver" ] && [ "$dcur" = "$(manifest "$dfrom")" ]; then
          say "up to date $dl: $dt (v$dver)"; note "$dl: up to date (v$dver)"; return 0
        fi
        dkeep=1
      fi
      dcreated=$(created_lines "$dt")
      if [ "$dmode" != rollback ]; then
        if is_major_change "$dold" "$dver" || [ "$(major_of "$(spec_version "$dfrom")")" != "$(major_of "$(spec_version "$dt")")" ]; then
          if [ "$allow_major" != 1 ]; then
            say "REFUSED $dl: v$dver is a new MAJOR version (installed: v$dold, specification $(spec_version "$dt") -> $(spec_version "$dfrom"))."
            say "  Major versions can change the rules for new tasks. Read the compatibility notes, then re-run with --allow-major."
            say "  See $TROUBLE#major-version-updates"
            note "$dl: refused (major version needs --allow-major)"; return 1
          fi
        fi
        if ver_lt "$dver" "$dold"; then
          say "WARNING $dl: this is a DOWNGRADE from v$dold to v$dver. To return to the version kept by the last update, use 'rollback'."
        fi
      fi
      if [ "$dmode" = rollback ]; then say "rolling back $dl: v$dold -> v$dver"; else say "updating $dl: v$dold -> v$dver"; fi
    fi
  else
    if [ "$dmode" = update ]; then say "not installed $dl: $dt (skipped)"; note "$dl: not installed (skipped)"; return 0; fi
    if [ "$dmode" = rollback ]; then dcreated=$(created_lines "$dfrom"); else
      dp=$(dirname "$dt")
      while [ ! -d "$dp" ]; do
        dcreated="${dcreated}created=$dp
"
        [ "$(dirname "$dp")" = "$dp" ] && break
        dp=$(dirname "$dp")
      done
    fi
  fi
  if [ "$dry" = 1 ]; then
    say "  (dry run) stage v$dver in $(stage_root "$dt")/.adm-staging-..., check it, then swap it into $dt"
    note "$dl: dry run (v$dver)"; return 0
  fi
  if ! mkdir -p "$(dirname "$dt")"; then
    say "FAILED $dl: could not create $(dirname "$dt"). Nothing was changed."; note "$dl: FAILED (no skills folder)"; return 1
  fi
  if ! dst=$(make_stage "$dt"); then
    undo_created "$dcreated"
    say "FAILED $dl: could not create a staging folder in $(stage_root "$dt"). Nothing was changed."; note "$dl: FAILED (staging)"; return 1
  fi
  dwhy=""
  if ! mkdir "$dst/new" || ! cp -R "$dfrom/." "$dst/new/"; then dwhy="copying the files failed"
  else
    rm -f "$dst/new/$MARKER"
    if ! write_marker "$dst/new" "$dcreated" "$dver"; then dwhy="writing the marker failed"
    elif [ "$(manifest "$dst/new")" != "$(manifest "$dfrom")" ]; then dwhy="the copied files do not match the source"
    elif [ "$(manifest "$dst/new")" != "$(recorded "$dst/new")" ]; then dwhy="the marker does not match the files"
    elif ! dwhy=$(validate_skill "$dst/new"); then :
    else dwhy=""; fi
  fi
  if [ -n "$dwhy" ]; then
    rm -rf "$dst"; undo_created "$dcreated"
    say "FAILED $dl: could not prepare v$dver ($dwhy). The installed copy was not changed."
    note "$dl: FAILED ($dwhy); installed copy unchanged"; return 1
  fi
  if fault "stage:$dl"; then say "(test) simulated interruption after staging"; exit 9; fi
  if [ "$dkeep" = 1 ] && ! keep_previous "$dt" "$dl"; then
    rm -rf "$dst"
    say "FAILED $dl: could not keep a copy of the installed version in $backups/previous. Nothing was changed."
    note "$dl: FAILED (backup); installed copy unchanged"; return 1
  fi
  if present "$dt"; then
    if ! mv "$dt" "$dst/old"; then
      rm -rf "$dst"; say "FAILED $dl: could not move the installed copy aside. It was not changed."
      note "$dl: FAILED (swap); installed copy unchanged"; return 1
    fi
    if fault "after-move-old:$dl"; then say "(test) simulated interruption during the swap"; exit 9; fi
    if fault "swap:$dl" || ! mv "$dst/new" "$dt" || nested "$dst" "$dt"; then
      if ! present "$dt" && mv "$dst/old" "$dt"; then
        rm -rf "$dst"; say "FAILED $dl: could not put v$dver in place. The previous version was restored."
        note "$dl: FAILED; previous version restored"
      else
        say "FAILED $dl: could not put v$dver in place, and restoring failed. Your previous copy is in $dst/old."
        say "  Run this installer's 'rollback' or 'install' to repair it. See $TROUBLE#an-update-was-interrupted"
        note "$dl: FAILED; previous copy kept in $dst/old"
      fi
      return 1
    fi
  elif ! mv "$dst/new" "$dt" || nested "$dst" "$dt"; then
    rm -rf "$dst"; undo_created "$dcreated"; say "FAILED $dl: could not put v$dver in place."; note "$dl: FAILED"; return 1
  fi
  rm -rf "$dst"
  if [ -n "$consume_after" ]; then rm -rf "$consume_after"; consume_after=""; fi
  [ "$dkeep" = 1 ] && prune_previous "$dl"
  case "$dmode" in
    rollback) say "rolled back $dl: $dt (v$dver)"; note "$dl: rolled back v$dold -> v$dver" ;;
    *) if [ -n "$dold" ]; then say "installed $dl: $dt (v$dver)"; note "$dl: updated v$dold -> v$dver"
       else say "installed $dl: $dt (v$dver)"; note "$dl: installed v$dver"; fi ;;
  esac
  return 0
}

uninstall_one() {
  ul=$1; ut=$2
  cleanup_stale "$ut" "$ul"
  if ! present "$ut"; then say "not installed $ul: $ut"; return 0; fi
  if is_link "$ut"; then
    say "LEFT UNTOUCHED $ul: $ut is a symbolic link or junction. Remove the link by hand if you want it gone."
    return 1
  fi
  if ! ours "$ut"; then
    say "LEFT UNTOUCHED $ul: $ut was not installed by this package. Remove it by hand if you want it gone."
    return 1
  fi
  if [ "$(manifest "$ut")" != "$(recorded "$ut")" ]; then
    if [ "$force" = 1 ]; then force_backup "$ut" "$ul" || return 1; else
      say "REFUSED $ul: $ut has local changes. Nothing was removed. Re-run with --force to back them up and remove it."
      return 1
    fi
  fi
  udirs=$(sed -n 's/^created=//p' "$ut/$MARKER")
  if [ "$dry" = 1 ]; then say "  (dry run) remove $ut"
  elif ! rm -rf "$ut"; then say "FAILED $ul: could not remove $ut completely."; return 1; fi
  printf '%s\n' "$udirs" | while IFS= read -r ud; do
    [ -n "$ud" ] && [ -d "$ud" ] && { if [ "$dry" = 1 ]; then say "  (dry run) rmdir $ud if empty"; else rmdir "$ud" 2>/dev/null || true; fi; }
  done
  say "removed $ul: $ut"
}

# -- verify / doctor --------------------------------------------------------------------------------------------
ck() { if [ "$2" = 0 ]; then say "PASS  $1: $3"; else say "FAIL  $1: $3"; vbad=1; fi; }
st() { if "$@"; then echo 0; else echo 1; fi; }
verify_one() { # returns 0 pass, 1 fail, 2 not installed
  vl=$1; vt=$2; vbad=0
  if ! present "$vt"; then say "-     $vl: not installed ($vt)"; return 2; fi
  is_link "$vt" && say "WARN  $vl: $vt is a symbolic link or junction; update and uninstall will not work through it"
  vours=$(st ours "$vt")
  ck "$vl" "$vours" "installed by this package"
  ck "$vl" "$(st has '^disable-model-invocation: true' "$vt/SKILL.md")" "manual-only flag for Claude Code"
  ck "$vl" "$(st has '^[[:space:]]+allow_implicit_invocation: false' "$vt/agents/openai.yaml")" "manual-only policy for Codex"
  ck "$vl" "$(st has '^version: 1\.' "$vt/references/ADM-SPEC.md")" "bundled specification 1.x present"
  if [ "$vours" = 0 ]; then
    vcur=$(manifest "$vt")
    ck "$vl" "$(st test "$vcur" = "$(recorded "$vt")")" "no local changes since install"
    say "INFO  $vl: installed v$(marker_version "$vt"), specification $(spec_version "$vt")"
    if [ "$vcur" = "$(manifest "$src")" ]; then say "PASS  $vl: matches this package (v$version)"
    else say "INFO  $vl: differs from this package (installed v$(marker_version "$vt"), package v$version); run update"; fi
  fi
  return $vbad
}

on_path() { command -v "$1" >/dev/null 2>&1; }
detect() { # prints what was found for each provider and why
  say "Looking for Claude Code and Codex:"
  dc=""; [ -d "$claude_base" ] && dc="$claude_base exists"
  on_path claude && dc="${dc:+$dc; }'claude' command on PATH"
  say "  Claude Code: ${dc:-not found (no $claude_base folder, no 'claude' command)}"
  dx=""; [ -d "$codex_home" ] && dx="$codex_home exists"
  [ -d "$home/.agents" ] && dx="${dx:+$dx; }$home/.agents exists"
  on_path codex && dx="${dx:+$dx; }'codex' command on PATH"
  say "  Codex:       ${dx:-not found (no $codex_home or $home/.agents folder, no 'codex' command)}"
}

doctor_hints() {
  say ""
  say "Environment hints:"
  detect | sed 's/^/  /'
  for dh_t in "$claude_t" "$agents_t" "$legacy_t"; do
    dh_l=$(label_of "$dh_t"); dh_r=$(stage_root "$dh_t")
    for dh_s in "$dh_r"/.adm-staging-*; do
      [ -f "$dh_s/.adm-staging" ] && say "  - An interrupted update left $dh_s. Run install or update again to finish or clean it up ($TROUBLE#an-update-was-interrupted)."
    done
    dh_p=$(newest_previous "$dh_l")
    [ -n "$dh_p" ] && say "  - $dh_l: a previous version (v$(marker_version "$dh_p/adm")) is kept for 'rollback'."
  done
  dh_v1=""; dh_v2=""
  ours "$claude_t" && dh_v1=$(marker_version "$claude_t")
  ours "$codex_t" && dh_v2=$(marker_version "$codex_t")
  if [ -n "$dh_v1" ] && [ -n "$dh_v2" ] && [ "$dh_v1" != "$dh_v2" ]; then
    say "  - Claude Code has v$dh_v1 but Codex has v$dh_v2. Run update so both use the same version."
  fi
  case "$(uname -s 2>/dev/null)" in
    MINGW*|MSYS*|CYGWIN*) say "  - Codex on Windows: its default sandbox can block reading skill files; if \$adm stops because it cannot read the specification, see $TROUBLE#codex-on-windows-blocks-every-read." ;;
  esac
  say "  - ADM never changes permission modes. Avoid bypass modes (for example --dangerously-skip-permissions, or Codex's"
  say "    full-access/no-approval modes) with ADM: they remove the runtime safety net ADM relies on (docs/LIMITATIONS.md)."
  say "  - After installing or updating, start a NEW session: open sessions keep the version they loaded."
}

# -- releases ---------------------------------------------------------------------------------------------------
offline_hint() {
  say "  Offline path: on any connection, download autonomous-delivery-mode-v<version>.tar.gz and SHA256SUMS from"
  say "  https://github.com/$REPO_SLUG/releases/latest into one folder, then run:"
  say "    sh install.sh update --from-zip <folder>/autonomous-delivery-mode-v<version>.tar.gz"
}
http_get() { # $1 url, $2 output file
  if ! on_path curl; then
    say "ERROR: curl is needed to download releases, and it was not found. Nothing was changed."; offline_hint; return 1
  fi
  if [ -n "$test_source" ]; then hg_p='=http'; else hg_p='=https'; fi
  # -q ignores any ~/.curlrc; only https is allowed, also for redirects (GitHub serves assets from its CDN).
  hg_code=$(curl -q -sS -L --proto "$hg_p" --proto-redir "$hg_p" --connect-timeout 20 --max-time 300 \
    -H 'User-Agent: adm-installer' -H 'Accept: application/vnd.github+json' \
    -o "$2" -w '%{http_code}' "$1" 2>"$tmp/curl.err") || hg_code="000"
  case "$hg_code" in
    200) return 0 ;;
    403|429)
      if grep -qi 'rate limit' "$2" 2>/dev/null; then
        say "ERROR: GitHub's API rate limit was reached (about 60 checks per hour without signing in). Nothing was changed."
        say "  Try again later. See $TROUBLE#update-cannot-reach-github"
      else say "ERROR: GitHub refused the request (HTTP $hg_code). Nothing was changed. See $TROUBLE#update-cannot-reach-github"; fi
      offline_hint; return 1 ;;
    404) say "ERROR: not found on GitHub (HTTP 404): $1. Nothing was changed."; return 1 ;;
    000)
      say "ERROR: could not reach GitHub (offline, proxy or firewall?): $(head -n 1 "$tmp/curl.err" 2>/dev/null | clean_text)"
      say "  Nothing was changed. See $TROUBLE#update-cannot-reach-github"
      offline_hint; return 1 ;;
    *) say "ERROR: the download failed (HTTP $hg_code): $1. Nothing was changed."; offline_hint; return 1 ;;
  esac
}
fetch_latest() { # sets rel_tag and rel_ver from the official "latest stable release"
  if [ -n "$test_source" ]; then fl_api="$test_source/releases/latest"; else fl_api=$OFFICIAL_API; fi
  http_get "$fl_api" "$tmp/latest.json" || return 1
  fl_lines=$(tr ',{}' '\n\n\n' < "$tmp/latest.json")
  rel_tag=$(printf '%s\n' "$fl_lines" | sed -n 's/^[[:space:]]*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)"[[:space:]]*$/\1/p' | head -n 1)
  if ! printf '%s' "$rel_tag" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'; then
    say "ERROR: the latest release has an unexpected tag ($(printf '%s' "$rel_tag" | clean_text)). Nothing was changed."; return 1
  fi
  if printf '%s\n' "$fl_lines" | grep -Eq '^[[:space:]]*"(draft|prerelease)"[[:space:]]*:[[:space:]]*true'; then
    say "ERROR: the release offered as latest is a draft or pre-release; only stable releases are installed. Nothing was changed."; return 1
  fi
  rel_ver=${rel_tag#v}
}
asset_url() { if [ -n "$test_source" ]; then say "$test_source/download/$rel_tag/$1"; else say "$OFFICIAL_DL/$rel_tag/$1"; fi; }

verify_checksum() { # $1 archive, $2 its file name, $3 SHA256SUMS file (unless --sha256 was given)
  vc_actual=$(sha "$1" | tr 'A-F' 'a-f')
  if [ -n "$sha_arg" ]; then vc_expected=$sha_arg; vc_from="--sha256"
  else
    if [ ! -f "$3" ]; then
      say "REFUSED: no SHA256SUMS file next to $1, so the archive cannot be verified. Nothing was changed."
      say "  Download SHA256SUMS from the same release into the same folder, or pass --sha256 <hash>."
      return 1
    fi
    vc_expected=$(tr -d '\r' < "$3" | awk -v n="$2" '{ f = $2; sub(/^\*/, "", f); if (f == n) { print tolower($1); exit } }')
    vc_from="SHA256SUMS"
    if [ -z "$vc_expected" ]; then say "REFUSED: SHA256SUMS has no entry for $2. Nothing was changed."; return 1; fi
  fi
  if [ "$vc_actual" != "$vc_expected" ]; then
    say "REFUSED: checksum mismatch for $2 (expected $vc_expected, got $vc_actual)."
    say "  The download is corrupt or has been tampered with. Nothing was changed. See $TROUBLE#checksum-mismatch"
    return 1
  fi
  checks="SHA-256 checksum matched ($vc_from)"
  return 0
}

# Releases from this version on are built in CI with a GitHub artifact attestation.
FIRST_ATTESTED=1.0.1
# Official archives published before attestations existed, by SHA-256. An archive that claims an older version must
# be one of these, so a doctored archive can't avoid the attestation rule by calling itself an old version.
PRE_ATTESTED="1.0.0 fdbef15f8fa8e9b34573c04e10d1973dafd01533e650543ad53150f1ab4c70a4"
pre_attested_check() { # $1 archive, $2 version
  ver_lt "$2" "$FIRST_ATTESTED" || return 0
  pa_d=$(sha "$1" | tr 'A-F' 'a-f')
  if [ "$PRE_ATTESTED" = "$2 $pa_d" ]; then return 0; fi
  say "REFUSED: this archive says it is v$2, but it is not the official v$2 archive (unknown SHA-256 $pa_d). Nothing was changed."
  say "  See $TROUBLE#attestation-failed"
  return 1
}
# $1 archive, $2 its version. When gh can query GitHub: a release that should have an attestation must have one
# that verifies, otherwise the update is aborted. When gh is missing or can't query, that is disclosed.
attestation_check() {
  ac_gh=""
  if [ -n "$test_gh" ]; then [ "$test_gh" != none ] && ac_gh=$test_gh
  elif [ -n "$test_source" ]; then
    checks="$checks; attestation NOT CHECKED (test release source)"; return 0
  elif on_path gh; then ac_gh=gh; fi
  if [ -z "$ac_gh" ]; then
    say "NOTE: attestation not checked: the GitHub CLI (gh) is not installed. Integrity rests on the checksum over HTTPS."
    checks="$checks; attestation NOT CHECKED (gh not installed)"; return 0
  fi
  if ! "$ac_gh" attestation verify --help >/dev/null 2>&1; then
    say "NOTE: attestation not checked: this gh version has no 'attestation' command."
    checks="$checks; attestation NOT CHECKED (gh too old)"; return 0
  fi
  ac_digest=$(sha "$1" | tr 'A-F' 'a-f')
  ac_found=0
  if ac_out=$("$ac_gh" api "repos/$REPO_SLUG/attestations/sha256:$ac_digest" 2>&1); then
    printf '%s' "$ac_out" | grep -q '"bundle"' && ac_found=1
  elif ! printf '%s' "$ac_out" | grep -q 'HTTP 404'; then
    say "NOTE: attestation not checked: gh could not query GitHub (not signed in, or offline)."
    checks="$checks; attestation NOT CHECKED (gh could not query GitHub)"; return 0
  fi
  if [ "$ac_found" = 1 ]; then
    if "$ac_gh" attestation verify "$1" --repo "$REPO_SLUG" >/dev/null 2>&1; then
      say "attestation: verified with gh attestation verify ($REPO_SLUG)"
      checks="$checks; GitHub artifact attestation verified"; return 0
    fi
    say "ABORTED: this archive has a GitHub artifact attestation, but it did NOT verify. Nothing was changed."
    say "  Do not install this file. See $TROUBLE#attestation-failed"
    return 1
  fi
  if ! ver_lt "$2" "$FIRST_ATTESTED"; then
    say "ABORTED: v$2 should have a GitHub artifact attestation, but none exists for this archive. Nothing was changed."
    say "  The file may not be the official build. Do not install it. See $TROUBLE#attestation-failed"
    return 1
  fi
  say "NOTE: v$2 was published before releases carried attestations; the archive matched the official v$2 SHA-256."
  checks="$checks; attestation NOT AVAILABLE for v$2"; return 0
}

archive_list() { # $1 archive: entry names, one per line
  case "$1" in
    *.zip) unzip -Z1 "$1" ;;
    *) tar -tzf - < "$1" ;;
  esac
}
archive_kinds_ok() { # $1 archive: true when every entry is a regular file or a folder (no links or devices)
  case "$1" in
    *.zip) ! unzip -Z "$1" 2>/dev/null | grep -q '^[lbcps]' ;;
    *) ak_l=$(tar -tvzf - < "$1" 2>/dev/null) && [ -n "$ak_l" ] && ! printf '%s\n' "$ak_l" | grep -q '^[^-d]' ;;
  esac
}
unpack() { # $1 archive, $2 empty folder
  case "$1" in
    *.zip)
      if ! on_path unzip; then say "ERROR: 'unzip' is not installed; use the .tar.gz archive of the release instead."; return 1; fi
      unzip -q -o "$1" -d "$2" ;;
    *) (cd "$2" && tar -xzf -) < "$1" ;;
  esac
}
# Lists, checks and unpacks a release archive into $tmp/x; sets rel_root (the unpacked release folder) and rel_ver.
open_release() { # $1 archive
  if ! or_list=$(archive_list "$1" 2>/dev/null) || [ -z "$or_list" ]; then
    say "REFUSED: $1 is not a readable .tar.gz or .zip archive. Nothing was changed."; return 1
  fi
  or_top=$(printf '%s\n' "$or_list" | head -n 1 | cut -d/ -f1)
  if ! printf '%s' "$or_top" | grep -Eq "^$DIST-v[0-9]+\.[0-9]+\.[0-9]+\$"; then
    say "REFUSED: $1 is not an ADM release archive (unexpected top folder '$(printf '%s' "$or_top" | clean_text)'). Nothing was changed."; return 1
  fi
  if printf '%s\n' "$or_list" | grep -Ev "^$or_top(/|\$)" | grep -q .; then
    say "REFUSED: $1 contains files outside its release folder. Nothing was changed."; return 1
  fi
  if printf '%s\n' "$or_list" | grep -Eq '(^|/)\.\.(/|$)|^/|\\|^[A-Za-z]:'; then
    say "REFUSED: $1 contains unsafe paths. Nothing was changed."; return 1
  fi
  if ! archive_kinds_ok "$1"; then
    say "REFUSED: $1 contains links or other special entries; only files and folders are accepted. Nothing was changed."; return 1
  fi
  or_ver=${or_top#"$DIST-v"}
  if [ -n "${rel_ver:-}" ] && [ "$or_ver" != "$rel_ver" ]; then
    say "REFUSED: the archive is v$or_ver but the release is v$rel_ver. Nothing was changed."; return 1
  fi
  rel_ver=$or_ver
  mkdir "$tmp/x" || return 1
  if ! unpack "$1" "$tmp/x"; then say "ERROR: unpacking $1 failed. Nothing was changed."; return 1; fi
  if [ -n "$(find "$tmp/x" -type l)" ]; then say "REFUSED: the archive contains symbolic links. Nothing was changed."; return 1; fi
  rel_root="$tmp/x/$or_top"
  if [ "$(tr -d ' \r\n' < "$rel_root/VERSION" 2>/dev/null)" != "$rel_ver" ]; then
    say "REFUSED: the archive's VERSION file does not say $rel_ver. Nothing was changed."; return 1
  fi
  if ! or_why=$(validate_skill "$rel_root/skill/adm"); then
    say "REFUSED: the skill in the archive failed validation ($or_why). Nothing was changed."; return 1
  fi
  if [ -f "$rel_root/skill/adm/$MARKER" ]; then say "REFUSED: the archive contains an install marker. Nothing was changed."; return 1; fi
  return 0
}

changelog_since() { # $1 CHANGELOG file, $2 oldest installed version: the sections newer than it (max 40 lines)
  [ -f "$1" ] || return 0
  awk -v old="$2" 'BEGIN { p = 0 } /^## / { if (index($0, "## " old " ") == 1 || $0 == "## " old) exit; p = 1 } p { print }' "$1" \
    | head -n 40 | clean_text | sed 's/^/  | /'
}

installed_targets() { # the marked or present copies an update/rollback/check-update applies to
  if [ "$want_claude" = 0 ] && [ "$want_codex" = 0 ]; then
    it_list="$claude_t
$agents_t"
    present "$legacy_t" && it_list="$it_list
$legacy_t"
  else
    it_list=""
    [ "$want_claude" = 1 ] && it_list="$claude_t"
    [ "$want_codex" = 1 ] && it_list="${it_list:+$it_list
}$codex_t"
  fi
  printf '%s\n' "$it_list"
}

release_update() {
  tmp=$(mktemp -d 2>/dev/null) || { say "ERROR: could not create a temporary folder."; exit 1; }
  trap 'rm -rf "$tmp"' EXIT
  ru_targets=$(installed_targets); ru_any=0; ru_need=0; ru_oldest=""
  printf '%s\n' "$ru_targets" > "$tmp/targets"
  while IFS= read -r ru_t; do cleanup_stale "$ru_t" "$(label_of "$ru_t")"; done < "$tmp/targets"
  while IFS= read -r ru_t; do
    present "$ru_t" || continue
    ru_any=1
    if ours "$ru_t" && ! is_link "$ru_t"; then
      ru_v=$(marker_version "$ru_t")
      { [ -z "$ru_oldest" ] || ver_lt "$ru_v" "$ru_oldest"; } && ru_oldest=$ru_v
    else ru_need=1; fi
  done < "$tmp/targets"
  if [ "$ru_any" = 0 ]; then
    say "ADM is not installed in the selected locations, so there is nothing to update."
    say "  Install it first with: sh install.sh"
    exit 1
  fi
  checks=""
  if [ -n "$from_zip" ]; then
    [ -f "$from_zip" ] || { say "ERROR: $from_zip does not exist."; exit 1; }
    ru_archive=$(abspath "$from_zip"); ru_name=$(basename "$ru_archive")
    say "Updating from the archive $ru_archive"
    verify_checksum "$ru_archive" "$ru_name" "$(dirname "$ru_archive")/SHA256SUMS" || exit 1
    say "checksum: OK"
    rel_ver=""
  else
    if [ -n "$test_source" ]; then say "Checking the TEST release source $test_source (tests only)"
    else say "Checking the latest official release of $REPO_SLUG on GitHub"; fi
    fetch_latest || exit 1
    say "latest stable release: v$rel_ver; installed: v${ru_oldest:-?}"
    if [ "$ru_need" = 0 ] && [ -n "$ru_oldest" ] && ! ver_lt "$ru_oldest" "$rel_ver"; then
      say "Already up to date (installed v$ru_oldest, latest v$rel_ver). Nothing was changed."; exit 0
    fi
    ru_name="$DIST-v$rel_ver.tar.gz"; ru_archive="$tmp/$ru_name"
    say "downloading $ru_name and SHA256SUMS"
    http_get "$(asset_url "$ru_name")" "$ru_archive" || exit 1
    http_get "$(asset_url SHA256SUMS)" "$tmp/SHA256SUMS" || exit 1
    verify_checksum "$ru_archive" "$ru_name" "$tmp/SHA256SUMS" || exit 1
    say "checksum: OK"
  fi
  open_release "$ru_archive" || exit 1
  pre_attested_check "$ru_archive" "$rel_ver" || exit 1
  attestation_check "$ru_archive" "$rel_ver" || exit 1
  if [ -n "$ru_oldest" ] && is_major_change "$ru_oldest" "$rel_ver"; then
    say ""
    say "v$rel_ver is a new MAJOR version. Compatibility notes from its CHANGELOG:"
    changelog_since "$rel_root/CHANGELOG.md" "$ru_oldest"
    if [ "$allow_major" != 1 ]; then
      say "Nothing was changed. To install it anyway, re-run with --allow-major. See $TROUBLE#major-version-updates"
      exit 1
    fi
  fi
  ru_rc=0
  while IFS= read -r ru_t; do
    if present "$ru_t" && ours "$ru_t" && ! is_link "$ru_t" && ver_lt "$rel_ver" "$(marker_version "$ru_t")"; then
      say "left as is $(label_of "$ru_t"): v$(marker_version "$ru_t") is newer than v$rel_ver"
      note "$(label_of "$ru_t"): left as is (newer than the release)"; continue
    fi
    deploy_one "$(label_of "$ru_t")" "$ru_t" "$rel_root/skill/adm" "$rel_ver" update || ru_rc=1
  done < "$tmp/targets"
  say ""
  say "Summary:$summary"
  say "Checks: $checks"
  if [ -n "$ru_oldest" ] && ver_lt "$ru_oldest" "$rel_ver"; then
    say "What changed since v$ru_oldest (from the release's CHANGELOG):"
    changelog_since "$rel_root/CHANGELOG.md" "$ru_oldest"
  fi
  say "The release's own scripts were not run. Only its skill folder was installed."
  if [ "$ru_rc" = 0 ]; then
    say "Next: start a NEW Claude Code or Codex session. Sessions that are already open keep the old version until restarted."
  else
    say "Some providers were not updated (see above). Providers that failed keep their previous version."
  fi
  exit $ru_rc
}

check_update() {
  tmp=$(mktemp -d 2>/dev/null) || { say "ERROR: could not create a temporary folder."; exit 1; }
  trap 'rm -rf "$tmp"' EXIT
  say "Installed:"
  cu_oldest=""
  for cu_t in "$claude_t" "$agents_t" "$legacy_t"; do
    cu_from=""
    if present "$cu_t" && ours "$cu_t"; then cu_from=$cu_t; cu_note=""
    elif ! present "$cu_t"; then
      for cu_s in "$(stage_root "$cu_t")"/.adm-staging-*; do
        if [ -f "$cu_s/.adm-staging" ] && [ "$(sed -n 's/^target=//p' "$cu_s/.adm-staging")" = "$cu_t" ] && ours "$cu_s/old"; then
          cu_from="$cu_s/old"; cu_note=" - moved aside by an interrupted update; run update or rollback to restore it"
        fi
      done
    fi
    if [ -n "$cu_from" ]; then
      cu_v=$(marker_version "$cu_from"); say "  $(label_of "$cu_t"): v$cu_v ($cu_t$cu_note)"
      { [ -z "$cu_oldest" ] || ver_lt "$cu_v" "$cu_oldest"; } && cu_oldest=$cu_v
    fi
  done
  [ -n "$cu_oldest" ] || say "  (no copy installed by this package was found)"
  if [ -n "$test_source" ]; then say "Checking the TEST release source $test_source (tests only)"
  else say "Checking the latest official release of $REPO_SLUG on GitHub"; fi
  fetch_latest || exit 1
  say "Latest stable release: v$rel_ver (https://github.com/$REPO_SLUG/releases/tag/$rel_tag)"
  if [ -z "$cu_oldest" ]; then say "Install it with the instructions in README.md."
  elif ver_lt "$cu_oldest" "$rel_ver"; then
    if is_major_change "$cu_oldest" "$rel_ver"; then
      say "A new MAJOR version is available. Read its release notes; updating needs --allow-major."
    else say "An update is available."; fi
    say "To update: sh install.sh update --from-release"
  else say "You are up to date."; fi
  say "Nothing was changed."
  exit 0
}

rollback() {
  rb_rc=0; rb_any=0
  rb_list=$(installed_targets)
  while IFS= read -r rb_t; do
    rb_l=$(label_of "$rb_t")
    rb_p=$(newest_previous "$rb_l")
    if [ -z "$rb_p" ]; then
      present "$rb_t" && say "nothing to roll back $rb_l: no previous version is kept in $backups/previous/$rb_l"
      continue
    fi
    rb_any=1
    rb_from="$rb_p/adm"
    if ! ours "$rb_from" || [ "$(manifest "$rb_from")" != "$(recorded "$rb_from")" ] || ! rb_why=$(validate_skill "$rb_from"); then
      say "FAILED $rb_l: the kept copy in $rb_p is damaged or incomplete; nothing was changed."; rb_rc=1; continue
    fi
    consume_after=$rb_p
    deploy_one "$rb_l" "$rb_t" "$rb_from" "$(marker_version "$rb_from")" rollback || rb_rc=1
    consume_after=""
  done <<EOF
$rb_list
EOF
  if [ "$rb_any" = 0 ]; then say "Nothing to roll back: no previous version is kept. (Updates keep one from v1.0.1 on.)"; exit 1; fi
  say ""
  say "Summary:$summary"
  [ "$rb_rc" = 0 ] && say "Next: start a NEW session so the agent loads the restored version."
  exit $rb_rc
}

# -- main -------------------------------------------------------------------------------------------------------
case "$action" in
  install|update)
    if [ "$from_release" = 1 ] || [ -n "$from_zip" ]; then release_update; fi
    check_source
    if [ "$want_claude" = 0 ] && [ "$want_codex" = 0 ]; then
      if [ "$action" = update ]; then want_claude=1; want_codex=1
      else
        detect
        [ -d "$claude_base" ] && want_claude=1
        { [ -d "$codex_home" ] || [ -d "$home/.agents" ]; } && want_codex=1
        if [ "$want_claude" = 0 ] && [ "$want_codex" = 0 ]; then
          say "No Claude Code or Codex configuration found (looked for $claude_base and $codex_home)."
          say "Install a provider and start it once, or choose explicitly with --claude and/or --codex."
          exit 1
        fi
        [ "$want_claude" = 0 ] && say "  -> not installing for Claude Code (add --claude to install anyway)"
        [ "$want_codex" = 0 ] && say "  -> not installing for Codex (add --codex to install anyway)"
      fi
    fi
    rc=0
    if [ "$want_claude" = 1 ]; then deploy_one claude "$claude_t" "$src" "$version" "$action" || rc=1; fi
    if [ "$want_codex" = 1 ]; then deploy_one "$(label_of "$codex_t")" "$codex_t" "$src" "$version" "$action" || rc=1; fi
    if [ "$action" = update ] && [ "$want_codex" = 1 ] && [ "$legacy" = 0 ] && present "$legacy_t" && ours "$legacy_t"; then
      deploy_one codex-legacy "$legacy_t" "$src" "$version" update || rc=1
    elif [ "$want_codex" = 1 ] && present "$codex_other"; then
      say "WARNING: another 'adm' skill exists at $codex_other; Codex may list two."
    fi
    say ""
    say "Result:$summary"
    if [ "$rc" = 0 ] && [ "$dry" = 0 ]; then
      say "Done. Start a NEW session, then type:  /adm <your task>  (Claude Code)  or  \$adm <your task>  (Codex)."
      say "Check the installation any time with: sh install.sh doctor"
    elif [ "$rc" != 0 ]; then
      say "Some providers were not changed (see above). Run 'sh install.sh doctor' for details."
    fi
    exit $rc ;;
  check-update) check_update ;;
  rollback) rollback ;;
  uninstall)
    [ "$want_claude" = 0 ] && [ "$want_codex" = 0 ] && { want_claude=1; want_codex=1; }
    rc=0
    if [ "$want_claude" = 1 ]; then uninstall_one claude "$claude_t" || rc=1; fi
    if [ "$want_codex" = 1 ]; then uninstall_one "$(label_of "$codex_t")" "$codex_t" || rc=1; fi
    say "ADM progress records in your projects (.adm/ folders) were not touched."
    exit $rc ;;
  verify|doctor)
    [ "$want_claude" = 0 ] && [ "$want_codex" = 0 ] && { want_claude=1; want_codex=1; }
    rc=0; found=0
    if [ "$want_claude" = 1 ]; then
      if verify_one claude "$claude_t"; then found=1; else [ $? = 2 ] || { rc=1; found=1; }; fi
    fi
    if [ "$want_codex" = 1 ]; then
      if verify_one "$(label_of "$codex_t")" "$codex_t"; then found=1; else [ $? = 2 ] || { rc=1; found=1; }; fi
    fi
    for o in "$codex_other" "$claude_base/commands/adm.md" "$codex_home/prompts/adm.md"; do
      if present "$o"; then say "WARN  another 'adm' definition exists at $o (it may compete with this one)"; fi
    done
    [ "$action" = doctor ] && doctor_hints
    if [ "$found" = 0 ]; then say "VERIFY: FAIL (ADM is not installed)"; exit 1; fi
    if [ "$rc" = 0 ]; then say "VERIFY: PASS"; else say "VERIFY: FAIL"; fi
    exit $rc ;;
esac

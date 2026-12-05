#!/bin/sh
# Autonomous Delivery Mode (ADM) installer for macOS, Linux and Git Bash on Windows.
#
#   sh install.sh [install|update|verify|uninstall] [--claude] [--codex] [--codex-legacy] [--force] [--dry-run]
#
# It only creates or removes the skill folder "adm" (plus a small marker file inside it) in:
#   Claude Code: ${CLAUDE_CONFIG_DIR:-~/.claude}/skills/adm
#   Codex:       ~/.agents/skills/adm   (or ${CODEX_HOME:-~/.codex}/skills/adm with --codex-legacy)
# It never edits instruction files, settings, permissions, hooks or MCP configuration, never contacts the network,
# and never touches ADM progress records in your projects. See docs/INSTALL.md.
set -eu

DIST=autonomous-delivery-mode
MARKER=.adm-install
here=$(cd "$(dirname "$0")" && pwd)
src="$here/skill/adm"
version=$(tr -d ' \r\n' < "$here/VERSION" 2>/dev/null || echo unknown)

usage() {
  sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
}

action=install; want_claude=0; want_codex=0; legacy=0; force=0; dry=0
for a in "$@"; do
  case "$a" in
    install|update|verify|uninstall) action=$a ;;
    --claude) want_claude=1 ;;
    --codex) want_codex=1 ;;
    --codex-legacy) legacy=1 ;;
    --force) force=1 ;;
    --dry-run) dry=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $a" >&2; usage >&2; exit 2 ;;
  esac
done

home="${HOME:?HOME is not set}"
claude_base="${CLAUDE_CONFIG_DIR:-$home/.claude}"
codex_home="${CODEX_HOME:-$home/.codex}"
if [ "$legacy" = 1 ]; then
  codex_t="$codex_home/skills/adm"; codex_other="$home/.agents/skills/adm"
else
  codex_t="$home/.agents/skills/adm"; codex_other="$codex_home/skills/adm"
fi
claude_t="$claude_base/skills/adm"

say() { printf '%s\n' "$*"; }
run() { if [ "$dry" = 1 ]; then say "  (dry run) $*"; else "$@"; fi; }

sha() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | cut -d' ' -f1
  else openssl dgst -sha256 "$1" | sed 's/.*= *//'; fi
}

# "<sha256> <relative path>" for every file in a folder except the marker, sorted bytewise.
manifest() {
  (cd "$1" && find . -type f ! -name "$MARKER" | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r f; do
    printf '%s %s\n' "$(sha "$f")" "$f"
  done)
}
recorded() { sed -n 's/^file=//p' "$1/$MARKER"; }
ours() { [ -f "$1/$MARKER" ] && grep -q "^dist=$DIST\$" "$1/$MARKER"; }
marker_version() { sed -n 's/^version=//p' "$1/$MARKER" | head -n 1; }

backup() {
  bk="$home/.adm-backups/$(date +%Y%m%d-%H%M%S)-$2"
  run mkdir -p "$bk"
  run cp -R "$1" "$bk/"
  say "  backed up $1 -> $bk/adm"
}

write_marker() {
  {
    say "# Autonomous Delivery Mode install marker, written by the installer. Do not edit or delete it:"
    say "# update and uninstall use it to recognize this installation and detect local changes."
    say "dist=$DIST"
    say "version=$version"
    printf '%s' "$2"
    manifest "$1" | sed 's/^/file=/'
  } > "$1/$MARKER"
}

check_source() {
  [ -f "$src/SKILL.md" ] && [ -f "$src/agents/openai.yaml" ] && [ -f "$src/references/ADM-SPEC.md" ] \
    && [ -f "$src/references/ADM-RECORD-FORMAT.md" ] \
    && grep -q '^disable-model-invocation: true' "$src/SKILL.md" \
    && grep -Eq '^[[:space:]]+allow_implicit_invocation: false' "$src/agents/openai.yaml" \
    || { say "ERROR: the package is incomplete or altered (expected skill/adm next to this script)."; exit 1; }
}

install_one() { # $1 = label, $2 = target folder
  t=$2; created=""
  if [ -e "$t" ]; then
    if ! ours "$t"; then
      if [ "$force" = 1 ]; then
        backup "$t" "$1"; run rm -rf "$t"
      else
        say "REFUSED $1: an 'adm' skill that this package did not install exists at $t."
        say "  It was left untouched. Inspect it; re-run with --force to back it up and replace it."
        return 1
      fi
    else
      cur=$(manifest "$t"); rec=$(recorded "$t")
      if [ "$cur" != "$rec" ]; then
        if [ "$force" = 1 ]; then
          backup "$t" "$1"
        else
          say "REFUSED $1: the installed skill at $t has local changes:"
          printf '%s\n%s\n' "$rec" "$cur" | LC_ALL=C sort | uniq -u | cut -d' ' -f2- | LC_ALL=C sort -u | sed 's/^/    /'
          say "  Nothing was overwritten. Keep a copy of your changes, then re-run with --force (it backs them up first)."
          return 1
        fi
      elif [ "$cur" = "$(manifest "$src")" ] && [ "$(marker_version "$t")" = "$version" ]; then
        say "up to date $1: $t (v$version)"
        return 0
      fi
      created=$(sed -n '/^created=/p' "$t/$MARKER")
      [ -n "$created" ] && created="$created
"
      say "updating $1: v$(marker_version "$t") -> v$version"
      run rm -rf "$t"
    fi
  else
    if [ "$action" = update ]; then say "not installed $1: $t (skipped)"; return 0; fi
    p=$(dirname "$t")
    while [ ! -d "$p" ]; do created="${created}created=$p
"; p=$(dirname "$p"); done
  fi
  run mkdir -p "$t"
  run cp -R "$src/." "$t/"
  if [ "$dry" = 1 ]; then say "  (dry run) write $t/$MARKER"; else write_marker "$t" "$created"; fi
  say "installed $1: $t (v$version)"
}

uninstall_one() {
  t=$2
  if [ ! -e "$t" ]; then say "not installed $1: $t"; return 0; fi
  if ! ours "$t"; then
    say "LEFT UNTOUCHED $1: $t was not installed by this package. Remove it by hand if you want it gone."
    return 1
  fi
  if [ "$(manifest "$t")" != "$(recorded "$t")" ]; then
    if [ "$force" = 1 ]; then backup "$t" "$1"; else
      say "REFUSED $1: $t has local changes. Nothing was removed. Re-run with --force to back them up and remove it."
      return 1
    fi
  fi
  dirs=$(sed -n 's/^created=//p' "$t/$MARKER")
  run rm -rf "$t"
  printf '%s\n' "$dirs" | while IFS= read -r d; do
    [ -n "$d" ] && [ -d "$d" ] && { if [ "$dry" = 1 ]; then say "  (dry run) rmdir $d if empty"; else rmdir "$d" 2>/dev/null || true; fi; }
  done
  say "removed $1: $t"
}

verify_one() {
  t=$2; bad=0
  if [ ! -e "$t" ]; then say "-     $1: not installed ($t)"; return 2; fi
  ck() { if eval "$2"; then say "PASS  $1: $3"; else say "FAIL  $1: $3"; bad=1; fi; }
  ck "$1" 'ours "$t"' "installed by this package"
  ck "$1" 'grep -q "^disable-model-invocation: true" "$t/SKILL.md" 2>/dev/null' "manual-only flag for Claude Code"
  ck "$1" 'grep -Eq "^[[:space:]]+allow_implicit_invocation: false" "$t/agents/openai.yaml" 2>/dev/null' "manual-only policy for Codex"
  ck "$1" 'grep -q "^version: 1\." "$t/references/ADM-SPEC.md" 2>/dev/null' "bundled specification 1.x present"
  if ours "$t"; then
    ck "$1" '[ "$(manifest "$t")" = "$(recorded "$t")" ]' "no local changes since install"
    if [ "$(manifest "$t")" = "$(manifest "$src")" ]; then say "PASS  $1: matches this package (v$version)"
    else say "INFO  $1: differs from this package (installed v$(marker_version "$t"), package v$version); run update"; fi
  fi
  return $bad
}

case "$action" in
  install|update)
    check_source
    if [ "$want_claude" = 0 ] && [ "$want_codex" = 0 ]; then
      [ -d "$claude_base" ] && want_claude=1
      { [ -d "$codex_home" ] || [ -d "$home/.agents" ]; } && want_codex=1
      if [ "$action" = update ]; then want_claude=1; want_codex=1; fi
      if [ "$want_claude" = 0 ] && [ "$want_codex" = 0 ]; then
        say "No Claude Code or Codex configuration found (looked for $claude_base and $codex_home)."
        say "Install a provider first, or choose explicitly with --claude and/or --codex."
        exit 1
      fi
    fi
    rc=0
    [ "$want_claude" = 1 ] && { install_one claude "$claude_t" || rc=1; }
    [ "$want_codex" = 1 ] && { install_one codex "$codex_t" || rc=1; }
    [ "$want_codex" = 1 ] && [ -e "$codex_other" ] && say "WARNING: another 'adm' skill exists at $codex_other; Codex may list two."
    if [ "$rc" = 0 ] && [ "$action" = install ] && [ "$dry" = 0 ]; then
      say ""
      say "Done. Start a NEW session, then type:  /adm <your task>  (Claude Code)  or  \$adm <your task>  (Codex)."
    fi
    exit $rc ;;
  uninstall)
    [ "$want_claude" = 0 ] && [ "$want_codex" = 0 ] && { want_claude=1; want_codex=1; }
    rc=0
    [ "$want_claude" = 1 ] && { uninstall_one claude "$claude_t" || rc=1; }
    [ "$want_codex" = 1 ] && { uninstall_one codex "$codex_t" || rc=1; }
    say "ADM progress records in your projects (.adm/ folders) were not touched."
    exit $rc ;;
  verify)
    [ "$want_claude" = 0 ] && [ "$want_codex" = 0 ] && { want_claude=1; want_codex=1; }
    rc=0; found=0
    if [ "$want_claude" = 1 ]; then verify_one claude "$claude_t" && found=1 || { [ $? = 2 ] || { rc=1; found=1; }; }; fi
    if [ "$want_codex" = 1 ]; then verify_one codex "$codex_t" && found=1 || { [ $? = 2 ] || { rc=1; found=1; }; }; fi
    for o in "$codex_other" "$claude_base/commands/adm.md" "$codex_home/prompts/adm.md"; do
      [ -e "$o" ] && say "WARN  another 'adm' definition exists at $o (it may compete with this one)"
    done
    [ "$found" = 0 ] && { say "VERIFY: FAIL (ADM is not installed)"; exit 1; }
    if [ "$rc" = 0 ]; then say "VERIFY: PASS"; else say "VERIFY: FAIL"; fi
    exit $rc ;;
esac

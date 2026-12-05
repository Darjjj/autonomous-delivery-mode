#!/bin/sh
# Autonomous Delivery Mode (ADM) installer for macOS, Linux and Git Bash on Windows.
#
#   sh install.sh [install|update|verify|doctor|uninstall|check-update|rollback|version] [options]
#   sh install.sh --help      all actions and options
#
# The installer and the resident updater are one program: skill/adm/tools/adm-update.sh, which is also installed
# with the skill. This file only runs it for the release folder it sits in. See docs/INSTALL.md.
here=$(cd "$(dirname "$0")" && pwd)
engine="$here/skill/adm/tools/adm-update.sh"
if [ ! -f "$engine" ]; then
  echo "ERROR: the package is incomplete or altered (expected skill/adm/tools/adm-update.sh next to this script)."
  exit 1
fi
exec sh "$engine" --package-root "$here" "$@"

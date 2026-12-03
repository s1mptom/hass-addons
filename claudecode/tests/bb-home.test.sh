#!/usr/bin/env bash
# Which bb install run.sh starts: `maintenance.sh bb-home` against fake dirs.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d "${TMPDIR:-/tmp}/bb-home.XXXXXX")
trap 'rm -rf "$t"' EXIT
export BB_APP_DIR=$t/bb-app BB_IMAGE_HOME=$t/opt-bb BB_IMAGE_RELEASE=$t/bb.release UPDATES_DIR=$t/updates
mkdir -p "$BB_IMAGE_HOME" "$BB_APP_DIR/v0.51.0-ha.1"
echo v0.50.1-ha.1 > "$BB_IMAGE_RELEASE"
home() { bash "$here/maintenance.sh" bb-home; }
expect() { [ "$(home)" = "$1" ] || { echo "FAIL $2: got $(home), want $1"; exit 1; }; echo "ok   $2"; }

expect "$BB_IMAGE_HOME" "no runtime install -> image"
echo v0.51.0-ha.1 > "$BB_APP_DIR/v0.51.0-ha.1/release"
ln -sfn "$BB_APP_DIR/v0.51.0-ha.1" "$BB_APP_DIR/current"
expect "$(cd "$BB_APP_DIR/v0.51.0-ha.1" && pwd -P)" "newer runtime install wins"
echo v0.51.0-ha.2 > "$BB_IMAGE_RELEASE"
expect "$BB_IMAGE_HOME" "newer image wins"
echo v0.51.0-ha.1 > "$BB_IMAGE_RELEASE"
expect "$BB_IMAGE_HOME" "same version -> image"
echo v0.50.1-ha.1 > "$BB_IMAGE_RELEASE"
touch "$BB_APP_DIR/current/bad"
expect "$BB_IMAGE_HOME" "install marked bad by the crash guard -> image"

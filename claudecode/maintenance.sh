#!/usr/bin/env bash
# Component inventory and forced upgrades for the Claude Code add-on.
#
#   maintenance.sh check [--json]     installed vs. latest for every component
#   maintenance.sh update [all|<id>]  upgrade one runtime component (or all), then
#                                     report; ids: claude python memsearch
#                                     playwright gh ha bb
#   maintenance.sh reapply            at start: re-run the updates applied before
#   maintenance.sh bb-home            print the bb install run.sh should start
#
# Driven by the Updates page in bb (the add-on's bb-plugin-updates) and, in the
# terminal, by `cc-check-updates` / `cc-update-all`.
#
# Supervisor recreates the container from the image on every start, so npm/pip
# and /usr/local/bin upgrades revert. Each component updated here is recorded in
# $UPDATES_DIR/applied and `reapply` upgrades it again at start. bb is different:
# it is installed into /data/bb-app (persistent) and the newer of that and the
# image's /opt/bb is started.
#
# The split that matters: some components are installed by package managers that
# work at runtime (npm, pip) and can be upgraded here without touching
# the image. Others are baked into the image by the Dockerfile as pinned
# tarballs/static binaries — Node and the Docker CLI. Upgrading
# those in place would be silently undone by the next add-on Update or Rebuild,
# so they are only *reported*, with a note to run a Rebuild.
#
# Every network lookup is best-effort: an unreachable registry prints `?` and
# never aborts the run, because this script executes on the add-on's startup path
# and must not be able to keep the terminal from coming up.

set -o pipefail

ACTION="${1:-check}"
PERSIST_DIR=/homeassistant/.claudecode
MS_VENV="$PERSIST_DIR/memsearch-venv"
UPDATES_DIR=${UPDATES_DIR:-/data/updates}
BB_APP_DIR=${BB_APP_DIR:-/data/bb-app}
BB_IMAGE_HOME=${BB_IMAGE_HOME:-/opt/bb}
BB_IMAGE_RELEASE=${BB_IMAGE_RELEASE:-/usr/local/share/bb.release}
BB_PID_FILE=/tmp/bb-app.pid
JSON=0
[ "${2:-}" = "--json" ] && JSON=1
JSON_ROWS=()

NET_TIMEOUT=20
fetch() { curl -sf --max-time "$NET_TIMEOUT" "$@" 2>/dev/null; }

# ---------------------------------------------------------------------------
# Reporting
# ---------------------------------------------------------------------------
OUTDATED=0
REBUILD_NEEDED=0

ver_or_unknown() { local v="$1"; [ -n "$v" ] && [ "$v" != "null" ] && echo "$v" || echo "?"; }

# report <id> <component> <installed> <latest> [rebuild] [note]
# "rebuild" marks a component that only an add-on update can move.
report() {
  local id="$1" name="$2" have latest kind="${5:-runtime}" note="${6:-}" status
  have=$(ver_or_unknown "$3"); latest=$(ver_or_unknown "$4")
  [ "$kind" = "rebuild" ] && kind=image
  if [ "$have" = "?" ]; then
    status="not_installed"
  elif [ "$latest" = "?" ]; then
    status="unknown"
  elif [ "$have" = "$latest" ]; then
    status="current"
  else
    status="outdated"
    if [ "$kind" = "image" ]; then REBUILD_NEEDED=$((REBUILD_NEEDED + 1)); else OUTDATED=$((OUTDATED + 1)); fi
  fi
  if [ "$JSON" = 1 ]; then
    JSON_ROWS+=("$(jq -nc --arg id "$id" --arg name "$name" --arg have "$have" --arg latest "$latest" \
      --arg kind "$kind" --arg status "$status" --arg note "$note" \
      '{id:$id,name:$name,installed:$have,latest:$latest,kind:$kind,status:$status,note:$note}')")
    return
  fi
  local label="$status"
  [ "$status" = outdated ] && [ "$kind" = image ] && label="outdated (needs add-on update)"
  printf '[INFO]   %-26s %-12s -> %-12s %s%s\n' "$name" "$have" "$latest" "$label" "${note:+ — $note}"
}

# ---------------------------------------------------------------------------
# Installed versions
# ---------------------------------------------------------------------------
have_claude()    { claude --version 2>/dev/null | awk '{print $1}'; }
have_memsearch() { [ -x "$MS_VENV/bin/pip" ] && "$MS_VENV/bin/pip" show memsearch 2>/dev/null | awk '/^Version:/{print $2}'; }
have_hassmcp()   { pip3 show hass-mcp 2>/dev/null | awk '/^Version:/{print $2}'; }
have_pwmcp()     { jq -r '.version // empty' /opt/playwright-mcp/node_modules/@playwright/mcp/package.json 2>/dev/null; }
have_gh()        { gh --version 2>/dev/null | head -1 | awk '{print $3}'; }
# `ha` has no --version flag, and `ha cli info` reports the Supervisor cli plugin
# (CalVer) rather than this binary, so the installed tag is stamped at download
# time — by the Dockerfile during the build, and by update_ha_cli below.
HA_VER_FILE=/usr/local/share/ha-cli.version
have_ha()        { cat "$HA_VER_FILE" 2>/dev/null; }
have_node()      { node --version 2>/dev/null | tr -d 'v'; }
have_docker()    { docker --version 2>/dev/null | awk '{print $3}' | tr -d ','; }
bb_image_tag()   { cat "$BB_IMAGE_RELEASE" 2>/dev/null; }
bb_data_tag()    { [ -f "$BB_APP_DIR/current/bad" ] || cat "$BB_APP_DIR/current/release" 2>/dev/null; }
# The install to start: /data/bb-app/current when it is newer than the image's
# (and not marked bad by run.sh's crash guard), else the image's /opt/bb.
bb_home() {
  local img data
  img=$(bb_image_tag | sed 's/^v//'); data=$(bb_data_tag | sed 's/^v//')
  if [ -n "$data" ] && [ "$(printf '%s\n%s\n' "$img" "$data" | sort -V | tail -1)" = "$data" ] && [ "$data" != "$img" ]; then
    readlink -f "$BB_APP_DIR/current"
  else
    echo "$BB_IMAGE_HOME"
  fi
}
have_bb() {
  if [ "$(bb_home)" = "$BB_IMAGE_HOME" ]; then bb_image_tag; else bb_data_tag; fi | sed 's/^v//'
}

# ---------------------------------------------------------------------------
# Latest versions
# ---------------------------------------------------------------------------
latest_npm()  { npm view "$1" version 2>/dev/null | tail -1; }
latest_pypi() { fetch "https://pypi.org/pypi/$1/json" | jq -r '.info.version // empty'; }
latest_gh_release() { fetch "https://api.github.com/repos/$1/releases/latest" | jq -r '.tag_name // empty' | sed 's/^v//'; }
# Node is pinned in the Dockerfile; compare within the pinned major (a major jump
# is a deliberate Dockerfile change), and mention a newer LTS major in the note.
NODE_INDEX=""
node_index() { [ -n "$NODE_INDEX" ] || NODE_INDEX=$(fetch https://nodejs.org/dist/index.json); printf '%s' "$NODE_INDEX"; }
latest_node() {
  node_index | jq -r --arg m "v$(have_node | cut -d. -f1)." '[.[] | select(.version | startswith($m))][0].version // empty' | sed 's/^v//'
}
node_note() {
  local lts
  lts=$(node_index | jq -r '[.[] | select(.lts != false)][0].version // empty' | sed 's/^v//')
  [ -n "$lts" ] && [ "${lts%%.*}" != "$(have_node | cut -d. -f1)" ] && echo "Node $lts LTS is out — a major upgrade, done in the Dockerfile"
}
# Docker publishes static builds as a plain directory index, with no API. Take the
# highest stable version listed for this architecture.
arch_docker() { case "$(uname -m)" in x86_64) echo x86_64 ;; aarch64) echo aarch64 ;; *) echo x86_64 ;; esac; }
latest_docker() {
  local arch
  arch=$(arch_docker)
  fetch "https://download.docker.com/linux/static/stable/${arch}/" \
    | grep -oE 'docker-[0-9]+\.[0-9]+\.[0-9]+\.tgz' \
    | sed -E 's/^docker-(.*)\.tgz$/\1/' | sort -V | tail -1
}

# ---------------------------------------------------------------------------
# Upgrades — runtime components only
# ---------------------------------------------------------------------------
step() { echo "[INFO] --- $* ---"; }
warn_fail() { echo "[WARN] $* failed — leaving the installed version in place"; }

# Static release binaries (gh, ha) are re-downloaded rather than package-managed.
# They land in /usr/local/bin, which is part of the image, so an add-on Update or
# Rebuild resets them to whatever the Dockerfile fetched. That is fine: the
# Dockerfile pulls `latest` for both, so a Rebuild is never a downgrade.
arch_gh()     { case "$(uname -m)" in x86_64) echo amd64 ;; aarch64) echo arm64 ;; *) echo amd64 ;; esac; }
arch_ha()     { case "$(uname -m)" in x86_64) echo amd64 ;; aarch64) echo aarch64 ;; *) echo amd64 ;; esac; }
CURL_RETRY=(--retry 5 --retry-all-errors --retry-delay 3 --connect-timeout 20)

update_gh() {
  local ver arch tmp
  ver=$(latest_gh_release cli/cli); arch=$(arch_gh)
  [ -n "$ver" ] || { warn_fail "gh version lookup"; return 1; }
  [ "$ver" = "$(have_gh)" ] && { echo "[INFO] gh already $ver"; return 0; }
  tmp=$(mktemp -d)
  if curl -fsSL "${CURL_RETRY[@]}" \
       "https://github.com/cli/cli/releases/download/v${ver}/gh_${ver}_linux_${arch}.tar.gz" -o "$tmp/gh.tgz" \
     && tar -xzf "$tmp/gh.tgz" -C "$tmp" \
     && install -m 0755 "$tmp"/gh_*/bin/gh /usr/local/bin/gh; then
    echo "[INFO] gh updated to $ver"
  else
    warn_fail "gh update"
  fi
  rm -rf "$tmp"
}

update_ha_cli() {
  local ver arch tmp
  ver=$(latest_gh_release home-assistant/cli); arch=$(arch_ha)
  [ -n "$ver" ] || { warn_fail "ha CLI version lookup"; return 1; }
  [ "$ver" = "$(have_ha)" ] && { echo "[INFO] ha CLI already $ver"; return 0; }
  tmp=$(mktemp -d)
  if curl -fsSL "${CURL_RETRY[@]}" \
       "https://github.com/home-assistant/cli/releases/download/${ver}/ha_${arch}" -o "$tmp/ha" \
     && install -m 0755 "$tmp/ha" /usr/local/bin/ha; then
    printf '%s\n' "$ver" > "$HA_VER_FILE"
    echo "[INFO] ha CLI updated to $ver"
  else
    warn_fail "ha CLI update"
  fi
  rm -rf "$tmp"
}

update_claude() {
  step "Claude Code (npm)"
  npm install -g @anthropic-ai/claude-code@latest 2>&1 || warn_fail "Claude Code update"
  hash -r 2>/dev/null || true
}

update_python() {
  step "Python helpers (hass-mcp, pymodbus, pyserial, websockets)"
  pip3 install --no-cache-dir --upgrade hass-mcp pymodbus pyserial websockets 2>&1 || warn_fail "pip upgrade"
}

update_memsearch() {
  if [ -x "$MS_VENV/bin/pip" ]; then
    step "MemSearch (venv)"
    # Errors are deliberately NOT silenced here. The add-on has already lost weeks
    # of memory once to a failure that was swallowed by >/dev/null (AppArmor
    # blocking the plugin's hook helpers), so anything that goes wrong with
    # MemSearch must be visible in the add-on log.
    "$MS_VENV/bin/pip" install --no-cache-dir --upgrade "memsearch[onnx]" 2>&1 || warn_fail "MemSearch upgrade"
    step "MemSearch Claude plugin"
    # `memsearch-plugins` is the marketplace; `memsearch` is the plugin inside it.
    # Passing the plugin name to `marketplace update` fails with
    # "Marketplace 'memsearch' not found".
    claude plugin marketplace update memsearch-plugins 2>&1 || warn_fail "MemSearch marketplace update"
    claude plugin install memsearch --scope user 2>&1 || true
  else
    echo '[INFO] MemSearch not installed (memsearch_enabled is off) — skipped'
  fi
}

update_playwright() {
  step "Playwright MCP servers (npm)"
  ( cd /opt/playwright-mcp && PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm install @playwright/mcp@latest 2>&1 ) || warn_fail "Playwright MCP upgrade"
  ( cd /opt/playwright-shot-mcp && PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1 npm update --omit=dev 2>&1 ) || warn_fail "playwright-shot MCP upgrade"
}

# The fork's newest release goes to /data/bb-app/<tag>; it becomes `current` only
# after its server binary runs, and bb is restarted last (run.sh's loop starts
# the newer of `current` and the image's /opt/bb).
update_bb() {
  step "bb (s1mptom/bb fork)"
  local release tag tgz dir prev
  release=$(fetch https://api.github.com/repos/s1mptom/bb/releases/latest) || { warn_fail "bb release lookup"; return 1; }
  tag=$(printf '%s' "$release" | jq -r '.tag_name // empty')
  tgz=$(printf '%s' "$release" | jq -r '[.assets[] | select(.name | endswith(".tgz"))][0].browser_download_url // empty')
  case "$tgz" in https://*) : ;; *) warn_fail "bb release asset lookup"; return 1 ;; esac
  if [ "$(have_bb)" = "${tag#v}" ]; then echo "[INFO] bb already ${tag#v}"; return 0; fi
  dir="$BB_APP_DIR/$tag"
  rm -rf "$dir" && mkdir -p "$dir" || { warn_fail "bb install dir"; return 1; }
  if ( cd "$dir" && npm init -y >/dev/null 2>&1 && npm install --no-fund --no-audit "$tgz" 2>&1 ) \
     && "$dir/node_modules/.bin/bb" --version >/dev/null 2>&1; then
    printf '%s\n' "$tag" > "$dir/release"
    # The running bb may still be the previous install: keep it until the next update.
    prev=$(readlink -f "$BB_APP_DIR/current" 2>/dev/null)
    ln -sfn "$dir" "$BB_APP_DIR/current"
    find "$BB_APP_DIR" -mindepth 1 -maxdepth 1 -type d ! -path "$dir" ! -path "${prev:-$dir}" -exec rm -rf {} + 2>/dev/null
    echo "[INFO] bb ${tag#v} installed — restarting bb"
    RESTART_BB=1
  else
    rm -rf "$dir"
    warn_fail "bb install"
    return 1
  fi
}

COMPONENTS=(claude python memsearch playwright gh ha bb)
update_one() {
  case "$1" in
    claude) update_claude ;; python) update_python ;; memsearch) update_memsearch ;;
    playwright) update_playwright ;;
    gh) step "GitHub CLI (gh)"; update_gh ;;
    ha) step "Home Assistant CLI (ha)"; update_ha_cli ;;
    bb) update_bb ;;
    *) echo "[WARN] unknown component '$1'"; return 2 ;;
  esac
}

do_update() {
  local target="${1:-all}" ids=() id
  if [ "$target" = all ]; then ids=("${COMPONENTS[@]}"); else ids=("$target"); fi
  mkdir -p "$UPDATES_DIR"
  for id in "${ids[@]}"; do
    update_one "$id" || continue
    [ "$id" = bb ] || grep -qx "$id" "$UPDATES_DIR/applied" 2>/dev/null || echo "$id" >> "$UPDATES_DIR/applied"
  done
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
case "$ACTION" in
  bb-home) bb_home; exit 0 ;;
  reapply)
    [ -s "$UPDATES_DIR/applied" ] || exit 0
    exec 9>"$UPDATES_DIR/lock"
    flock -n 9 || exit 0
    echo "[INFO] Re-applying component updates made before this start: $(tr '\n' ' ' < "$UPDATES_DIR/applied")"
    while read -r id; do update_one "$id"; done < "$UPDATES_DIR/applied"
    exit 0
    ;;
  update)
    mkdir -p "$UPDATES_DIR"
    exec 9>"$UPDATES_DIR/lock"
    flock -n 9 || { echo '[WARN] Another update is already running'; exit 3; }
    echo "[INFO] === Maintenance: updating ${2:-all} ==="
    RESTART_BB=0
    do_update "${2:-all}"
    echo '[INFO] === Update finished, re-checking versions ==='
    ;;
  check) [ "$JSON" = 1 ] || echo '[INFO] === Maintenance: component version check ===' ;;
  *) echo "usage: $0 check [--json] | update [all|claude|python|memsearch|playwright|gh|ha|bb] | reapply | bb-home" >&2; exit 2 ;;
esac

bb_note() {
  local upstream fork
  upstream=$(latest_npm bb-app); fork=$(latest_gh_release s1mptom/bb | sed 's/-ha\..*//')
  [ -n "$upstream" ] && [ -n "$fork" ] && [ "$upstream" != "$fork" ] \
    && [ "$(printf '%s\n%s\n' "$upstream" "$fork" | sort -V | tail -1)" = "$upstream" ] \
    && echo "upstream $upstream — fork build not ready"
}

[ "$JSON" = 1 ] || echo '[INFO] Runtime components (upgradable from this container):'
report claude     'Claude Code'        "$(have_claude)"     "$(latest_npm @anthropic-ai/claude-code)"
report bb         'bb (fork)'          "$(have_bb)"         "$(latest_gh_release s1mptom/bb)" runtime "$(bb_note)"
report memsearch  'MemSearch'          "$(have_memsearch)"  "$(latest_pypi memsearch)"
report python     'hass-mcp'           "$(have_hassmcp)"    "$(latest_pypi hass-mcp)"
report playwright 'Playwright MCP'     "$(have_pwmcp)"      "$(latest_npm @playwright/mcp)"
report gh         'GitHub CLI (gh)'    "$(have_gh)"         "$(latest_gh_release cli/cli)"
report ha         'Home Assistant CLI' "$(have_ha)"         "$(latest_gh_release home-assistant/cli)"

[ "$JSON" = 1 ] || echo '[INFO] Image components (only an add-on update can move these):'
report node       'Node.js'            "$(have_node)"       "$(latest_node)"        rebuild "$(node_note)"
report docker     'Docker CLI'         "$(have_docker)"     "$(latest_docker)"      rebuild

if [ "$JSON" = 1 ]; then
  printf '%s\n' "${JSON_ROWS[@]}" | jq -s '{checkedAt: (now | floor), components: .}'
  exit 0
fi

if [ "$OUTDATED" -gt 0 ]; then
  echo "[INFO] $OUTDATED runtime component(s) out of date — use the Updates page in bb, or run cc-update-all"
fi
if [ "$REBUILD_NEEDED" -gt 0 ]; then
  echo "[INFO] $REBUILD_NEEDED image component(s) out of date — they move with the next add-on version"
fi
if [ "$OUTDATED" -eq 0 ] && [ "$REBUILD_NEEDED" -eq 0 ]; then
  echo '[INFO] Everything is current'
fi
echo '[INFO] === Maintenance done ==='

if [ "${RESTART_BB:-0}" = 1 ] && [ -s "$BB_PID_FILE" ]; then
  # run.sh starts bb in its own process group: stop the server and daemon together.
  echo '[INFO] bb restarting on the new version'
  kill -TERM -- "-$(cat "$BB_PID_FILE")" 2>/dev/null
fi

# Updates page inside bb for the Claude Code add-on — design

## Why
In `ui_mode: bb` the add-on shows bb's own "Server 0.50.1 → 0.51.0 · npx bb-app@latest" notice, but nothing
in the UI can act on it: bb's in-app updater would install upstream `bb-app` from npm, which lacks the HA
ingress patches and breaks the panel. Updating other components goes through the `maintenance` option — a
one-shot "button" faked in the add-on options — which Pavel finds awkward. Goal: one place inside bb that
shows every component's version and updates them with one click, with no add-on repo bump.

## Goals
- A bb page "Updates" listing every component: installed → latest, and which ones need an add-on update.
- One button "Update all" (and per-component), progress visible, bb restarts itself at the end.
- bb (the fork) updates at runtime from the latest `s1mptom/bb` release and survives add-on restarts.
- The page says plainly when upstream bb is ahead of the fork (fork build missing or failed).

## Non-goals
- Patching bb's own update notice (rejected: covers only bb, one more patch to rebase on every release).
- HA update entities / a custom HA integration.
- Updating Node, Docker CLI, ttyd at runtime — they stay pinned to the image ("needs add-on update").
- Terminal mode UI. Terminal users keep `cc-check-updates` / `cc-update-all`.

## Approaches considered
1. **Plugin page in bb (chosen).** A bb plugin shipped in the add-on image drives `maintenance.sh`.
2. Fork patch of bb's update button — only bb, recurring rebase cost.
3. HA-native update entity — needs a custom integration; heavy for a button.

## Design
**Prerequisite: fork on 0.51.0.** Rebase `ha-dev` onto `desktop-v0.51.0` (conflicts: guard imports — done
locally; app base-path commit — 3 files around plugin frontend boot), rebuild patches, smoke, release
`v0.51.0-ha.1`. Make the daily build actually run (scheduled workflows are off in public forks: re-enable the
workflow, or trigger it from elsewhere) and publish the fork's build state so the page can show "fork behind".

**bb at runtime.** The image keeps its bb in `/opt/bb` as the fallback. An update installs the release `.tgz`
into `/data/bb-app/<version>` (persistent), checks it starts (`bb-app --version`), then points
`/data/bb-app/current` at it. `run.sh` starts `current` when present, else `/opt/bb`. AppArmor:
`/data/bb-app/** ixmr`. If the new bb exits within N seconds three times in a row, `run.sh` drops `current`
back to the previous version (or `/opt/bb`) and logs why.

**`maintenance.sh`.** Gains `check --json` (one object per component: name, installed, latest, kind =
`runtime|image`, error) and `update <component>|all`. bb becomes a `runtime` component (`update_bb`, above).
Latest-upstream bb version (npm `bb-app`) is reported next to the fork's so "fork behind" is visible.

**The plugin** (`claudecode/bb-plugin-updates/`, installed by `run.sh` with `bb plugin install <path> --yes`
on every start, idempotent):
- server: RPC `updates_check` (runs `maintenance.sh check --json`, cached ~10 min, "Check now" bypasses),
  `updates_run({component|all})` (spawns `maintenance.sh update …`, streams log lines over realtime);
  refuses with a clear message while bb threads are running, because the bb step restarts bb.
- app: a sidebar page "Updates" — the table, "Update all", per-row "Update", a log pane while running, and a
  "Reconnecting…" state while bb restarts.
- bb's own upstream notice stays as is (it is bb's; the page is the source of truth).

**Options.** `maintenance` option removed (schema + translations + run.sh). Changelog notes the replacement.

## Decisions after the builder check
- **Runtime updates survive restarts by re-applying.** Supervisor recreates the container from the image on
  every start, so npm/pip/`/usr/local/bin` updates revert. `maintenance.sh update` records the versions it
  installed in `/data/updates/applied.json`; `run.sh` re-applies them in the background at start (bb is the
  exception: it lives in `/data/bb-app` and needs no re-apply). Claude Code keeps its own boot auto-update.
- **"Fork behind" needs no new contract:** compare npm `bb-app` latest with the base version of the newest
  `s1mptom/bb` release tag (`vX.Y.Z-ha.N` → `X.Y.Z`); if upstream is newer, show "fork build for X not ready"
  with a link to the fork's Actions page. Failed vs. not-yet-run is not distinguished.
- **Order:** the 0.51.0 rebase comes first; the plugin is built against the 0.51 SDK.
- **Any update is refused while bb threads run** (Claude Code and MCP updates swap binaries under them too).
- **Newest wins:** `run.sh` starts whichever of `/data/bb-app/current` and the image's `/opt/bb` is newer.

## Left to the builder
- Exact JSON shape, table layout, cache TTL, crash-loop threshold.
- Whether progress streams via realtime or polling.

## Calls I made (Pavel to check)
- bb is updated in `/data`, image copy kept as fallback — never a broken panel after an update.
- The bb step waits for no running threads (refuses with a message) instead of interrupting them.
- Upstream bb's own notice is left alone.
- Add-on version for this: 1.8.0.

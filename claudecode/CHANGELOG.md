# Changelog

All notable changes to this project will be documented in this file.

## [1.8.3] - 2026-12-03

### Changed
- Node.js 24.23.0 → 26.14.0 (the current LTS line, "Lithium"). Node 26 binaries link `libatomic.so.1`, so `libatomic1` is installed; without it the build stops at `node --version`.

## [1.8.2] - 2026-12-03

### Changed
- Node.js 24.20.0 → 24.23.0 and Docker CLI 29.8.0 → 29.10.1 (both pinned in the image).

### Fixed
- The Updates page said image components "come with the next add-on version", but they are pinned and only move when a release bumps them; it now says "Pinned in the add-on image".
- Node.js was compared against the newest LTS of any major (26.x), so a pinned 24.x always looked outdated. It is now compared within its own major, and a newer LTS major shows as a note.

## [1.8.1] - 2026-12-03

### Fixed
- bb's PID file moves from `/run` (denied by AppArmor) to `/tmp`; without it a bb update from the Updates page installed the new version but could not restart bb onto it.

## [1.8.0] - 2026-12-03

### Added
- **Updates page in bb** (`ui_mode: bb`): a sidebar page lists every component — Claude Code, bb, MemSearch, hass-mcp, the Playwright MCP servers, `gh`, `ha`, plus Node.js and the Docker CLI from the image — with installed and latest versions, and updates one or all of them with a click while the log streams below. It ships as a bb plugin in the image (`/opt/bb-plugin-updates`), installed on first start. Updates are refused while bb threads run.
- **bb updates without an add-on release.** The page installs the newest s1mptom/bb release into `/data/bb-app` and restarts bb; the add-on starts whichever of that and the image's bb is newer. An updated bb that exits within a minute three times in a row is marked bad and the image's bb is used instead. When upstream bb is ahead of the fork, the bb row says the fork build is not ready yet.
- Component updates survive restarts: the Supervisor recreates the container from the image on every start, so updated components are re-applied in the background after the UI is up.

### Changed
- bb is now 0.51.0 (`v0.51.0-ha.1`). bb 0.51 forbids framing its app; the fork lets the same-origin HA panel frame it under ingress.
- `maintenance.sh` gains `check --json`, `update <component>`, `reapply` and `bb-home`.

### Removed
- **`maintenance` option** (the one-shot `check_updates` / `update_all` "button" on the configuration page) — replaced by the Updates page; in the terminal, `cc-check-updates` / `cc-update-all` still work.

## [1.7.0] - 2026-12-02

### Added
- **`ui_mode: bb`** — the [bb](https://github.com/get-bb/bb) agent IDE opens right in the add-on's sidebar panel, driving the same `claude` CLI (auth, MCP servers and MemSearch are shared with `terminal` mode). Upstream bb only works at the root of a domain, so the add-on installs a build of [s1mptom/bb](https://github.com/s1mptom/bb), a fork whose patches make bb honour the Supervisor's `X-Ingress-Path` (app served under `/api/hassio_ingress/<token>/`, every asset, API and WebSocket URL under that prefix) and speak HA's app-panel protocol: HA's address bar follows bb, a reload returns to the same thread, and copied thread links open inside HA. The fork's CI rebases the patches onto each new upstream stable release and publishes the packed `bb-app`. Access is gated by your HA login; the bb port is not published outside the hassio network. On first start a bb project **Home Assistant** is created on `/homeassistant`. Data lives in `/data/bb`.
- Verified on the HA box (amd64) before building: bb 0.50.1 installs with its prebuilt glibc native modules, the server and host daemon come up, and a Claude Code thread in `/homeassistant` answered with the add-on's own `claude`.

### Removed
- **`ui_mode: vscode`** (code-server + the Claude Code extension) and code-server itself, which was only used for this mode. `vscode` stays a valid value for this release so the add-on still starts with it; it falls back to `terminal` with a warning in the log. Pick `terminal` or `bb` on the configuration page.

### Notes
- Store description and the repository README now describe the bb mode instead of the removed VS Code mode.
- bb lives under `/opt/bb`, not `/usr/local`: AppArmor grants mmap only under `/opt`, and its `.node` modules fail with `failed to map segment from shared object` elsewhere. `SQLITE_TMPDIR=/tmp` is set because SQLite's default `/var/tmp` is denied by AppArmor, which made the first migration fail with `unable to open database file`. `/data/bb/**` gets exec/mmap for the CLI shim bb writes for agent threads.
- bb's in-app updater is off; bb comes with the image (the latest s1mptom/bb release at build time). `maintenance: check_updates` reports a newer release as an image component.

## [1.6.5] - 2026-09-04

### Fixed
- **Rebuild never rebuilt anything.** The Rebuild that ended the 1.6.4 restart loop took **14 seconds** — a fully layer-cached build. Every layer that resolves a moving target at build time (`npm install -g @anthropic-ai/claude-code`, `pip3 install hass-mcp …`, `npm install @playwright/mcp@latest`, and the two `releases/latest` lookups for gh and the HA CLI) had been cached since the 2026-08-25 build, so the "rebuilt" image still shipped Claude Code **2.1.245**. That is the whole reason the add-on logged `Claude Code updated: 2.1.245 -> 2.1.260` thirteen times in eleven minutes: a Supervisor restart does not restart the container, it *removes and recreates* it (`Stopping` → `Cleaning` → `Starting` in the Supervisor log), so `/usr/local/lib/node_modules` rolled back to the image on every start and `run.sh` reinstalled the newest release over it, once per start.

  The Supervisor already passes `--build-arg BUILD_VERSION=<config.yaml version>` on every build. Those five layers now reference it, so a version bump busts exactly them and the image ships current binaries again. Version-pinned layers (Node, code-server, Docker CLI) deliberately do not reference it — bumping their pin is what rebuilds those. `claude --version` was added to the install layer as a build-time sanity check, matching what the Node and code-server layers already do.

### Changed
- Image pins moved to current upstream: **Node 24.19.0 → 24.20.0**, **code-server 4.134.0 → 4.135.0**, **Docker CLI 29.7.2 → 29.8.0**. All six tarball URLs (amd64 + aarch64) were checked before pinning.

### Known
- **`maintenance: update_all` is mostly ephemeral, by construction.** Because a restart recreates the container, everything the maintenance run writes into image paths is gone at the next start: `gh` and `ha` in `/usr/local/bin`, the Python helpers in `dist-packages`, the Playwright MCP in `/opt`. Only what lives in a mapped volume survives — the VS Code extension (`/data/vscode`), the MemSearch venv and its index (`/homeassistant/.claudecode`) — plus Claude Code itself, which `run.sh` reinstalls on every start anyway. The durable route for the rest is a version bump: with the cache-bust above, that is now also the *effective* route.

## [1.6.4] - 2026-09-04

### Fixed
- **`maintenance: update_all` bricked the add-on until the Supervisor gave up.** The maintenance action ran on the startup path, ahead of `exec ttyd`, and `update_all` takes about seven minutes — the two Playwright MCP `npm install` runs alone took six. The image declares `HEALTHCHECK --interval=30s --timeout=10s --start-period=10s --retries=3` against the UI port, so ~70 s into the update Docker marked the container unhealthy and the Supervisor watchdog restarted the add-on. That killed the update mid-run, and because the option was only reset *after* the action, the next start read `update_all` again and began the same doomed run. Ten restarts in eleven minutes, ingress answering `Cannot connect to host 172.30.33.1:7681` the whole time. What ended it was not a fix but a limit: the Supervisor throttles watchdog restarts at 10 per 30 minutes, and once it stopped restarting the add-on, the next start finally had the seven minutes it needed. The Rebuild that looked like the cure was a coincidence of timing.

  Both halves are now closed. The option is reset **before** the action runs, so a one-shot option is consumed the moment it is read and can never queue itself again. And the action is **backgrounded**, gated on the UI answering on port 7681 first — the healthcheck is green before anything long starts, the terminal is usable while it runs, and the VS Code extension update no longer races code-server's own startup. `check_updates` moved too: its version lookups are best-effort with a 20 s timeout each, so on a bad network it could blow the same budget.

## [1.6.3] - 2026-08-25

### Fixed
- **The new MemSearch health line cried wolf.** It tested the index with `[ -f "$MS_HOME/milvus.db" ]`, but Milvus Lite creates a **directory** at that path, not a file — so a perfectly healthy 34 MB index with 1,525 indexed chunks was reported as `not created yet` on every start. Now tested with `[ -e ]`, sized with `du -sh`, and reported alongside the chunk count from `memsearch stats`, which is the only line that actually distinguishes "memory is recording" from "memory is merely installed".

## [1.6.2] - 2026-08-25

### Fixed
- **`claude plugin marketplace update memsearch` never worked** — it warned `Marketplace 'memsearch' not found` on every startup and on every `update_all`. The marketplace registered from `zilliztech/memsearch` is named **`memsearch-plugins`**; `memsearch` is the *plugin* inside it. Both call sites now pass the marketplace name, so a new MemSearch plugin release is actually picked up. Caught by 1.6.0's decision to stop redirecting these calls to `/dev/null` — under the old code this had been failing silently since the plugin was first wired up.

## [1.6.1] - 2026-08-25

### Fixed
Three things the 1.6.0 build turned up once it was running on real hardware.

- **The maintenance check reported the `ha` CLI as "not installed".** It looked for `ha --version`, which does not exist — the binary has no version flag at all, and `ha cli info` answers with the Supervisor *cli plugin* version (CalVer, `2026.06.0`), a different artefact from the `home-assistant/cli` repo's 5.x releases. The install now resolves the release tag explicitly and stamps it in `/usr/local/share/ha-cli.version`, which both the check and the updater read. The updater also downloads that exact tag instead of `/latest/download/`, so the stamp cannot drift from the binary.
- **MemSearch logged `[WARN] MemSearch plugin enable failed` on every restart.** `claude plugin enable` exits non-zero when the plugin is *already* enabled — the normal state on every boot after the first. 1.6.0 had just stopped silencing these calls, so a success started printing as a failure. Already-enabled is now recognised as success; genuine errors still surface.
- **`ps`, `pkill` and `top` were missing from the image.** The Debian base ships no `procps`, so ordinary process inspection failed in the add-on's own terminal — including the cleanup step in the OSC 52 probe recipe in the README. Added.

### Verified on hardware
The 1.6.0 measurements were reproduced on the live add-on (amd64, HAOS 18.1):
`fullscreen` reports alt-screen `?1049h`, mouse `?1000h`/`?1006h` and OSC 52 all **True**, while a control run with the `classic` config on a separate port reports alt-screen and OSC 52 **False** with mouse still True — matching the expected table exactly. ttyd confirms `custom index.html: /data/ttyd-index.html`, so the shim is being served.

## [1.6.0] - 2026-08-25

### Added
- **`terminal_renderer` — the alternate-screen hack is now a switch, not a decision baked into the image.** Since 1.2.68 the fork stripped the alternate screen (`smcup@:rmcup@`) and pinned Claude's TUI to `"tui": "default"` so the browser could select text natively. That bought mouse selection at the price of scrolling: a full-screen TUI drawn without an alternate screen sends every redraw into ttyd's scrollback, which is why scrolling "worked strangely". Three modes now:
  - `fullscreen` (**new default**) — Claude Code's own alternate-screen renderer. Proper virtualized scrollback (wheel, trackpad, PageUp/PageDown, `/scroll-speed`), no flicker, working mouse, and copy-on-select over OSC 52.
  - `classic` — the fork's previous behaviour, kept for old browsers and as a fallback if the OSC 52 route ever breaks.
  - `upstream` — what `robsonfelix/robsonfelix-hass-addons` ships: alternate screen stripped **and** `mouse on`, so the wheel drives tmux copy-mode history.

  `/root/.tmux.conf` moved from the Dockerfile into `run.sh`, since it now depends on the mode. Switching modes needs a restart, not a rebuild.

- **OSC 52 clipboard shim for ttyd, so copy-on-select actually copies.** Claude Code's fullscreen renderer copies the selection by emitting `ESC ] 52 ; c ; <base64>` — the only mechanism a TTY program has. ttyd 1.7.7 bundles xterm.js, which registers OSC handlers `0,1,2,4,8,10,11,12,104,110,111,112,1337` and silently drops 52; upgrading ttyd would not help, because 1.7.7 is the last release (2024-03-30) and xterm.js keeps OSC 52 in a separate addon rather than in core. `run.sh` now reads ttyd's embedded frontend out of a throwaway instance, injects a shim that catches the sequence on the WebSocket and calls `navigator.clipboard`, and serves the result with `--index` (cached in `/data`, keyed on the ttyd version plus the shim hash). The hook is on the WebSocket rather than on xterm.js internals because ttyd's frontend is a minified bundle with no exported terminal handle, while its wire protocol is stable — the patch does not depend on the bundle hash. This is done at runtime, not during the build, because the add-on is cross-built and ttyd cannot be executed on the build host.

  Two consequences worth knowing: over plain http `navigator.clipboard` does not exist (an insecure context), so there the route is Shift+drag — which bypasses the application's mouse capture entirely and yields a native xterm.js selection — followed by `Ctrl+C`. And `set-clipboard` is now `on` in every mode: under tmux's default `external` the sequence is dropped before it ever reaches the client.

  The shim also fixes `upstream`'s historical copy/paste caveat. With `mouse on` tmux owns the selection, and on button release it emits its **own** OSC 52 — note `ESC ] 52 ; ; <base64>`, with an *empty* `Pc` parameter, not `52;c;` like Claude Code. The shim keys off `ESC ] 52 ;` for exactly that reason; simplifying it to a literal `52;c;` search would silently break tmux copying.

- **`maintenance` — a maintenance button for the config page.** The add-on options schema only knows bool/list/str/int, so this is a one-shot option instead: pick `check_updates` or `update_all`, save, let Home Assistant restart the add-on, and it runs at startup, reports to the add-on log, and resets itself to `none` through the Supervisor API. `update_all` upgrades everything upgradable from the running container — Claude Code, MemSearch and its Claude Code plugin, hass-mcp and the Python helpers, both Playwright MCP servers, the `gh` and `ha` CLIs, and the Claude Code VS Code extension. Node, code-server and the Docker CLI are deliberately only *reported* (tagged `needs add-on Rebuild`): they are pinned tarballs and static binaries from the Dockerfile, so upgrading them in place would be silently reverted by the next Update or Rebuild. The same script is on `PATH` as `cc-check-updates` / `cc-update-all`.

- **`verify-osc52.py` shipped in the image** at `/usr/local/share/verify-osc52.py`. It speaks ttyd's websocket protocol directly and reports whether alt-screen, mouse tracking and OSC 52 really reach a client, so the renderer can be diagnosed without a browser. `websockets` added to the image's Python for it.

### Fixed
- **`gh` and `git` logins no longer disappear on every add-on update.** `gh auth login` writes its token to `/root/.config/gh/hosts.yml` and `gh auth setup-git` writes a credential helper into `/root/.gitconfig` — both live in the image, which is rebuilt from scratch on update or rebuild, so GitHub access silently reverted to logged-out. Both are now symlinked into `/homeassistant/.claudecode`, and `gh auth setup-git` is re-run on each start when a login is present.
- **The `source-file -q /homeassistant/.claudecode/tmux.conf` hook is back.** Upstream has it; the fork dropped it when it rewrote the tmux config. It is sourced last in every renderer mode, so anything you put there overrides the preset and survives restarts, updates and rebuilds — no image rebuild needed to change a tmux setting.
- **MemSearch failures are visible again.** Every `memsearch config set` and every `claude plugin marketplace/install/enable` call was redirected to `/dev/null`, so a broken MemSearch looked exactly like a working one from the log. That is the same class of blindness that let 1.5.2's AppArmor denial go unnoticed for weeks. Errors are now logged, and startup prints a health line: MemSearch version, whether the Milvus DB and the ONNX model cache exist and how large they are, and whether Claude Code actually sees the plugin. `marketplace update` is also attempted, so a new plugin release is picked up without touching the add-on.
- **`/opt/**` had no write permission in the AppArmor profile**, which would have made the maintenance action's `@playwright/mcp` reinstall fail (the MCP servers live under `/opt`). Granted `wkl` on top of `ixmr` — `l` because npm hardlinks out of its cache, the same trap as 1.4.4. `/usr/local/**` gained `k` for pip's lock files.
- **`settings.json` is seeded on first boot.** The MCP allow-list merge reads it with `jq <file>`, which fails outright when the file does not exist — so on a brand-new install, before Claude Code had ever been run once, the pre-authorised read-only tool list silently did not apply.
- **The README's copy/paste instructions were wrong and are corrected.** They claimed selection "goes to the system clipboard automatically" in the pre-1.6.0 setup; ttyd's frontend has no `copyOnSelect` option, so `Ctrl+C` was always required there. Automatic copy-on-select exists only in `fullscreen`, and only where the browser grants clipboard access.

### Changed
- Pinned components bumped: Node 24.18.0 → **24.19.0**, code-server 4.130.0 → **4.134.0**, Docker CLI 29.6.2 → **29.7.2**. `gh`, `ttyd`, `@playwright/mcp` and Claude Code continue to resolve to latest at build/run time.
- **Upgrading is a behaviour change.** Existing installs move from the old fixed behaviour to `fullscreen`. Set `terminal_renderer: classic` to keep exactly what 1.5.4 did.

## [1.5.4] - 2026-07-28

### Changed
- **Docker CLI 27.3.1 → 29.6.2.** It was the only pinned component that had fallen behind — two major versions. Checked at the same time and already current: ttyd 1.7.7, Node 24.18.0 (LTS Krypton), code-server 4.130.0. `gh`, `@playwright/mcp` and Claude Code itself resolve to latest at build time.
- Documented that MemSearch (and anything else installed by hand in the add-on) must be upgraded with the **venv's** pip, `/homeassistant/.claudecode/memsearch-venv/bin/pip`. A plain `pip install --upgrade 'memsearch[onnx]'` — exactly what MemSearch prints when an update is available — installs into the container's system Python and overwrites `/usr/local/bin/memsearch`, which is a symlink into the venv. It looks like it worked, `memsearch --version` even reports the new version, but the container filesystem is rebuilt from the image on restart, so the upgrade silently disappears and the symlink is re-pointed at the older copy. Only `/homeassistant/.claudecode` persists.

### Fixed
- **Two warnings on every single startup, from rules that never did anything.** The pre-authorised tool list included `Glob(/homeassistant/**)`, `Glob(/config/**)`, `Grep(/homeassistant/**)` and `Grep(/config/**)`, and Claude Code answered each start with *"Glob(/config/**) is not matched by file permission checks — only Read(path) rules are"*. File permission checks only honour `Read(path)` rules, and those already cover every file-reading tool including Glob and Grep, so the four entries were pure noise. Removed.
- **Stale entries are now pruned, not just stopped.** The settings merge is a union (`$tools + existing | unique`) and never removed anything, so `Glob(...)`/`Grep(...)` written by earlier versions would have stayed in `/root/.claude/settings.json` — and kept warning — even after they were dropped from the list. Startup now filters them out of `permissions.allow`. Rules you added yourself are untouched.

## [1.5.3] - 2026-07-27

### Fixed
- **The 1.5.2 fix targeted the wrong path.** Granting exec on `/root/**` changed nothing, because `/root/.claude` is a **symlink to `/homeassistant/.claudecode`** and AppArmor resolves symlinks before checking permissions. The rule that actually governs the plugin hooks is `/homeassistant/** rwkl`, which has no exec, so `parse-transcript.sh` was still denied after the update. Added `/homeassistant/.claudecode/** ixrwkl` — the real path of Claude's home, covering plugins, skills and their helper scripts. Verified that `/homeassistant` is mounted plain `rw,relatime` with no `noexec`, so the profile was the only thing in the way. The `/root/** ixrwkl` rule from 1.5.2 is kept: `/root/.local/bin` is on `PATH` and is not a symlink.

## [1.5.2] - 2026-07-27

### Fixed
- **MemSearch had been recording nothing since 2026-07-06 — AppArmor again, third variant.** The journals contained only bare `## Session HH:MM` headers with no turn summaries under them, while 82 MB of real transcripts piled up in `/root/.claude/projects` (a single 29 MB session on Jul 26). Indexing itself reported `status: ok` — it was faithfully indexing empty files.

  Cause: `/root/**` was granted `rwkl` but **not `ix`**. Plugin hooks registered in `hooks.json` are invoked as `bash <script>`, which only needs read, so `session-start.sh` ran and wrote the headers. But `stop.sh` executes its helper **directly** — `"$SCRIPT_DIR/parse-transcript.sh"` — and that `execve` was denied despite the file having its exec bit. The hook wraps the call in `2>/dev/null || true`, so the empty result looked like an empty transcript and it exited with `{}` every single time. Broken from the moment the plugin was installed during the 1.3.0 Debian rebase.

  `/root/**` is now `ixrwkl`. This also unblocks anything else executed from under `/root` — plugin and skill helper scripts, and binaries in `/root/.local/bin` (which is on `PATH`).

  Same class as 1.4.3 (npm blocked because `/usr/share/nodejs` had no exec) and 1.4.4 (npm's cache blocked because hardlinks need `l`). The lesson: broad `r`/`rw` rules plus narrow `ix` rules leave holes wherever something executes a file, and callers that silence stderr turn those holes into silent no-ops.

## [1.5.1] - 2026-07-27

### Fixed
- **Builds now retry transient download failures.** A 1.5.0 build died on `curl: (35) TLS connect error ... unexpected eof while reading` while fetching the `ttyd` binary from GitHub — a network blip, not a defect, but it aborted the whole image build. It only surfaced once the local Docker build cache had been cleared, since every external download then runs fresh instead of being reused from a cached layer. All downloads (ttyd, gh, Docker CLI, Node, code-server, HA CLI, and the GitHub API version lookup) now use `--retry 5 --retry-all-errors --retry-delay 3 --connect-timeout 20`, so a single failed connection no longer costs a full rebuild.

## [1.5.0] - 2026-07-27

### Added
- **`remote_control` — an always-on [Remote Control](https://code.claude.com/docs/en/remote-control) session you can drive from the Claude mobile app.** Set it to `interactive` for one persistent session that is always ready to talk to (`claude --remote-control`), or `server` to wait for connections and create sessions on demand up to `--capacity` (default 32), so new sessions can be started from the phone. `disabled` by default.

  The reason this belongs in the add-on rather than being typed by hand is the failure mode: Claude Code drops Remote Control after roughly ten minutes without network, and because the process registers itself **outbound**, there is nothing to reconnect to once it exits — it cannot be restarted remotely. Away from home, a single network blip ended Remote Control until you were physically back at the machine. The add-on runs it in a **restart loop inside a dedicated tmux session (`rc`)**, separate from the UI session, so it heals itself and also returns after an add-on or host reboot.

  Being outbound-only is also why this works where `ui_mode: vscode` does not: no inbound port, no port forwarding, no VPN and no HTTPS reverse proxy, so it is unaffected by CGNAT or a dynamic IP. Requires a claude.ai login (API keys, Bedrock and a custom `ANTHROPIC_BASE_URL` are not supported). Attach with `tmux attach -t rc` for the session URL / QR code; the session shows up in the app's **Code** tab as *Home Assistant*.

## [1.4.6] - 2026-07-27

### Fixed
- **Claude Code was running on an unsupported Node.** With auto-update finally working, the logs showed `npm WARN EBADENGINE: package @anthropic-ai/claude-code@2.1.220 required { node: '>=22.0.0' }, current { node: 'v20.19.2' }`. Debian trixie ships Node 20, so npm installed Claude Code anyway (EBADENGINE is only a warning) and it ran on a runtime its own manifest rejects. Node now comes from the **official tarball pinned to 24.18.0 (LTS "Krypton")**, installed into `/usr/local`, and Debian's `nodejs`/`npm` packages were dropped. The build verifies `node --version && npm --version`.
- As a side effect this also removes the original `/usr/share/nodejs` exec problem at the source: npm now lives under `/usr/local`, which already has `ix`/link permissions. The AppArmor rule from 1.4.3 is kept as a safety net in case Debian's nodejs is ever pulled in as a dependency.

## [1.4.5] - 2026-07-27

### Changed
- Documented the insecure-context limitation properly, with the client-side workarounds that do **not** need any certificate (browser origin allowlist, or reaching HA over `localhost` via an SSH tunnel) alongside the real-certificate options. Spelled out that an origin is scheme + host + port, so the allowlist entry must match how you actually browse — and that a `.local` mDNS name (the HA default, `homeassistant.local:8123`) is **not** a secure context on its own: the [W3C list](https://www.w3.org/TR/secure-contexts/) covers HTTPS/WSS, `file:`, loopback and `localhost`/`*.localhost` only. Also recorded that this is upstream VS Code behaviour, not a fork defect: webviews need `crypto.subtle` and Service Workers, both secure-context-gated, and [microsoft/vscode#311660](https://github.com/microsoft/vscode/issues/311660) was closed as out of scope. The official HA Studio Code Server add-on hits the same warning over HTTP.

## [1.4.4] - 2026-07-27

### Fixed
- **Auto-update, second AppArmor layer: `EACCES / syscall link`.** With 1.4.3 npm finally executes, but it then failed installing anything: `npm ERR! code EACCES / syscall link / path /root/.npm/_cacache/tmp/...`. npm blames a root-owned cache and suggests `chown` — misleading, since the add-on already runs as root. The real cause is that **AppArmor treats hardlink creation as its own `l` permission, separate from write**, and every writable path in the profile was `rwk`. npm's cacache hardlinks downloads from `_cacache/tmp` into `_cacache/content-v2`, so the link was denied. Added `l` to `/root/**`, `/tmp/**`, `/data/**`, `/homeassistant/**` and `/usr/local/**`.

## [1.4.3] - 2026-07-27

### Fixed
- **Auto-update was blocked by AppArmor — the real root cause.** 1.3.1 blamed `npm update -g` being a no-op and switched to `install @latest`; that change was right to make but was not why updates never landed. Un-swallowing the errors revealed the actual failure: `/usr/local/bin/run.sh: /usr/bin/npm: /usr/bin/env: bad interpreter: Permission denied`. Debian ships `/usr/bin/npm` as a symlink to `/usr/share/nodejs/npm/bin/npm-cli.js`, and AppArmor resolves symlinks before checking permissions — `/usr/share/**` only had `r` from the broad `/usr/** r` rule, so `execve()` on npm returned `EACCES` on **every** boot and the add-on could never update Claude Code. Added `/usr/share/nodejs/** ixmr`.

### Known issues
- **VS Code mode over plain HTTP: the Claude Code panel renders blank.** code-server logs `being accessed in an insecure context` and VS Code webviews (which the extension's UI is built on) are disabled by the browser outside a [secure context](https://developer.mozilla.org/en-US/docs/Web/Security/Secure_Contexts). This is browser policy based on the page origin and cannot be fixed from the add-on: reach Home Assistant over **HTTPS** (a TLS reverse proxy, Nabu Casa, or a tunnel) rather than `http://<lan-ip>:8123`, and the panel works. Documented in the README.

## [1.4.2] - 2026-07-27

### Added
- **Missing option labels in the Home Assistant UI.** `memsearch_enabled` and `memsearch_model` (added back in 1.3.0) and the new `ui_mode` had no `translations/` entries, so they showed up as bare keys in the add-on's Configuration tab. All three are now documented in `en`, `es` and `pt-BR`.

### Changed
- **README brought up to date.** It still advertised `armv7`/`armhf`/`i386` (dropped in 1.3.0), described the pre-1.2.68 copy/paste workaround (`Ctrl+Shift` to select, `Shift+Insert` to paste) that no longer applies now that tmux does not grab the mouse, and listed only 6 of the 11 configuration options. Added a "User Interface Modes" section covering `ui_mode`, documented MemSearch and Playwright, and added troubleshooting for the VS Code mode.
- Repo README now lists this fork's Claude Code changes, not just the Playwright Browser build fix.
- `CLAUDE.md` referenced a `DOCS.md` that does not exist; it now points at `README.md` and reminds that every new option needs a `translations/` entry.

## [1.4.1] - 2026-07-27

### Fixed
- **`ui_mode: vscode` would have shown no Claude Code panel at all.** The extension declares `capabilities.untrustedWorkspaces.supported = false`, so VS Code silently disables it until the workspace is trusted — and the trust prompt is easy to miss behind ingress. code-server is now launched with `--disable-workspace-trust`, so the extension activates on first open.
- **Workspace performance.** The workspace is the HA config dir, which holds a multi-GB `home-assistant_v2.db`, `.storage`, logs and our own `.claudecode` (MemSearch venv + ~558 MB model cache). code-server now seeds a default `settings.json` (first run only, user edits preserved) with `files.watcherExclude`/`search.exclude` for those paths, instead of letting the file watcher and search index all of it on every start.
- **Extension state moved out of the workspace.** code-server's user-data and extensions now live in `/data/vscode` (the add-on's private persistent volume, as in the official Studio Code Server add-on) instead of `/homeassistant/.claudecode/code-server` — an extensions dir inside the open folder was itself getting indexed and watched. Claude's own state (auth, sessions, MCP) is unchanged in `/homeassistant/.claudecode`, so conversation history is still shared with terminal mode.
- **Extension presence check** now uses `code-server --list-extensions` instead of a lowercase directory glob; the published id is `Anthropic.claude-code` and the on-disk folder casing is not guaranteed, so the glob could have missed it and re-run the install every boot.

### Changed
- code-server is installed from a **pinned release tarball** (v4.130.0, current stable — the extension needs VS Code ≥ 1.94) instead of `curl code-server.dev/install.sh | sh` — reproducible builds, no dpkg/distro detection, and the build now fails loudly (`code-server --version`) rather than at runtime.

### AppArmor
- Replaced the `/homeassistant/.claudecode/code-server/**` rules with `/data/vscode/** ixmr` (exec/mmap for extension native addons; `/data/** rwk` already covered read/write).

## [1.4.0] - 2026-07-27

### Added
- **VS Code in the browser (`ui_mode: vscode`).** New option to switch the add-on UI between the classic web terminal (`terminal`, default) and full **code-server** (`vscode`), both served on the same ingress port 7681 — so switching modes needs only a restart, no rebuild. In `vscode` mode the add-on installs the **native Claude Code VS Code extension from Open VSX** (`anthropic.claude-code`) on first run into a persistent extensions dir (`/homeassistant/.claudecode/code-server/`), giving the extension's native UI (chat panel, inline diffs, plan mode) in the browser instead of only the CLI. The extension drives the same `claude` CLI already on PATH, so **auth, MCP servers, MemSearch and — importantly — all existing conversation history are shared with terminal mode** (history lives in the persistent `/homeassistant/.claudecode` and is keyed by the `/homeassistant` workspace, which code-server opens by default). code-server runs with `--auth none` (HA ingress already gates access) and telemetry/update-check disabled.

### AppArmor
- Allow code-server's persistent user-data/extensions under `/homeassistant/.claudecode/code-server/**` (rwk) and exec/mmap of extension native addons (`.../extensions/** ixmr`).

## [1.3.1] - 2026-07-27

### Fixed
- **Auto-update actually updates now.** The startup "keep Claude Code up to date" step used `npm update -g @anthropic-ai/claude-code`, which for a globally installed package frequently no-ops (npm won't cross the recorded semver range / dist-tag). As a result the add-on stayed pinned on an old build (e.g. 2.1.201) even across restarts. Switched to `npm install -g @anthropic-ai/claude-code@latest`, which always jumps to the newest published version. Errors are now logged instead of being swallowed by `2>/dev/null`, and the log prints the before→after version so a successful/failed update is visible.

### Added
- **Background updater.** When `auto_update_claude` is on, in addition to the update at boot the add-on now re-checks every 12h in the background, so a long-running add-on picks up new Claude Code releases without needing a restart.

## [1.3.0] - 2026-07-06

### Added
- **MemSearch (persistent semantic memory)** — new `memsearch_enabled` toggle. When on, the add-on installs [MemSearch](https://github.com/zilliztech/memsearch) on first enable into a persistent venv (`/homeassistant/.claudecode/memsearch-venv`), configures a **local ONNX embedder** (`bge-m3` by default, override via `memsearch_model`) and **Milvus Lite** on persistent storage, and registers + enables it as a Claude Code plugin (`claude plugin marketplace add zilliztech/memsearch` + `install` + `enable`). The ~558 MB embedding model downloads lazily on first memory operation into a persistent HF cache (`HF_HOME=/homeassistant/.claudecode/hf-cache`), so it survives add-on updates. Turning the toggle off disables the plugin. Requires a 64-bit arch (onnxruntime ships no 32-bit wheels); on other arches the toggle warns and no-ops.

### Changed
- **Base image switched from Alpine to Debian (trixie / glibc).** MemSearch's native dependencies (`onnxruntime`, `milvus-lite`) publish glibc-only wheels and do not run on musl, so the whole add-on is now built on `ghcr.io/home-assistant/{arch}-base-debian:trixie`. All package installs moved from `apk` to `apt`; `mbpoll` is now a Debian package (no source build); `gh` and the Docker CLI are installed as static binaries (not in Debian main). Python is now 3.13 and Node.js 20 from Debian.
- **Dropped 32-bit architectures** (`armv7`, `armhf`, `i386`). The add-on now targets `amd64` + `aarch64` only — the arches where the local embedder can run and where HA is heading. 32-bit HA installs can no longer install this add-on.
- The startup logic was extracted from the inline Dockerfile `CMD` into a readable `run.sh` (behaviour unchanged apart from the MemSearch block).

### AppArmor
- Allow exec/mmap under the persistent MemSearch venv (`/homeassistant/.claudecode/memsearch-venv/** ixmr`) and mmap of the ONNX model cache (`/homeassistant/.claudecode/hf-cache/** rm`).

## [1.2.69] - 2026-07-01

### Added
- `playwright-shot` MCP server — a second, lightweight MCP that runs **alongside** the official `@playwright/mcp` (which is left untouched, so it keeps updating from npm) and attaches to the same Playwright Browser add-on over CDP. It adds one tool, `take_screenshot_scaled`, that captures the page at its **real wide layout** and downscales only the resulting PNG via Chrome's native CDP `Page.captureScreenshot({clip:{scale}})`. This lets Claude see a wide UI the way the user does (no viewport reflow / breakpoint changes) while keeping the image under its size limit. Params: `scale` (0.1–1) or `maxWidth` (auto), `fullPage`, `selector`, `url`/`urlFilter` (navigate or shoot the current page), `width`/`height` (set viewport to the user's resolution), `filename`. Source under `claudecode/playwright-shot-mcp/`; installed to `/opt/playwright-shot-mcp` and auto-registered when `enable_playwright_mcp` is on. Covered by the existing `/opt/** ixmr,` AppArmor rule.

## [1.2.68] - 2026-06-27

### Fixed
- Terminal copy/paste: text selection now copies to the system clipboard. tmux was capturing the mouse (`set -g mouse on`), so drag-selections went into tmux's internal buffer instead of the browser/OS clipboard. Set `set -g mouse off` in `.tmux.conf` and ensure Claude's `"tui": "default"` (so the TUI doesn't grab the mouse either) — selection is now handled natively by the ttyd web terminal and auto-copies. Scroll still works via the browser (alternate screen stays disabled).

## [1.2.67] - 2026-06-24

### Fixed
- Claude self-update failing with "Auto-update failed: no write permission to npm prefix". The npm global prefix is `/usr/local`, but the AppArmor profile only granted `/usr/local/** ixr` (no write), so even root couldn't update Claude in place. Changed to `/usr/local/** ixrw` so `npm update -g` and Claude's built-in updater can write.

## [1.2.66] - 2026-06-24

### Fixed
- Playwright MCP `EACCES: permission denied` on `/opt/playwright-mcp/.../cli.js`. The add-on's AppArmor profile didn't allow `/opt`, so the kernel blocked reading the MCP files even as root (this was also the real cause of the earlier `npx … Permission denied`). Added `/opt/ r,` and `/opt/** ixmr,` to `apparmor.txt`.

## [1.2.65] - 2026-06-24

### Fixed
- Playwright Browser hostname auto-detection now works (no need to fill in "Playwright CDP Host" manually). The old code read `.hostname` from the Supervisor `/addons` list, but that field only exists on `/addons/<slug>/info`, so it always fell back to the bogus `playwright-browser` default. Now it resolves the add-on `.slug`, queries its `/info` for the real `hostname`, and as a last resort derives the hostname from the slug (`_` → `-`).

## [1.2.64] - 2026-06-24

### Fixed
- Playwright MCP failing to start with `sh: playwright-mcp: Permission denied`. The `npx --no-install` pre-cache shipped a non-executable binary (and the npx cache dir can be `noexec`). Now Playwright MCP is installed into a dedicated prefix (`/opt/playwright-mcp`) and launched via `node .../cli.js`, which avoids the exec bit entirely **and** the `/usr/local/bin/mcp` clash with hass-mcp (no global bin). Browsers are skipped (`PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1`) since the MCP attaches to the Playwright Browser add-on over CDP.

## [1.2.63] - 2026-02-23

### Fixed
- Build failure due to `/usr/local/bin/mcp` conflict between hass-mcp (pip) and @playwright/mcp (npm)
- Switched from `npm install -g @playwright/mcp` to npx cache approach (pre-cache during build, `npx --no-install` at runtime)

### Changed
- Playwright Browser add-on: added aarch64 (ARM64) architecture support

## [1.2.62] - 2026-01-26

### Fixed
- MCP token now auto-updates when starting Claude via `c` or `cc` aliases
- Fixes "HTTP error: 500" when SUPERVISOR_TOKEN changes after addon restart

## [1.2.61] - 2026-01-16

### Added
- Full hardware access (`full_access: true`) for Docker socket mounting

## [1.2.60] - 2026-01-16

### Added
- Docker CLI (`docker` command) to use the Docker API

## [1.2.59] - 2026-01-16

### Added
- Docker API access (`docker_api: true`)

## [1.2.58] - 2026-01-16

### Added
- UART/serial port access (`uart: true`)

## [1.2.57] - 2026-01-16

### Added
- `socat` for bidirectional data transfer between channels

## [1.2.56] - 2026-01-16

### Added
- `pyserial` Python library for serial port communication

## [1.2.55] - 2026-01-16

### Fixed
- Removed `unrar` package (not available in Alpine 3.21)
- Use `7z x file.rar` instead for RAR extraction

## [1.2.54] - 2026-01-16

### Added
- Archive tools: `p7zip` for 7-Zip and RAR archives (use `7z` command)
- Modbus tools: `mbpoll` command line Modbus master, `pymodbus` Python library
- Useful for industrial automation and device communication tasks

## [1.2.53] - 2026-01-15

### Added
- Auto-detect Playwright Browser hostname using Supervisor API
- No need to manually configure `playwright_cdp_host` anymore
- Finds any add-on with slug ending in `playwright-browser`

## [1.2.52] - 2026-01-15

### Fixed
- Changed Playwright CDP endpoint from `ws://` to `http://` protocol
- Playwright auto-discovers the WebSocket path via `/json/version`
- Fixes 404 Not Found error when connecting to Chrome CDP

## [1.2.51] - 2026-01-15

### Added
- Configurable `playwright_cdp_host` option for custom Playwright Browser hostname
- Useful when default hostname doesn't resolve (e.g., use `1016f397-playwright-browser`)

## [1.2.50] - 2026-01-15

### Fixed
- Playwright MCP CDP endpoint hostname corrected to `playwright-browser` (was `local-playwright-browser`)
- Fixes "ENOTFOUND local-playwright-browser" connection error

## [1.2.49] - 2026-01-15

### Added
- GitHub CLI (`gh`) for GitHub operations (PRs, issues, repos, etc.)

## [1.2.48] - 2026-01-15

### Changed
- Playwright MCP now connects to external "Playwright Browser" add-on via CDP
- Removed Chromium from this add-on (keeps image small ~100MB vs ~2GB)
- Alpine + Chromium sandbox issues resolved by using separate Ubuntu-based add-on

### Note
- Requires "Playwright Browser" add-on to be installed and running for browser automation

## [1.2.47] - 2026-01-15

### Fixed
- Created `/usr/local/bin/chromium-wrapper` script that always passes `--no-sandbox`
- Playwright MCP config now points to wrapper script
- Should resolve EACCES and sandbox errors when running as root

## [1.2.46] - 2026-01-15

### Fixed
- Playwright MCP now uses config file with system Chromium
- Added `--no-sandbox` and `--disable-dev-shm-usage` flags for container compatibility
- Uses `/usr/bin/chromium-browser` instead of downloaded Chromium

## [1.2.45] - 2026-01-15

### Fixed
- MCP servers now configured at user scope (`-s user`) instead of project scope
- MCPs are now globally available regardless of working directory

## [1.2.44] - 2026-01-14

### Added
- Playwright MCP server for browser automation (opt-in via `enable_playwright_mcp`)
- Headless Chromium browser pre-installed
- Allows Claude to navigate web pages, fill forms, click elements, and take screenshots

## [1.2.43] - 2026-01-14

### Changed
- Upgraded `hassio_role` from `homeassistant` to `manager`
- Enables access to other add-ons' logs via `ha addons logs <slug>`

## [1.2.42] - 2026-01-14

### Added
- `hassio_role: homeassistant` permission for reading core logs
- Fixes 403 error when using `ha core logs`

## [1.2.41] - 2026-01-14

### Added
- Installed Home Assistant CLI (`ha` command) in the container
- `ha core logs`, `ha core restart`, etc. now available

## [1.2.40] - 2026-01-14

### Fixed
- Updated log commands in CLAUDE.md (`ha` CLI not available in add-on containers)
- Now uses `/homeassistant/home-assistant.log` and Supervisor API

## [1.2.39] - 2026-01-14

### Added
- CLAUDE.md now includes Home Assistant logging instructions
  - Log levels explanation (debug, info, warning, error)
  - Commands to read and filter logs
  - How to enable debug logging for integrations

## [1.2.38] - 2026-01-14

### Added
- Pre-authorized read-only hass-mcp tools (no confirmation needed):
  - `get_version`, `get_entity`, `list_entities`, `search_entities_tool`
  - `domain_summary_tool`, `list_automations`, `get_history`, `get_error_log`
- Pre-authorized file read operations:
  - `Read`, `Glob`, `Grep` for `/homeassistant/**`, `/config/**`, `/share/**`, `/media/**`
- Write operations still require confirmation: `entity_action`, `call_service_tool`, `restart_ha`

## [1.2.37] - 2026-01-14

### Added
- Auto-generated `~/.claude/CLAUDE.md` with path mapping instructions
- Claude Code now knows `/config` → `/homeassistant` translation

## [1.2.36] - 2026-01-14

### Fixed
- Reverted `/config` symlink that caused 502 startup errors

## [1.2.35] - 2026-01-14

### Added
- Symlink `/config` → `/homeassistant` for HA path compatibility (reverted in 1.2.36)

## [1.2.34] - 2026-01-14

### Added
- Auto-update Claude Code option (`auto_update_claude`) - checks for updates on startup
- Keeps Claude Code current without requiring add-on version bumps

## [1.2.33] - 2026-01-14

### Added
- Brazilian Portuguese translation (pt-BR)
- Spanish translation (es)

## [1.2.32] - 2026-01-14

### Fixed
- Added .profile to source .bashrc (tmux login shells need this for aliases)

## [1.2.31] - 2026-01-14

### Fixed
- Version bump to force rebuild (1.2.30 may have been cached before alias fix)

## [1.2.30] - 2026-01-14

### Changed
- Reorganized documentation: DOCS.md renamed to README.md
- Simplified root README.md
- Added Quick Start and Requirements sections

### Fixed
- Added .bashrc with aliases (`c`, `cc`, `ha-config`, `ha-logs`) - they were documented but not working

### Removed
- Deleted unused run.sh (Dockerfile CMD has everything inline)

## [1.2.29] - 2026-01-14

### Fixed
- hass-mcp expects `HA_URL` not `HA_HOST`

## [1.2.28] - 2026-01-14

### Changed
- Export HA_TOKEN/HA_HOST as environment variables instead of baking into MCP config
- hass-mcp now reads token from inherited environment (cleaner approach)

## [1.2.27] - 2026-01-14

### Fixed
- hass-mcp expects `HA_TOKEN` and `HA_HOST` (not `HASS_TOKEN`/`HASS_HOST`)

## [1.2.26] - 2026-01-14

### Fixed
- MCP now configured using `claude mcp add-json` command (proper Claude Code API)
- Previous settings.json approach was not recognized by Claude Code

### Documentation
- Added detailed copy/paste instructions for tmux mode (Ctrl+Shift to select, Shift+Insert to paste)

## [1.2.25] - 2026-01-14

### Fixed
- MCP configuration was never created - hass-mcp integration now works
- Added MCP setup to Dockerfile CMD (run.sh was not being executed)
- `/mcp` command now shows Home Assistant MCP server when `enable_mcp: true`

## [1.2.24] - 2026-01-14

### Added
- Improved tmux mouse wheel scrolling support
- Disable alternate screen buffer for better scrollback (`smcup@:rmcup@`)
- Mouse wheel bindings for scrolling in tmux copy mode

### Note
- Mouse scrolling now enabled; use middle-click or Shift+Insert to paste

## [1.2.23] - 2026-01-14

### Added
- Configure tmux with 20,000 line scrollback buffer (`history-limit`)
- Use `Ctrl+b [` then arrow keys/Page Up/Down to scroll in tmux

## [1.2.22] - 2026-01-14

### Added
- Increased terminal scrollback buffer to 20,000 lines (xterm.js)

## [1.2.21] - 2026-01-14

### Reverted
- Removed tmux mouse mode (breaks paste functionality)

### Documentation
- Added section explaining scrolling and session persistence trade-offs

## [1.2.20] - 2026-01-14

### Fixed
- Persist /root/.claude.json file (stores theme/onboarding state)
- Enable tmux mouse support for scroll wheel (`set -g mouse on`)

## [1.2.19] - 2026-01-14

### Fixed
- Store Claude Code data in /homeassistant/.claudecode (truly persistent)
- Survives addon uninstall/reinstall/rebuild
- Symlink ~/.claude and ~/.config/claude-code to HA config directory

## [1.2.18] - 2026-01-14

### Changed
- Sidebar icon changed to mdi:brain

### Fixed
- Persist both ~/.claude and ~/.config/claude-code directories
- Ensures all Claude Code auth and config survives restarts

## [1.2.17] - 2026-01-14

### Fixed
- Persist Claude Code authentication across restarts
- Symlink /root/.claude to /data/claude for persistent storage
- Restored config reading for font size, theme, and session persistence

## [1.2.16] - 2026-01-14

### Fixed
- Restored config reading for font size, theme, and session persistence
- ttyd now applies terminal_font_size, terminal_theme, and session_persistence settings

## [1.2.15] - 2026-01-14

### Fixed
- Refined AppArmor profile with focused permissions for HA config access
- Added dac_read_search capability for directory listing
- Full access to /homeassistant, /share, /media, /config directories
- Read-only access to system files, SSL, backups

## [1.2.14] - 2026-01-14

### Fixed
- Add /etc/** read permissions to AppArmor profile
- Fixes "bash: /etc/profile: Permission denied" error

## [1.2.13] - 2026-01-14

### Fixed
- Add PTY permissions to AppArmor profile (sys_tty_config, /dev/ptmx, /dev/pts/*)
- Fixes "pty_spawn: Permission denied" error when spawning terminal

## [1.2.12] - 2026-01-14

### Fixed
- Use static ttyd binary from GitHub releases instead of Alpine package
- Fixes "failed to load evlib_uv" libwebsockets error

## [1.2.11] - 2026-01-14

### Changed
- Simplified startup: run ttyd directly in CMD without script file
- Minimal configuration for debugging startup issues

## [1.2.10] - 2026-01-14

### Fixed
- Create run.sh inline via heredoc to avoid file permission issues

## [1.2.9] - 2026-01-14

### Fixed
- Add .gitattributes to enforce LF line endings for shell scripts
- Force Docker cache bust for permission fixes

## [1.2.8] - 2026-01-14

### Changed
- Use Docker's tini init system (`init: true`) instead of s6-overlay
- Simplified entrypoint configuration

## [1.2.7] - 2026-01-14

### Fixed
- Use bash instead of bashio in s6-overlay run script
- Add chmod +x /init to fix permission issues

## [1.2.6] - 2026-01-14

### Changed
- Properly configure s6-overlay v3 service structure
- Add service files in /etc/s6-overlay/s6-rc.d/ttyd

## [1.2.5] - 2026-01-14

### Changed
- Attempted switch to pure Alpine base image (reverted due to HA format requirements)

## [1.2.4] - 2026-01-14

### Fixed
- Set `init: false` for s6-overlay v3 compatibility

## [1.2.3] - 2026-01-14

### Fixed
- Force bash entrypoint to bypass s6-overlay init issues

## [1.2.2] - 2026-01-14

### Fixed
- Remove s6-overlay dependency, use plain bash with jq
- Fixes "/init: Permission denied" startup error

## [1.2.1] - 2026-01-14

### Fixed
- Corrected hass-mcp package name (was homeassistant-mcp)
- Upgraded to Python 3.13 base image for hass-mcp compatibility

## [1.2.0] - 2026-01-14

### Changed
- **Security improvement**: Removed API key from add-on config - Claude Code now handles authentication itself
- Simplified Dockerfile - use Alpine's ttyd package instead of architecture-specific downloads
- Removed model selection from config (Claude Code manages this)

### Fixed
- Docker build failure due to BUILD_ARCH variable not being passed correctly

## [1.1.0] - 2026-01-14

### Added
- Model selection option (sonnet, opus, haiku)
- Terminal font size configuration (10-24px)
- Terminal theme selection (dark/light)
- Session persistence using tmux
- s6-overlay service definitions for better process management
- Shell aliases and shortcuts (c, cc, ha-config, ha-logs)
- Welcome banner with configuration info
- Health check for container monitoring

### Changed
- Upgraded to Python 3.12 Alpine base image
- Improved architecture-specific ttyd binary installation
- Enhanced run.sh with better configuration handling
- Better error messages and validation

### Fixed
- Proper ingress base path handling

## [1.0.0] - 2026-01-14

### Added
- Initial release
- Web terminal interface using ttyd
- Claude Code integration via npm package
- Home Assistant MCP server integration for entity/service access
- Read-write access to Home Assistant configuration
- Multi-architecture support (amd64, aarch64, armv7, armhf, i386)
- Ingress support for seamless sidebar integration

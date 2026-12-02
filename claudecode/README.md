# Claude Code for Home Assistant

Run [Claude Code](https://docs.anthropic.com/en/docs/claude-code), Anthropic's AI-powered coding assistant, directly in your Home Assistant sidebar with full access to your configuration.

## Quick Start

```bash
claude "List all my automations"
claude "Turn off all lights in the living room"
claude "Create an automation to turn on lights at sunset"
claude "Why isn't my motion sensor automation working?"
```

## Requirements

- Home Assistant OS or Supervised installation
- **64-bit architecture** — `amd64` or `aarch64` (32-bit was dropped in 1.3.0)
- [Anthropic account](https://console.anthropic.com/) (authentication handled in the add-on)

## Features

- **Two UI modes**: the classic browser terminal, or the **[bb](https://github.com/get-bb/bb) agent IDE** right in the add-on panel — see [User Interface Modes](#user-interface-modes)
- **Config Access**: Read and write Home Assistant configuration files
- **hass-mcp Integration**: Direct control of HA entities and services
- **MemSearch** (optional): persistent semantic memory across sessions, fully local (ONNX embedder + Milvus Lite)
- **Playwright MCP** (optional): browser automation against the Playwright Browser add-on, plus downscaled screenshots
- **Switchable terminal renderer**: Claude's smooth full-screen renderer, the previous
  fork behaviour, or plain upstream — see [Terminal Renderer](#terminal-renderer)
- **Auto-update**: installs the latest Claude Code at startup and re-checks every 12 hours
- **Maintenance button**: check or force-update every component that can be updated from
  the running container — see [Keeping components up to date](#keeping-components-up-to-date)
- **GitHub CLI**: `gh` is preinstalled and its login now survives add-on updates
- **Session Persistence**: Optional tmux integration to preserve sessions across page refreshes
- **Secure Authentication**: Claude Code handles its own authentication securely

## User Interface Modes

The `ui_mode` option controls what the add-on's Web UI serves. **Both modes share the same
authentication, MCP servers, MemSearch memory and conversation history** — they are two
front-ends onto the same Claude Code state in `/homeassistant/.claudecode`. Switching only
needs an add-on restart, not a rebuild.

| `ui_mode` | What you get |
|-----------|--------------|
| `terminal` (default) | The ttyd web terminal. You run `claude` yourself. Lightest option. |
| `bb` | The [bb](https://github.com/get-bb/bb) agent IDE: threads, diffs, terminals and several Claude Code agents side by side, running on this add-on. |

In `bb` mode the add-on tab is bb itself: the add-on runs a bb server on the ingress
port and Home Assistant shows it in the sidebar panel, behind your HA login. HA's
address bar follows bb (`…/<panel>/projects/<id>/threads/<id>`), so a reload brings you
back to the same thread and a copied thread link opens inside HA.

Upstream bb only works at the root of a domain, while ingress serves add-ons under
`/api/hassio_ingress/<token>/`. The add-on therefore installs a build of
[s1mptom/bb](https://github.com/s1mptom/bb), a fork that adds ingress support; its CI
rebases the patches onto every new upstream stable release. The bb server has no login of
its own, so its port is deliberately not published — use the HA panel (or HA's remote
access) to reach it.

Notes for `bb` mode:

- bb drives the same `claude` CLI, so log in to Claude Code once (in `terminal` mode, or
  in a bb terminal with `claude`). Its auth, MCP servers and MemSearch are shared.
- On first start a bb project named **Home Assistant** is created on `/homeassistant`.
- bb's data (database, settings, thread storage) lives in `/data/bb`, the add-on's private
  volume, and is included in add-on backups.
- bb is baked into the image (the latest s1mptom/bb release at build time) and updates
  with a rebuild; its own in-app updater is off. `maintenance: check_updates` reports when
  a newer release exists.
- `terminal_font_size`, `terminal_theme`, `terminal_renderer` and `session_persistence`
  apply to `terminal` mode only.

## Setup

### 1. Install the Add-on

1. Add the repository to Home Assistant
2. Install the "Claude Code" add-on
3. Start the add-on
4. Open the Web UI from the sidebar

### 2. Authenticate with Claude Code

On first launch, Claude Code will prompt you to authenticate:

1. Open the terminal from the HA sidebar
2. Type `claude` to start
3. Follow the authentication prompts
4. Your credentials are stored securely by Claude Code

**Note**: The add-on does NOT require you to enter API keys in the configuration. Claude Code handles authentication itself, storing credentials securely in its own configuration directory. This is more secure than storing keys in Home Assistant's add-on config.

## Using Claude Code

### Basic Usage

Once authenticated, Claude Code is ready to help with:

- Editing Home Assistant YAML configurations
- Creating automations and scripts
- Debugging configuration issues
- Writing custom integrations

### Home Assistant Integration

With hass-mcp enabled, Claude can:

- Query entity states: "What's the temperature in the living room?"
- Control devices: "Turn off all lights in the bedroom"
- List services: "What services are available for climate control?"
- Debug automations: "Why didn't my morning routine trigger?"

### Example Commands

```bash
# Start interactive session
claude

# One-off commands
claude "Add a new automation that turns on the porch light at sunset"
claude "Check my configuration.yaml for errors"
claude "List all unavailable entities"

# Continue previous conversation
claude --continue
```

### Keyboard Shortcuts

| Shortcut | Command |
|----------|---------|
| `c` | `claude` |
| `cc` | `claude --continue` |
| `ha-config` | Navigate to config directory |
| `ha-logs` | View Home Assistant logs |
| `cc-check-updates` | Report installed vs. latest for every component |
| `cc-update-all` | Upgrade everything upgradable from the running container |

## Terminal Renderer

`terminal_renderer` picks how Claude Code's TUI is drawn in the web terminal
(`ui_mode: terminal` only). Changing it needs
a restart, not a rebuild.

| Mode | Scrolling | Selecting text | Notes |
|------|-----------|----------------|-------|
| `fullscreen` (default) | Claude's own virtualized scrollback: wheel, trackpad, PageUp/PageDown, `/scroll-speed` | over **https**: select and it is already copied. over **http**: hold **Shift** while selecting, then `Ctrl+C` | Mouse works inside Claude (click a result to expand, click to place the cursor) |
| `classic` | Poor in full-screen apps — every redraw scrolls past in the history | Select with the mouse (no Shift), then `Ctrl+C` | What this fork did before 1.6.0. Keep for old browsers, or if the renderer ever stops emitting OSC 52 |
| `upstream` | Wheel drives tmux copy-mode history (`/` search and block selection available) | Selection goes through tmux; with the shim it still reaches the browser clipboard over https. Over http, Shift+select then `Ctrl+C` | Exactly what the original Robson Felix add-on ships |

Two things are worth knowing about `fullscreen`:

**Copy-on-select needs https.** Claude Code copies by emitting an OSC 52 escape
sequence. ttyd's xterm.js has no OSC 52 handler at all, so the add-on injects a
small shim into ttyd's frontend that catches the sequence and calls
`navigator.clipboard` — and browsers only expose that API in a secure context.
Over plain `http://…:8123` it is unavailable, which is why Shift+drag (a native
xterm.js selection that bypasses the application entirely) is the documented
route there. It works on http and needs nothing installed.

**Claude's output does not land in the tmux/ttyd scrollback.** That is what the
alternate screen means, and it is the same reason `vim` leaves no trace. The
conversation itself is untouched — it is on disk, and `claude --continue` /
`/resume` bring it back fully scrollable. The one real loss is that after
quitting Claude you can no longer scroll up in the shell to re-read what it
wrote. Output from ordinary shell commands still goes to the 20,000-line
scrollback exactly as before.

Anything you want to change about tmux beyond these three presets goes in
`/homeassistant/.claudecode/tmux.conf`. It is sourced last in every mode, so it
overrides the preset, and it survives restarts, updates and rebuilds.

## Keeping components up to date

The add-on config page has no buttons — the options schema only knows
bool/list/str/int — so the `maintenance` option acts as one. Pick an action,
save, let Home Assistant restart the add-on, and it runs once at startup, writes
its report to the add-on log, and then resets itself back to `none`.

| Action | What it does |
|--------|--------------|
| `none` (default) | Nothing |
| `check_updates` | Reports installed vs. latest for every component, and flags the ones only a Rebuild can move |
| `update_all` | Upgrades everything upgradable from the running container, then reports |

`update_all` covers Claude Code, MemSearch and its Claude Code plugin, hass-mcp
and the Python helpers, both Playwright MCP servers, and the `gh` and `ha` CLIs.

It deliberately does **not** touch Node, the Docker CLI or bb. Those are
pinned tarballs and static binaries baked in by the Dockerfile, so upgrading them
in place would be silently reverted by the next add-on Update or Rebuild. They
are reported instead, tagged `needs add-on Rebuild` — bump the pins in the
Dockerfile and rebuild.

The same script is in the shell if you would rather not round-trip through the
config page:

```bash
cc-check-updates   # report only
cc-update-all      # upgrade, then report
```

## GitHub CLI (`gh`)

`gh` is preinstalled. Log in once in the terminal:

```bash
gh auth login
```

Since 1.6.0 the login persists: `~/.config/gh` and `~/.gitconfig` are symlinked
into `/homeassistant/.claudecode`, so an add-on update or rebuild no longer logs
you out. `gh auth setup-git` is re-run on every start, so `git push` to GitHub
uses that same login without a separate credential prompt.

## Remote Control (drive this box from your phone)

[Remote Control](https://code.claude.com/docs/en/remote-control) lets the Claude mobile app
and claude.ai/code drive a Claude Code session **running on this add-on**, so execution,
your HA config and the MCP servers stay local while your phone is just the window into them.

Two things make it worth wiring into the add-on rather than running by hand:

- **No inbound access needed.** The session only makes outbound HTTPS calls and never opens
  a port, so it works behind CGNAT / a dynamic IP with no port forwarding, VPN or HTTPS
  reverse proxy.
- **It cannot be restarted remotely.** Claude Code drops Remote Control after roughly ten
  minutes without network, and since the process registers itself outbound, there is nothing
  to reconnect to once it exits. Away from home, one blip used to end it until you got back.
  The add-on therefore runs it in a **restart loop** inside a dedicated tmux session (`rc`),
  so it recovers by itself and also comes back after an add-on or host reboot.

Set `remote_control` to:

| Value | Behaviour |
|-------|-----------|
| `disabled` (default) | Nothing runs. |
| `interactive` | `claude --remote-control` — **one** persistent session, always ready to talk to. You can also `tmux attach -t rc` and type in it locally. |
| `server` | `claude remote-control` — waits for connections and **creates sessions on demand** (up to `--capacity`, default 32), so you can start new ones from the phone. |

Requirements: a **claude.ai login** (`/login` — Remote Control does not work with an API key,
Bedrock, or a custom `ANTHROPIC_BASE_URL`), and `claude` must have been run in `/homeassistant`
once to accept workspace trust.

To find the session: open the Claude app → **Code** tab → it appears as **Home Assistant**
with a computer icon and a green dot. For the session URL or QR code, run
`tmux attach -t rc` in the add-on terminal (detach with `Ctrl-b d`).

Note that `/resume` is terminal-only, so old local conversations cannot be re-attached from
the phone — you continue the live Remote Control sessions or start new ones. This is separate
from `/rc`, which you can still run inside any normal session to hand that specific
conversation to your phone.

### Upgrading MemSearch

Easiest: set `maintenance: update_all` (see
[Keeping components up to date](#keeping-components-up-to-date)) — it upgrades
the venv and refreshes the Claude Code plugin for you.

By hand, use the **venv's** pip, not the plain `pip`/`pip3` on `PATH`:

```bash
/homeassistant/.claudecode/memsearch-venv/bin/pip install --upgrade 'memsearch[onnx]'
```

Running `pip install --upgrade 'memsearch[onnx]'` (which is what MemSearch itself suggests
when a new version is out) installs into the container's **system** Python instead. That
appears to work — `memsearch --version` even reports the new version, because pip overwrites
`/usr/local/bin/memsearch`, which is normally a symlink into the venv. But the container
filesystem is rebuilt from the image on every restart, so the upgrade disappears and startup
re-points the symlink at the venv's older copy. Only `/homeassistant/.claudecode` persists.

The same applies to anything else installed by hand inside the add-on, including
`claude --upgrade` — use the add-on's own update instead (see `auto_update_claude`).

## Configuration Options

| Option | Description | Default |
|--------|-------------|---------|
| `ui_mode` | `terminal` (ttyd) or `bb` (bb agent IDE in the panel) | terminal |
| `remote_control` | `disabled` / `interactive` / `server` — always-on session drivable from the Claude mobile app | disabled |
| `enable_mcp` | Enable HA integration (hass-mcp) | true |
| `enable_playwright_mcp` | Enable Playwright MCP — needs the Playwright Browser add-on | false |
| `playwright_cdp_host` | Playwright Browser hostname; empty = auto-detect | "" |
| `terminal_font_size` | Font size (10-24) — `terminal` mode only | 14 |
| `terminal_theme` | dark or light — `terminal` mode only | dark |
| `terminal_renderer` | `fullscreen` / `classic` / `upstream` — how the TUI is drawn; `terminal` mode only | fullscreen |
| `working_directory` | Start directory | /homeassistant |
| `session_persistence` | Use tmux for persistent sessions — `terminal` mode only | true |
| `auto_update_claude` | Install latest Claude Code at startup, re-check every 12h | true |
| `memsearch_enabled` | Persistent semantic memory (local ONNX + Milvus Lite) | false |
| `memsearch_model` | MemSearch embedding model (~558 MB download on first use) | bge-m3 |
| `maintenance` | One-shot action: `check_updates` / `update_all`; resets itself to `none` | none |

## File Locations

| Path | Description | Access |
|------|-------------|--------|
| `/homeassistant` | HA configuration directory | read-write |
| `/share` | Shared folder | read-write |
| `/media` | Media folder | read-write |
| `/ssl` | SSL certificates | read-only |
| `/backup` | Backups | read-only |

## Session Persistence

When `session_persistence` is enabled, the add-on uses tmux to maintain your terminal session. This means:

- Your session survives browser refreshes
- You can disconnect and reconnect without losing context
- Claude Code conversations are preserved

### tmux Commands

If you're new to tmux:

| Key | Action |
|-----|--------|
| `Ctrl+b d` | Detach from session (keeps it running) |
| `Ctrl+b [` | Enter scroll/copy mode (use arrow keys) |
| Mouse wheel | Scroll up/down — handled natively by the browser |
| `q` | Exit scroll/copy mode |

### Copy and Paste

How you copy depends on `terminal_renderer` and, for one of the routes, on whether
Home Assistant is reachable over https. See
[Terminal Renderer](#terminal-renderer) for the full picture.

| Action | `fullscreen` (default) | `classic` / `upstream` |
|--------|------------------------|------------------------|
| **Copy over https** | Select with the mouse — the shim puts it in the clipboard for you | Select, then `Ctrl+C` |
| **Copy over http** | Hold **Shift** while selecting, then `Ctrl+C` | Select, then `Ctrl+C` |
| **Paste** | `Ctrl+V` / `Cmd+V`, or right-click | same |

Note that earlier versions of this README claimed selection "goes to the system
clipboard automatically" in the old (now `classic`) setup. That was never true:
ttyd's frontend has no `copyOnSelect` option, so `Ctrl+C` was always required
there. Automatic copy-on-select genuinely exists only in `fullscreen`, and only
where the browser grants clipboard access.

#### Authenticating Claude Code (first launch)

The authentication URL can be long and may wrap across multiple lines. To handle this:

1. **Zoom out** your browser (`Ctrl + -` or `Cmd + -`) until the URL fits on a single line
2. **Click the link** — it should open in a new tab
3. Complete authentication in the browser and **copy the auth code**
4. Click back on the terminal and **paste** it

If clicking the link doesn't work, select the URL with your mouse and copy it —
`Ctrl+C` in `classic`/`upstream`, or Shift+select then `Ctrl+C` in `fullscreen`
over plain http — then paste it into your browser's address bar.

### Scrolling and Session Persistence Trade-offs

**With tmux (`session_persistence: true`):**
- ✅ Session survives browser refresh/disconnect
- ✅ Can detach and reattach to running sessions
- ✅ Long-running Claude tasks continue in background
- ✅ Copy/paste and scrolling per `terminal_renderer` (see above)
- ✅ 20,000 line scrollback buffer for ordinary shell output

**Without tmux (`session_persistence: false`):**
- ✅ Simpler terminal behavior
- ❌ Session lost on browser refresh
- ❌ Session lost if add-on restarts

**Recommendation:** leave `session_persistence: true` (the default). It does not cost
you copy/paste in any renderer mode, so there is little reason to turn it off.

## Security

### Authentication
- **No API keys in add-on config**: Claude Code handles authentication itself
- Credentials are stored securely in Claude Code's own directory (`~/.claude/`)
- This is more secure than storing keys in Home Assistant's configuration

### Container Security
- The Supervisor token is automatically managed and not exposed
- File access is limited to mapped directories
- The add-on runs in an isolated container

## Troubleshooting

### Authentication issues

Claude Code manages its own authentication. If you have issues:
1. Type `claude` to start the authentication flow
2. Follow the prompts to log in or enter your API key
3. Credentials are saved automatically for future sessions

**Can't copy the URL or paste the auth code?** See [Copy and Paste](#copy-and-paste) — selection copies automatically, and the URL may need browser zoom-out to stay on one line.

### hass-mcp not working

1. Verify `enable_mcp` is true in configuration
2. Check add-on logs for connection errors
3. Restart the add-on after configuration changes

### Terminal not loading

1. Check that the add-on is running (green indicator)
2. Try refreshing the page
3. Check browser console for errors
4. Review add-on logs for ttyd errors

### Copy-on-select does nothing (`terminal_renderer: fullscreen`)

Work down this list — each step tells you which half is broken.

1. **Are you on https?** `navigator.clipboard` does not exist in an insecure
   context, and `http://homeassistant.local:8123` is *not* one (only https, wss,
   `file:`, loopback and `localhost` count). Over http, Shift+select then
   `Ctrl+C` is the supported route and always works.
2. Open DevTools and check `window.WebSocket.name`. If it is not `"Patched"`,
   the shim never loaded — look for `ttyd frontend patched with the OSC 52
   clipboard shim` in the add-on log, and for a `[WARN]` next to it.
3. Check `window.__osc52_last`.
   - A string → the shim worked and the browser refused the clipboard write
     (insecure context, or a permission you denied).
   - `undefined` → no OSC 52 arrived. Confirm tmux has `set-clipboard on`
     (`tmux show -g set-clipboard`) — under the default `external` tmux drops
     the sequence before it ever reaches the browser.
4. Still nothing? Switch `terminal_renderer` to `classic`. It does not depend on
   OSC 52 at all, and the mechanism Claude Code uses here is undocumented, so it
   could change in a future release.

To check the transport without a browser, run the bundled probe inside the
add-on (it speaks ttyd's protocol directly):

```bash
tmux kill-server 2>/dev/null
ttyd --port 7690 -W --index /data/ttyd-index.html tmux new-session -A -s probe &
python3 /usr/local/share/verify-osc52.py 7690
```

Expect `alt-screen ?1049h`, `mouse ?1000h`, `mouse SGR ?1006h` and
`OSC 52 clipboard` to all read `True` in `fullscreen`. Kill the tmux server
between runs and use a fresh port each time — a surviving ttyd or a second tmux
client will hand you a confident but wrong answer.

### The maintenance action runs on every restart

It is supposed to reset itself to `none` through the Supervisor API once it has
run. If the log says `Could not reset maintenance`, the reset call failed — set
the option back to `none` by hand in the add-on configuration.

### bb mode: the tab stays blank or shows a 502

The bb server takes ~20 seconds to come up after a start; reload the panel. If it
persists, look in the add-on log and in `/data/bb/logs/` (`server-stdio.log`,
`host-daemon-stdio.log`) for the reason.

### Session not persisting

1. Ensure `session_persistence` is set to true
2. The session is named "claude" - it will auto-attach on reconnect

### Configuration changes not applying

After changing configuration:
1. Save the configuration
2. Restart the add-on completely

## Support

- [GitHub Issues](https://github.com/s1mptom/hass-addons/issues)
- [Home Assistant Community](https://community.home-assistant.io/)

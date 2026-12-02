# bb inside Home Assistant ingress — patched bb fork

Date: 2026-12-01. Status: draft for approval.

## Intent

Pavel wants to click **Claude Code** in the Home Assistant sidebar and get the **bb**
agent IDE right there, inside HA, working with the Claude Code that runs in the
`claudecode` add-on. Today bb cannot do that: its web UI only works at the root of a
domain, and HA ingress serves add-ons under `/api/hassio_ingress/<token>/`. bb is MIT
open source, so we keep a small patched fork of it that understands the ingress prefix,
keep it in sync with upstream automatically, and ship it in the add-on.

This is a private hobby build. No upstream issue, no pull request.

## Goals

- In `ui_mode: bb`, the add-on's ingress panel **is** bb: threads, timeline, composer,
  terminals, settings and bundled plugins work under the ingress prefix, from
  `https://ha.ptlx.uk` and from the LAN address.
- The fork follows upstream **stable** releases by itself; the common case needs no
  manual work. When our patch stops applying, nothing ships and the add-on keeps the
  last good build.
- **The address stays inside HA** (Pavel's decision): HA's address bar follows bb's
  route, so F5 brings back the same thread, and links bb copies point into the HA panel
  (they open with HA's sidebar and survive ingress-session expiry).
- `ui_mode: terminal` stays as it is, switchable by a restart.

## Non-goals

- Upstream contribution (comments on get-bb/bb#8423, PRs).
- A general base-path feature for other hubs (JupyterHub, Kubeflow) beyond what HA needs.
- bb's desktop and mobile apps; bb Connect (stays available inside bb's own settings,
  but the add-on no longer depends on it).

## Anti-goals (a failure even if it works)

- bb reachable without HA authentication from anywhere beyond the add-on's internal
  hassio network.
- A patched build that breaks bb served at `/` (header absent ⇒ upstream behaviour).
- A per-release manual chore: rebasing by hand every week.
- A sprawling patch touching dozens of files — every touched line is a future conflict.

## Constraints and facts (verified)

- **Ingress**: the Supervisor proxies `/api/hassio_ingress/<token>/<path>` to
  `http://<addon>:<ingress_port>/<path>` with the prefix stripped, passes WebSockets
  (`ingress_stream: true` already set), and sends the prefix in the
  **`X-Ingress-Path`** request header. The token is per add-on and not something to
  hard-code, so the prefix must come from the request, not from configuration.
- **bb server already answers everything under a stripped prefix** (page, assets, API,
  WebSocket — reproduced in get-bb/bb#8423). Only the client side and a few URLs the
  server emits assume `/`.
- Root-assuming places found in bb `desktop-v0.50.1` (the issue lists permalinks):
  - `apps/app/index.html` root-absolute asset/icon/manifest paths; `vite.config.ts` has
    no `base`; Vite's dynamic-import preload URLs are `/assets/...`.
  - API base = `window.location.origin` (`apps/app/src/lib/sdk.ts`,
    `apps/app/src/lib/api-server.ts`).
  - WebSocket URLs from `window.location.host` + path (`apps/app/src/lib/dev-websocket-url.ts`,
    used for `/ws` and terminals `/ws/terminals/...`).
  - `<BrowserRouter>` without `basename` (`apps/app/src/main.tsx`).
  - 3 root-absolute `fetch("/...")`: `hooks/queries/plugin-contribution-requests.ts`,
    `lib/stale-chunk-recovery.ts`, `plugins/tasks/views/detail/attachments.tsx`.
  - 18 files use `window.location.origin|host` (links, clipboard, onboarding, plugin
    links, monaco loader, push-notifications client); only those that build URLs to
    this bb need the prefix.
  - Server emits plugin bundle URLs `/api/v1/plugin-app-assets/<hash>/...`
    (`apps/server/src/services/plugins/app-bundle.ts`, `routes/plugins.ts`,
    `server.ts`) and serves `index.html` from `server.ts`.
- **Host / Origin guard** (`apps/server/src/browser-request-guard.ts`): accepts Host =
  `localhost`, an IP, or the hostname of `BB_APP_URL`; checks `Origin` against those
  plus `X-Forwarded-Host`. `BB_APP_URL` takes one value, so it alone would let
  `https://ha.ptlx.uk` and the LAN IP in but reject `http://homeassistant.local:8123`
  (403 on WebSocket and mutations). What Host the Supervisor forwards must be checked
  live.
- **Build**: pnpm 9.15 monorepo, Node ≥ 22.19 (CI uses 24): `pnpm install
  --frozen-lockfile` → `pnpm build` (turbo) → `npm pack` in `packages/bb-app`
  (upstream `publish-bb-app.yml`, 45-min budget on `ubuntu-latest`). The tarball is
  platform-neutral; native modules come from prebuilds at install time — verified on
  the HA box with the npm package: works on amd64 without install scripts.
- **Upstream** moves daily; stable releases are tags `desktop-vX.Y.Z` matching the
  `bb-app` version on npm.
- **Add-on** (from 1.7.0 work, uncommitted): bb lives in `/opt/bb` (AppArmor mmap only
  there), `SQLITE_TMPDIR=/tmp`, data in `/data/bb`, AppArmor `/data/bb/** ixmr`. The
  add-on is built on the device from the Dockerfile; no CI on the add-on side.

## Approaches considered

1. **Runtime shim in the add-on** (proxy injects a script; service worker rewrites
   HTTP, patched `WebSocket`, `history.replaceState` for the router). No fork, works
   with npm `bb-app`. Rejected by Pavel: a hack that any bb update can break silently,
   and service workers need HTTPS (LAN `http://` would not work).
2. **Base-path support upstream** via get-bb/bb#8423. The proper fix, but needs
   maintainer sign-off and contributor approval; timing is not ours. Pavel does not
   want to engage upstream.
3. **Own fork with the patch, auto-synced to upstream, built in CI and installed by
   the add-on. — CHOSEN.** Works now, no browser tricks, works over plain HTTP. Cost:
   keeping a patch alive against a fast-moving repo, mitigated by keeping the patch
   small and centralized and by an automated sync that fails loudly.

## Design

### A. Fork repository and sync (same pattern as the yandex_smart_home fork)

- GitHub fork **`s1mptom/bb`**; local clone `/Users/pavel/myProjects/HAOS/bb`.
- Default branch **`ha`** holds only our material: `patches/*.patch` (in upstream paths),
  `scripts/make-patch.sh` (regenerate patches from a working tree on top of an upstream
  tag), `.github/workflows/ha-release.yml`, a short `README-ha.md`.
- **`ha-release.yml`** — daily cron + manual dispatch:
  1. Find the newest upstream stable tag `desktop-vX.Y.Z` (no `-alpha/-beta/-nightly`).
  2. If a release for that upstream version **with the current patch revision** already
     exists, exit.
  3. Check out the tag, `git apply -3` every patch in order. Any failure ⇒ job fails, no
     release (GitHub emails the failure).
  4. `pnpm install --frozen-lockfile`, `pnpm build`, the upstream smoke for the tarball,
     plus our own smoke (below), `npm pack` in `packages/bb-app`.
  5. Publish GitHub Release **`vX.Y.Z-ha.N`** (`N` = patch revision, starts at 1, bumps
     when patches change for the same upstream version) with the `bb-app-X.Y.Z.tgz`
     asset, marked Latest.
- Upstream workflows inherited by the fork (nightly publish, desktop builds, deploys)
  must not run or must be disabled in the fork's Actions settings.

### B. The patch: base path taken from the request

One idea, applied in as few places as possible:

- **Server**, opt-in by env `BB_TRUST_INGRESS_PATH=1` (off ⇒ exact upstream behaviour):
  - On requests that return the app page, read `X-Ingress-Path`, validate it as a plain
    path (`^(/[A-Za-z0-9._~-]+)+$`, no trailing slash, no `..`), and inject it into the
    page: `window.__BB_BASE_PATH__ = "<prefix>"` before any app script, plus rewriting
    the page's root-absolute `src`/`href` (entry script, CSS, fonts, icons, manifest)
    to carry the prefix.
  - Prefix the root-absolute URLs the server emits to the client per request (plugin
    app asset URLs `/api/v1/plugin-app-assets/...`, icons/manifest if dynamic).
  - Under the same flag, the Host/Origin guard also trusts the host in
    `X-Forwarded-Host` (set by HA from the address the browser used), so bb works under
    every name HA is reached by (`ha.ptlx.uk`, LAN IP, `homeassistant.local`). The
    Origin must still match that host, so cross-site requests stay blocked.
    *Builder's call (made during review), small and confined to
    `browser-request-guard.ts`.*
  - Headers are trustworthy only because the port is reachable solely from the hassio
    internal network and HA sets them at ingress; hence opt-in.
- **Client**: one helper (e.g. `apps/app/src/lib/base-path.ts`) returning
  `window.__BB_BASE_PATH__ ?? ""`, used by:
  - API base (`sdk.ts`, `api-server.ts`) and the WebSocket URL builder(s);
  - `<BrowserRouter basename={basePath}>`;
  - the 3 root-absolute fetches;
  - the link/clipboard/plugin-link builders among the 18 origin users that produce
    URLs to this bb (thread links, message links) — others untouched;
  - inline favicon/manifest script in `index.html`, stale-chunk recovery `fetch("/")`.
- **Vite dynamic chunks**: make preload/dynamic-import URLs prefix-safe (e.g. relative
  `base` or `renderBuiltUrl`), verified under a prefix.
- Bundled plugin frontends that call root paths directly (e.g. side-chat, tasks) are
  covered through the SDK base where possible, individually otherwise.

### B2. Keeping the address inside HA (HA's app-panel iframe protocol)

HA's app panel (`src/panels/app/ha-panel-app.ts` in home-assistant/frontend) already
has a `postMessage` protocol for this; Pavel runs HA 2026.11.3, which includes the
sidebar-route fix (#54404, 2026-09-27). Facts from the source:

- The iframe always loads `ingress_url` (the sub-path is **not** passed on load).
- iframe → HA: `{type: "home-assistant/navigate", path, options}` makes HA navigate;
  `{type: "home-assistant/subscribe-properties"}` subscribes.
- HA → iframe: `{type: "home-assistant/properties", narrow, route: {prefix, path}, ...}`
  on subscribe and on every HA route change; for a sidebar entry `route.prefix` is the
  panel path (e.g. `/b6f3b3a4_claudecode`) and `route.path` the tail after it.

In the patch, active only when the page was served with an ingress prefix and runs in
a parent frame:

- On boot, subscribe. On `properties`: remember `route.prefix`; if `route.path` differs
  from bb's current route, navigate bb there (replace) — this is how F5 and pasted links
  land in the right thread.
- On every bb route change: send `navigate` with `prefix + path (+ search + hash)` and
  `replace: true`; skip when it equals the last route HA reported (no ping-pong).
- Link/clipboard builders for thread/message URLs use `origin + route.prefix + path`
  once the prefix is known (fallback: current behaviour).
- Query strings may not survive F5 (HA's `route.path` carries the path only) — accepted.

### C. Add-on changes (`hass-addons/claudecode`, on top of the uncommitted 1.7.0 work)

Shipped **as 1.7.0** (still unpushed): the bb Connect / `bb-panel.py` variant is dropped
without ever being released. *Builder's call.* Live verification needs a push to
`s1mptom/hass-addons` main (the add-on installs from GitHub), done with Pavel's go-ahead.


- **Dockerfile**: install bb from the fork's latest GitHub Release asset (resolve via
  the GitHub API, `npm install <tarball>` into `/opt/bb`), instead of npm `bb-app`.
  Busted by `BUILD_VERSION` like the other moving layers.
- **run.sh, `ui_mode: bb`**: run bb **directly on the ingress port**:
  `bb-app --no-in-app-updates --server-bind-host 0.0.0.0 --server-port 7681`, env
  `BB_TRUST_INGRESS_PATH=1` (`BB_APP_URL` is not needed thanks to the forwarded-host
  trust above). Keep the restart loop and first-start
  project creation. `bb-panel.py` and its Dockerfile line are removed.
- Port 7681 has no host mapping (same exposure as ttyd today): reachable only through
  ingress / the internal network.
- **maintenance.sh**: report installed fork release vs. latest fork release (image
  component — updates with the add-on version).
- README / CHANGELOG / translations describe "bb opens inside HA"; bb Connect mentioned
  as optional.

### D. Verification

- Patched build served at `/` (no header) behaves like upstream — checked locally.
- Under a prefix-stripping proxy that sets `X-Ingress-Path` (the issue's reproduction
  proxy, plus the header): headless browser (Playwright) loads bb, no blank root, opens
  a thread, a terminal WebSocket connects, a plugin panel loads, navigation and reload
  keep the prefix. This smoke also runs in `ha-release.yml`.
- Live: `https://ha.ptlx.uk` sidebar → Claude Code → bb; same over the LAN IP; a Claude
  Code thread runs in `/homeassistant`; opening a thread changes HA's address bar, F5
  returns to it, a copied thread link opens it inside HA in a fresh tab.

## Left to the builder

- Exact split of the patch into files and the injection mechanics on the server.
- Which of the 18 `origin` users really need the prefix.
- CI caching, which upstream tests to run, and how the browser smoke is wired.
- How the Dockerfile picks "latest release" (API vs. a pinned tag) and how
  `BB_APP_URL` is read from HA.

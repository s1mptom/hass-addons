# bb inside HA ingress — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** bb's web UI runs inside the Home Assistant ingress panel of the `claudecode` add-on, with HA's address bar following bb, built from a patched bb fork that auto-syncs to upstream releases.

**Architecture:** A patch series on top of upstream bb makes the server inject the ingress prefix (from `X-Ingress-Path`, opt-in by env) into the app page and makes the client derive every root-absolute URL from it; a small client bridge speaks HA's app-panel `postMessage` protocol. A fork repo with an orphan `ha` branch carries the patches and a GitHub Actions workflow that applies them to each upstream stable tag, builds `bb-app`, and publishes a release tarball. The add-on installs that tarball and serves bb directly on its ingress port.

**Tech Stack:** bb monorepo (pnpm 9.15.0, turbo, TypeScript, React + react-router-dom, Vite, Hono server, vitest), Node 24, Playwright (smoke), GitHub Actions, HA add-on (Debian base, bash, AppArmor).

**Spec:** `hass-addons/docs/superpowers/specs/2026-12-01-bb-ingress-fork-design.md`

## Global Constraints

- Opt-in env flag: `BB_TRUST_INGRESS_PATH=1`. Without it (or without the header) the server and client behave exactly like upstream.
- Prefix source: request header `X-Ingress-Path`; valid only if it matches `^(/[A-Za-z0-9._~-]+)+$` (no trailing slash, no `..` segment); otherwise ignored as if absent.
- Client global: `window.__BB_BASE_PATH__: string`, default `""` when not injected.
- HA protocol message types, verbatim: `home-assistant/subscribe-properties`, `home-assistant/properties` (payload `route: {prefix: string, path: string}`), `home-assistant/navigate` (payload `path: string, options: {replace: true}`).
- Upstream stable tags only: `desktop-vX.Y.Z` (skip `-alpha`, `-beta`, `-nightly`). Release tag `vX.Y.Z-ha.N` (N starts at 1), asset `bb-app-X.Y.Z.tgz`, marked Latest.
- Fork: `github.com/s1mptom/bb`, local clone `/Users/pavel/myProjects/HAOS/bb`, default branch `ha` (orphan: only `patches/`, `scripts/`, `smoke/`, `.github/workflows/ha-release.yml`, `README-ha.md`). Patch commits live on local branch `ha-dev` based on the upstream tag.
- Build: Node 24, pnpm 9.15.0, `pnpm install --frozen-lockfile`, `pnpm build`, `npm pack` in `packages/bb-app`.
- Add-on: bb in `/opt/bb`, `BB_DATA_DIR=/data/bb`, `SQLITE_TMPDIR=/tmp`, `bb-app --no-in-app-updates --server-bind-host 0.0.0.0 --server-port 7681`, `ui_mode: terminal|bb`, add-on version `1.7.0`.
- Public actions — creating the GitHub fork, any push to `s1mptom/bb` or `s1mptom/hass-addons`, updating the add-on on HA — happen only after Pavel's explicit go-ahead in the conversation. Messages on GitHub/commits in English; replies to Pavel in Russian.

## Review Focus

- bb served at `/` with no header (desktop, flag off) must look and behave exactly like upstream → Task 2 `serves upstream shell when header absent`, Task 3 `basePath() is empty without injection`.
- Hostile or malformed `X-Ingress-Path` (`/a/../b`, `/a/`, `"><script>`, empty, 4 KB long) must never reach the page → Task 2 `ignores invalid ingress paths`.
- HA `properties` and bb `navigate` must not ping-pong, and a `properties` message that arrives before the router has rendered must still land → Task 4 `does not echo HA's own route back` and `applies route received before first render`.
- With the flag on, a request whose `Origin` is a foreign site must still be rejected → Task 2 `rejects foreign origin even when ingress-trusted`.
- F5 on a deep HA URL (`/<panel>/projects/p/threads/t`) must reopen that thread, and plugin bundles must load under the prefix → Task 5 smoke cases `deep reload lands in thread` and `plugin panel loads under prefix`.

---

### Task 1: Local fork workspace

**Files:**
- Create: `/Users/pavel/myProjects/HAOS/bb` (git clone of `https://github.com/get-bb/bb.git`)
- Create (orphan branch `ha`): `README-ha.md`, `patches/.gitkeep`

**Interfaces:**
- Produces: remote `upstream` = get-bb/bb; branch `ha-dev` at tag `desktop-v0.50.1`; orphan branch `ha`. `.contextignore` entry so the HAOS semantic index skips this huge repo except `patches/`, `scripts/`, `smoke/`.

- [ ] **Step 1:** Clone with `--origin upstream`, fetch tags, `git switch -c ha-dev desktop-v0.50.1`.
- [ ] **Step 2:** `git switch --orphan ha`, add `README-ha.md` (what the fork is, branch layout, how to regenerate patches, how releases are named), commit "ha: fork scaffolding". Switch back to `ha-dev`.
- [ ] **Step 3:** `pnpm install --frozen-lockfile && pnpm build` on `ha-dev` (Node 24) to prove the untouched tree builds locally. Expected: exit 0, `packages/bb-app/dist/bb-app.js` exists. Record wall time in `README-ha.md`.
- [ ] **Step 4:** Add `bb/` to the HAOS `.contextignore` the same way dreame is excluded (see memory `memory-stack.md`), keeping `bb/patches`, `bb/scripts`, `bb/smoke` indexable if the ignore syntax allows; otherwise exclude all of `bb/`.

### Task 2: Server — ingress prefix in the shell, trusted forwarded host

**Files:**
- Create: `apps/server/src/ingress-path.ts`
- Modify: `apps/server/src/server.ts` (`registerStaticAppRoutes` / `serveAppShell`, ~lines 300-385)
- Modify: `apps/server/src/browser-request-guard.ts` (`requestHostProblem`, `isTrustedOrigin`)
- Test: `apps/server/src/ingress-path.test.ts`, `apps/server/src/static-shell.test.ts` (extend), `apps/server/src/browser-request-guard.ingress.test.ts`

**Interfaces:**
- Produces: `export function resolveIngressPrefix(headerValue: string | undefined, env?: NodeJS.ProcessEnv): string | null` — `null` unless `env.BB_TRUST_INGRESS_PATH === "1"` and the value matches the Global Constraints regex. `export function applyIngressPrefixToShell(html: string, prefix: string): string` — inserts `<script>window.__BB_BASE_PATH__=<JSON-encoded prefix></script>` right after `<head>` and rewrites every `src="/…"` / `href="/…"` (not `//`) to `prefix + "/…"`.
- `serveAppShell` takes the request's `X-Ingress-Path`; when a prefix resolves, the ETag is computed over the prefixed HTML (different prefixes ⇒ different ETags).

- [ ] **Step 1: Write failing tests** in `ingress-path.test.ts`:
  - `resolves a valid prefix when trusted` — `resolveIngressPrefix("/api/hassio_ingress/AbC-12_x", {BB_TRUST_INGRESS_PATH:"1"}) === "/api/hassio_ingress/AbC-12_x"`.
  - `ignores the header when not trusted` — same value, `{}` ⇒ `null`.
  - `ignores invalid ingress paths` — each of `"/a/../b"`, `"/a/"`, `"/\"><script>"`, `""`, `"/" + "a".repeat(4096) + "/x/.."`, `"relative"` ⇒ `null` with the flag on.
  - `prefixes root-absolute src and href only` — input `<head></head><link href="/a.css"><script src="/b.js"></script><a href="//cdn/x">` with prefix `/p` ⇒ contains `href="/p/a.css"`, `src="/p/b.js"`, `href="//cdn/x"` unchanged, and `window.__BB_BASE_PATH__="/p"` before the first `<link`.
- [ ] **Step 2:** In `static-shell.test.ts` add `serves upstream shell when header absent` (flag on, no header ⇒ body byte-identical to the flag-off response) and `serves prefixed shell for ingress requests` (flag on, header `/p` ⇒ entry script `src="/p/assets/…"`, rendered shell-head plugin URLs `/p/api/v1/plugin-app-assets/…`).
- [ ] **Step 3:** In `browser-request-guard.ingress.test.ts`: `accepts forwarded host origin when ingress-trusted` (flag on, headers `x-ingress-path: /p`, `host: 172.30.33.5:7681`, `x-forwarded-host: ha.example.org`, `x-forwarded-proto: https`, `origin: https://ha.example.org` ⇒ `browserRequestProblem` returns `null`, `requestHostProblem` returns `null`); same with `host: ha.example.org`; `rejects foreign origin even when ingress-trusted` (same but `origin: https://evil.example` ⇒ 403); `keeps upstream behaviour without the flag` (flag off, same headers ⇒ 403).
- [ ] **Step 4:** Run `pnpm --filter @bb/server exec vitest run src/ingress-path.test.ts src/static-shell.test.ts src/browser-request-guard.ingress.test.ts` — expected FAIL (missing module / assertions).
- [ ] **Step 5:** Implement. Guard change: when `resolveIngressPrefix(req.header("x-ingress-path"))` is non-null, `requestHostProblem` accepts and `isTrustedOrigin` treats every `requestTargets(context)` entry as trusted (Origin must still equal one of their origins).
- [ ] **Step 6:** Re-run the three test files — PASS; then `pnpm --filter @bb/server test` — PASS (no upstream regressions).
- [ ] **Step 7:** Commit on `ha-dev`: "server: serve the app under an HA ingress prefix (opt-in)".

### Task 3: Client — every app URL from `basePath()`

**Files:**
- Create: `apps/app/src/lib/base-path.ts`, `apps/app/src/lib/base-path.test.ts`
- Modify: `apps/app/src/lib/sdk.ts`, `apps/app/src/lib/api-server.ts`, `apps/app/src/lib/dev-websocket-url.ts` (`buildBrowserWebSocketUrl`), `apps/app/src/main.tsx` (`<BrowserRouter basename>`), `apps/app/src/hooks/queries/plugin-contribution-requests.ts:46`, `apps/app/src/lib/stale-chunk-recovery.ts:24`, `plugins/tasks/views/detail/attachments.tsx:17`, `apps/app/src/lib/plugin-frontend.ts` (where `bundle.jsUrl`/`cssUrl` are imported/prefetched), `apps/app/index.html` (inline favicon/manifest script, lines ~53-80), `apps/app/vite.config.ts`
- Test: `base-path.test.ts`, `dev-websocket-url.test.ts` (extend)

**Interfaces:**
- Produces: `export function basePath(): string` (`window.__BB_BASE_PATH__ ?? ""`, `""` outside a browser); `export function withBasePath(path: string): string` (prefixes paths starting with a single `/`, returns absolute URLs and `//` URLs unchanged); `export function appOriginWithBase(): string` (`window.location.origin + basePath()`).

- [ ] **Step 1: Failing tests** in `base-path.test.ts`: `basePath() is empty without injection`; `withBasePath prefixes root paths` (`__BB_BASE_PATH__="/p"`: `"/api/v1/x"` ⇒ `"/p/api/v1/x"`, `"https://a/b"` unchanged, `"//cdn/x"` unchanged, `"rel"` unchanged); `appOriginWithBase` ⇒ `location.origin + "/p"`. In `dev-websocket-url.test.ts`: `builds ws url under base path` (`/p`, path `/ws` ⇒ ends with `/p/ws`).
- [ ] **Step 2:** Run `pnpm --filter @bb/app exec vitest run src/lib/base-path.test.ts src/lib/dev-websocket-url.test.ts` — FAIL.
- [ ] **Step 3:** Implement `base-path.ts`; use `appOriginWithBase()` as `BASE_URL` in `sdk.ts` and `api-server.ts`; `withBasePath(path)` in `buildBrowserWebSocketUrl` (non-dev branch) and in the three root fetches and the plugin bundle URLs; `basename={basePath() || undefined}` on `BrowserRouter`; in `index.html` inline script prepend `(window.__BB_BASE_PATH__||"")` to the four built paths.
- [ ] **Step 4:** In `vite.config.ts` add `experimental.renderBuiltUrl(filename, {hostType})`: `hostType === "js"` ⇒ `{ runtime: \`(window.__BB_BASE_PATH__||"")+${JSON.stringify("/" + filename)}\` }`; `hostType === "css"` ⇒ `{ relative: true }`; otherwise leave default. (Dynamic-import preloads and CSS font URLs then work under any prefix; the HTML is rewritten by the server.)
- [ ] **Step 5:** Run the two test files — PASS; `pnpm --filter @bb/app test` — PASS; `pnpm build` — exit 0, and `grep -c '__BB_BASE_PATH__' apps/app/dist/assets/index-*.js` ≥ 1.
- [ ] **Step 6:** Commit: "app: derive every app URL from the injected base path".

### Task 4: Client — HA panel bridge and links into HA

**Files:**
- Create: `apps/app/src/lib/ha-panel-bridge.ts`, `apps/app/src/lib/ha-panel-bridge.test.ts`, `apps/app/src/components/HaPanelBridge.tsx`
- Modify: `apps/app/src/main.tsx` (render `<HaPanelBridge />` inside `BrowserRouter`), `apps/app/src/lib/thread-actions/core-thread-actions.ts` (`getThreadUrl`), `apps/app/src/lib/message-clipboard.ts` (message links) — plus any other of the 18 `window.location.origin` users that build a URL to a bb route (grep, decide per file, list them in the commit message).

**Interfaces:**
- Consumes: `basePath()` from Task 3.
- Produces: `export function createHaPanelBridge(deps: { parent: Pick<Window, "postMessage"> | null; addMessageListener: (fn: (ev: MessageEvent) => void) => () => void; navigateApp: (path: string) => void; currentAppPath: () => string; }): { start(): void; onAppLocation(path: string): void; haPanelPrefix(): string | null; stop(): void }`. Active only when `basePath() !== ""` and `parent` is not the own window. `export function appRouteUrl(path: string): string` — `location.origin + (haPanelPrefix() ?? basePath()) + path`.

- [ ] **Step 1: Failing tests** in `ha-panel-bridge.test.ts` (fake parent + fake listener):
  - `subscribes on start` — first posted message is `{type:"home-assistant/subscribe-properties"}`.
  - `navigates the app to HA's route` — deliver `{type:"home-assistant/properties", route:{prefix:"/addon", path:"/projects/p/threads/t"}}` while app is at `/` ⇒ `navigateApp("/projects/p/threads/t")`.
  - `reports app navigation to HA` — after a properties message with prefix `/addon`, `onAppLocation("/projects/p")` ⇒ posts `{type:"home-assistant/navigate", path:"/addon/projects/p", options:{replace:true}}`.
  - `does not echo HA's own route back` — properties with path `/x`, then `onAppLocation("/x")` ⇒ no `navigate` posted; then properties `/x` again while app at `/x` ⇒ no `navigateApp`.
  - `applies route received before first render` — properties delivered before `start()` returns / before router path is known ⇒ `navigateApp` still called once.
  - `inactive without base path or parent` — `basePath() === ""` ⇒ nothing posted; `appRouteUrl("/a")` ⇒ `origin + "/a"`.
  - `appRouteUrl uses HA prefix once known` ⇒ `origin + "/addon/a"`.
- [ ] **Step 2:** Run `pnpm --filter @bb/app exec vitest run src/lib/ha-panel-bridge.test.ts` — FAIL.
- [ ] **Step 3:** Implement the bridge (module-level singleton for `haPanelPrefix`) and `HaPanelBridge` (uses `useLocation`/`useNavigate`, calls `onAppLocation` on location change, `navigateApp` = `navigate(path, {replace:true})`); switch `getThreadUrl` and message links to `appRouteUrl`.
- [ ] **Step 4:** Run the test file — PASS; `pnpm --filter @bb/app test` — PASS.
- [ ] **Step 5:** Commit: "app: follow HA's app-panel route and build links into the HA panel".

### Task 5: Ingress smoke (supervisor emulation + fake HA parent)

**Files (on branch `ha`, copied into the checkout by CI):**
- Create: `smoke/ingress-proxy.mjs`, `smoke/fake-ha.html`, `smoke/ingress-smoke.mjs`

**Interfaces:**
- Consumes: a built `packages/bb-app` (Tasks 2-4) or an installed tarball.
- Produces: `node smoke/ingress-smoke.mjs --bb-app <path-to-bb-app.js>` exiting 0 on pass; used by Task 6 CI and by hand.

- [ ] **Step 1:** `ingress-proxy.mjs`: listens on `127.0.0.1:8123`; serves `fake-ha.html` at `/addon` and `/addon/*`; proxies `/api/hassio_ingress/TESTTOKEN/*` (HTTP + WebSocket upgrade) to bb on `127.0.0.1:17681` with the prefix stripped, adding `X-Ingress-Path: /api/hassio_ingress/TESTTOKEN`, `X-Forwarded-Host: <incoming Host>`, `X-Forwarded-Proto: http`, and `Host: 127.0.0.1:17681`.
- [ ] **Step 2:** `fake-ha.html`: an iframe on `/api/hassio_ingress/TESTTOKEN/`, implementing the three message types like `ha-panel-app.ts` (route prefix `/addon`, path = `location.pathname` minus `/addon`; `navigate` ⇒ `history.replaceState` + re-send properties).
- [ ] **Step 3:** `ingress-smoke.mjs` (Playwright Chromium): starts bb (`BB_TRUST_INGRESS_PATH=1`, temp `BB_DATA_DIR`, `SQLITE_TMPDIR`, port 17681) and the proxy, creates a project + idle thread via the bb CLI, then cases:
  - `app renders under prefix` — `#root` non-empty inside the iframe, no failed request outside `/api/hassio_ingress/TESTTOKEN/`.
  - `websocket connects under prefix` — a `ws` to `/api/hassio_ingress/TESTTOKEN/ws` opens.
  - `opening a thread updates HA url` — click the thread ⇒ top URL becomes `/addon/projects/<p>/threads/<t>`.
  - `deep reload lands in thread` — load `/addon/projects/<p>/threads/<t>` fresh ⇒ the iframe shows that thread.
  - `plugin panel loads under prefix` — open a bundled plugin view (e.g. Settings → Plugins) ⇒ no 404 for `plugin-app-assets`.
  - `root mode unchanged` — direct `http://127.0.0.1:17681/` (no proxy) renders and opens the thread.
  - `foreign origin rejected` — POST with `Origin: http://evil.test` through the proxy ⇒ 403.
- [ ] **Step 4:** Run against the local build from Tasks 2-4. Expected: all cases PASS. Fix the patch commits on `ha-dev` (amend the owning commit) for any failure, re-run the owning task's tests.
- [ ] **Step 5:** Commit on `ha`: "smoke: ingress emulation and HA panel protocol checks".

### Task 6: Patch tooling and release workflow

**Files (branch `ha`):**
- Create: `scripts/make-patches.sh`, `scripts/build-release.sh`, `.github/workflows/ha-release.yml`
- Create: `patches/0001-….patch` … (generated)

**Interfaces:**
- `scripts/make-patches.sh <upstream-tag>` — from `ha-dev`, `git format-patch <tag>..ha-dev -o patches/` (clears old files first). Writes `patches/PATCH_REVISION` (integer) only if the series changed; bump it by hand when committing new patches.
- `scripts/build-release.sh <upstream-tag> <workdir>` — clean checkout of the tag in `<workdir>`, `git am -3 patches/*.patch` (fail ⇒ exit 1), copy `smoke/`, `pnpm install --frozen-lockfile`, `pnpm build`, `npm pack` in `packages/bb-app`, run `smoke/ingress-smoke.mjs`; prints the tarball path.
- Workflow: `schedule: cron "17 5 * * *"` + `workflow_dispatch` (input `tag`, optional). Job on `ubuntu-latest`, Node 24, pnpm 9.15.0, Playwright Chromium: resolve newest `desktop-v*` stable tag via `git ls-remote --tags https://github.com/get-bb/bb.git`; release name `v${X.Y.Z}-ha.${PATCH_REVISION}`; exit early if that release exists (`gh release view`); else `scripts/build-release.sh`; `gh release create <name> <tgz> --latest --notes "<upstream tag> + <n> patches"`. `permissions: contents: write`.

- [ ] **Step 1:** Write both scripts; run `scripts/make-patches.sh desktop-v0.50.1`, set `PATCH_REVISION` to `1`, commit on `ha`.
- [ ] **Step 2:** Run `scripts/build-release.sh desktop-v0.50.1 "$TMPDIR/bb-release"` locally. Expected: patches apply, smoke PASS, prints `…/bb-app-0.50.1.tgz`.
- [ ] **Step 3:** Write `ha-release.yml`; validate syntax with `actionlint` if available (else `ruby -ryaml`). Commit on `ha`.

### Task 7 (GATED — Pavel's go-ahead): Publish the fork and first release

- [ ] **Step 1:** Ask Pavel. On yes: `gh repo fork get-bb/bb --clone=false` (account s1mptom), add remote `origin`, push `ha` (and nothing else), `gh repo edit s1mptom/bb --default-branch ha`. In the fork's Actions settings confirm only `ha-release.yml` is listed (upstream workflows live on other branches and do not run).
- [ ] **Step 2:** `gh workflow run ha-release.yml -R s1mptom/bb`, watch it. Expected: release `v0.50.1-ha.1` with `bb-app-0.50.1.tgz`, marked Latest.

### Task 8: Add-on — install the fork build, serve bb on ingress

**Files (`hass-addons/claudecode`):**
- Modify: `Dockerfile` (bb layer; drop `COPY bb-panel.py`), `run.sh` (`ui_mode: bb` block), `maintenance.sh` (`have_bb`/latest), `README.md`, `CHANGELOG.md` (1.7.0 entry rewritten), `translations/{en,es,pt-BR}.yaml`
- Delete: `bb-panel.py`

**Interfaces:**
- Dockerfile layer (busted by `BUILD_VERSION`): resolve `browser_download_url` of the `.tgz` asset of `https://api.github.com/repos/s1mptom/bb/releases/latest`, `npm install --no-fund --no-audit <url>` in `/opt/bb`, same `/usr/local/bin/bb{,-app}` symlinks, write the release tag to `/usr/local/share/bb.release`. Keep `ENV BB_DATA_DIR=/data/bb SQLITE_TMPDIR=/tmp`.
- run.sh bb mode: background first-start project creation (as now), then `exec env BB_TRUST_INGRESS_PATH=1 bb-app --no-in-app-updates --server-bind-host 0.0.0.0 --server-port 7681` from `/homeassistant`.
- maintenance.sh: `report 'bb (fork)' "$(cat /usr/local/share/bb.release)" "<latest release tag of s1mptom/bb>" rebuild`.

- [ ] **Step 1:** Make the edits; `bash -n run.sh maintenance.sh`; YAML check of `config.yaml` and translations; `grep -rn 'bb-panel\|getbb.app\|Sign in to bb' claudecode` ⇒ only an optional bb Connect mention in README.
- [ ] **Step 2: Live pre-push check** (no add-on change on the box): copy the release tarball (Task 7) — or, if Task 7 is still gated, the local `bb-app-0.50.1.tgz` — into the running container, install into `/opt/bb-test`, run it with `BB_TRUST_INGRESS_PATH=1` on port 17681 with `BB_DATA_DIR=/data/bb-test`, and from inside the container `curl -H 'X-Ingress-Path: /api/hassio_ingress/T' http://127.0.0.1:17681/` ⇒ HTML contains `window.__BB_BASE_PATH__="/api/hassio_ingress/T"` and `src="/api/hassio_ingress/T/assets/`. Clean up `/opt/bb-test`, `/data/bb-test`.
- [ ] **Step 3:** Update CHANGELOG 1.7.0 ("bb opens inside the HA panel; the address follows bb"), README `bb` section, translations. Commit locally: "claudecode 1.7.0: bb agent IDE inside the ingress panel, VS Code mode removed".

### Task 9 (GATED — Pavel's go-ahead): Ship the add-on and verify live

- [ ] **Step 1:** Ask Pavel. On yes: push `hass-addons` main; on the box reload the store and update the add-on via the Supervisor API (memory: `hass-addons-claudecode-fork.md` — options POST replaces the whole object; long operations via `setsid nohup`).
- [ ] **Step 2:** Set `ui_mode: bb` (GET options → change key → POST all), restart. Check the add-on log: bb started, project created, no AppArmor errors.
- [ ] **Step 3:** Verify with Playwright against `https://ha.ptlx.uk` (Pavel logs in if needed) and `http://192.168.8.227:8123`: sidebar Claude Code ⇒ bb renders; open a thread ⇒ address bar `/b6f3b3a4_claudecode/projects/…/threads/…`; F5 ⇒ same thread; copied thread link in a new tab ⇒ opens inside HA; a Claude Code thread runs in `/homeassistant`; a bb terminal opens. Record what the Supervisor actually sends as `Host` / `X-Forwarded-*` in the project memory.
- [ ] **Step 4:** Switch `ui_mode` back to `terminal`, restart ⇒ ttyd works; then leave the mode Pavel wants.

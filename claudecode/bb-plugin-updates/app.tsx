import { useCallback, useEffect, useRef, useState } from "react";
import { definePluginApp, useRealtime, useRealtimeConnectionState, useRpc } from "@get-bb/plugin-sdk/app";
import type { UpdateTarget, UpdatesCheck, UpdatesStatus, rpcContract } from "./server";

type Component = UpdatesCheck["components"][number];

const BUTTON = "rounded-md border border-border px-2.5 py-1 text-sm hover:bg-accent disabled:pointer-events-none disabled:opacity-50";
const PRIMARY = "rounded-md bg-primary px-2.5 py-1 text-sm text-primary-foreground hover:opacity-90 disabled:pointer-events-none disabled:opacity-50";

function ago(seconds: number) {
  const minutes = Math.round((Date.now() / 1000 - seconds) / 60);
  return minutes < 1 ? "just now" : minutes < 60 ? `${minutes} min ago` : `${Math.round(minutes / 60)} h ago`;
}

function errorText(error: unknown) {
  return error instanceof Error ? error.message : String(error);
}

function useUpdates() {
  const rpc = useRpc<typeof rpcContract>();
  const [check, setCheck] = useState<UpdatesCheck | null>(null);
  const [checking, setChecking] = useState(false);
  const [status, setStatus] = useState<UpdatesStatus>({ running: false, log: "" });
  const [notice, setNotice] = useState<string | null>(null);

  const loadStatus = useCallback(() => {
    rpc.call("updates_status", {}).then(setStatus, () => {});
  }, [rpc]);

  const loadCheck = useCallback(
    (refresh: boolean) => {
      setChecking(true);
      rpc
        .call("updates_check", { refresh })
        .then(setCheck, (error) => setNotice(`Version check failed: ${errorText(error)}`))
        .finally(() => setChecking(false));
    },
    [rpc],
  );

  const start = useCallback(
    (target: UpdateTarget) => {
      setNotice(null);
      rpc
        .call("updates_run", { target })
        .then(({ reason }) => (reason ? setNotice(reason) : loadStatus()), (error) => setNotice(errorText(error)));
    },
    [rpc, loadStatus],
  );

  useEffect(() => {
    loadStatus();
    loadCheck(false);
  }, [loadStatus, loadCheck]);
  useRealtime("updates-status", loadStatus);
  useEffect(() => {
    if (!status.running) return;
    const timer = setInterval(loadStatus, 1000);
    return () => clearInterval(timer);
  }, [status.running, loadStatus]);
  useRealtime("updates-check", () => loadCheck(false));

  const connection = useRealtimeConnectionState();
  const wasDown = useRef(false);
  useEffect(() => {
    if (connection !== "connected") wasDown.current = true;
    else if (wasDown.current) {
      wasDown.current = false;
      loadStatus();
      loadCheck(false);
    }
  }, [connection, loadStatus, loadCheck]);

  return { check, checking, status, notice, connection, loadCheck, start };
}

function StatusCell({ row, busy, onUpdate }: { row: Component; busy: boolean; onUpdate: () => void }) {
  if (row.status === "outdated" && row.kind === "runtime") {
    return (
      <button type="button" className={BUTTON} disabled={busy} onClick={onUpdate}>
        Update
      </button>
    );
  }
  const text =
    row.status === "outdated"
      ? "Pinned in the add-on image"
      : row.status === "current"
        ? "Up to date"
        : row.status === "unknown"
          ? "Couldn't check"
          : "Not installed";
  return <span className="text-sm text-muted-foreground">{text}</span>;
}

function LogPane({ log, running }: { log: string; running: boolean }) {
  const ref = useRef<HTMLPreElement>(null);
  useEffect(() => {
    if (ref.current) ref.current.scrollTop = ref.current.scrollHeight;
  }, [log]);
  if (!log && !running) return null;
  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-sm font-medium">{running ? "Updating…" : "Last run"}</h2>
      <pre ref={ref} className="max-h-96 overflow-auto rounded-md border border-border bg-muted p-3 font-mono text-xs whitespace-pre-wrap">
        {log || "Starting…"}
      </pre>
    </section>
  );
}

function UpdatesPanel() {
  const { check, checking, status, notice, connection, loadCheck, start } = useUpdates();
  const outdated = check?.components.filter((c) => c.kind === "runtime" && c.status === "outdated") ?? [];
  const busy = status.running || connection !== "connected";

  return (
    <div className="mx-auto flex w-full max-w-3xl flex-col gap-5 p-6">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-lg font-semibold">Add-on updates</h1>
          <p className="text-sm text-muted-foreground">
            {checking ? "Checking versions…" : check ? `Checked ${ago(check.checkedAt)}` : "Not checked yet"}
          </p>
        </div>
        <div className="flex gap-2">
          <button type="button" className={BUTTON} disabled={checking || busy} onClick={() => loadCheck(true)}>
            Check now
          </button>
          <button type="button" className={PRIMARY} disabled={busy || outdated.length === 0} onClick={() => start("all")}>
            {outdated.length > 0 ? `Update all (${outdated.length})` : "Update all"}
          </button>
        </div>
      </header>

      {connection !== "connected" && (
        <p className="rounded-md border border-border bg-muted px-3 py-2 text-sm">Reconnecting — bb is restarting…</p>
      )}
      {notice && <p className="rounded-md border border-border px-3 py-2 text-sm">{notice}</p>}

      {check && (
        <table className="w-full text-sm">
          <thead className="text-left text-muted-foreground">
            <tr className="border-b border-border">
              <th className="py-2 font-normal">Component</th>
              <th className="py-2 font-normal">Installed</th>
              <th className="py-2 font-normal">Latest</th>
              <th className="py-2 text-right font-normal" />
            </tr>
          </thead>
          <tbody>
            {check.components.map((row) => (
              <tr key={row.id} className="border-b border-border">
                <td className="py-2">
                  {row.name}
                  {row.note && <div className="text-xs text-muted-foreground">{row.note}</div>}
                </td>
                <td className="py-2 font-mono text-xs">{row.installed}</td>
                <td className="py-2 font-mono text-xs">{row.latest}</td>
                <td className="py-2 text-right">
                  <StatusCell row={row} busy={busy} onUpdate={() => start(row.id as UpdateTarget)} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      <LogPane log={status.log} running={status.running} />

      <p className="text-xs text-muted-foreground">
        Updates are refused while threads run. Updating bb restarts it; the page reconnects by itself. Node.js and the
        Docker CLI are pinned in the add-on image and only move when an add-on release bumps them.
      </p>
    </div>
  );
}

export default definePluginApp((app) => {
  app.slots.navPanel({ id: "updates", title: "Updates", icon: "Updates", path: "updates", component: UpdatesPanel });
});

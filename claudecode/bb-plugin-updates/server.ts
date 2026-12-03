import { execFile, spawn } from "node:child_process";
import { mkdirSync, openSync, closeSync, watch } from "node:fs";
import { open } from "node:fs/promises";
import { join } from "node:path";
import { promisify } from "node:util";
import { defineRpcContract, type BbPluginApi } from "@get-bb/plugin-sdk";
import { z } from "zod";

const SCRIPT = process.env.CC_UPDATES_SCRIPT ?? "/usr/local/bin/maintenance.sh";
const DIR = process.env.CC_UPDATES_DIR ?? "/data/updates";
const LOG = join(DIR, "run.log");
const LOCK = join(DIR, "lock");
const CHECK_TTL_MS = 10 * 60_000;
const LOG_TAIL_BYTES = 64 * 1024;
const STATUS_CHANGED = "updates-status";
const CHECK_CHANGED = "updates-check";

const run = promisify(execFile);

const component = z.object({
  id: z.string(),
  name: z.string(),
  installed: z.string(),
  latest: z.string(),
  kind: z.enum(["runtime", "image"]),
  status: z.enum(["current", "outdated", "unknown", "not_installed"]),
  note: z.string(),
});
const check = z.object({ checkedAt: z.number(), components: z.array(component) });
export type UpdatesCheck = z.infer<typeof check>;

const status = z.object({ running: z.boolean(), log: z.string() });
export type UpdatesStatus = z.infer<typeof status>;

const target = z.enum(["all", "claude", "python", "memsearch", "playwright", "gh", "ha", "bb"]);
export type UpdateTarget = z.infer<typeof target>;

export const rpcContract = defineRpcContract({
  updates_check: {
    input: z.object({ refresh: z.boolean() }).strict(),
    output: check,
  },
  updates_status: {
    input: z.object({}).strict(),
    output: status,
  },
  updates_run: {
    input: z.object({ target }).strict(),
    output: z.object({ started: z.boolean(), reason: z.string().nullable() }),
  },
});

async function isRunning(): Promise<boolean> {
  try {
    await run("flock", ["-n", LOCK, "true"]);
    return false;
  } catch {
    return true;
  }
}

async function logTail(): Promise<string> {
  const file = await open(LOG, "r").catch(() => null);
  if (!file) return "";
  try {
    const { size } = await file.stat();
    const length = Math.min(size, LOG_TAIL_BYTES);
    const buffer = Buffer.alloc(length);
    await file.read(buffer, 0, length, size - length);
    return buffer.toString("utf8");
  } finally {
    await file.close();
  }
}

export default function plugin(bb: BbPluginApi) {
  mkdirSync(DIR, { recursive: true });

  let cached: UpdatesCheck | null = null;
  let inFlight: Promise<UpdatesCheck> | null = null;

  const runCheck = () => {
    inFlight ??= run(SCRIPT, ["check", "--json"], { timeout: 180_000, maxBuffer: 1024 * 1024 })
      .then(({ stdout }) => {
        cached = check.parse(JSON.parse(stdout));
        bb.realtime.publish(CHECK_CHANGED, null);
        return cached;
      })
      .finally(() => {
        inFlight = null;
      });
    return inFlight;
  };

  let pending: ReturnType<typeof setTimeout> | null = null;
  const statusChanged = () => {
    pending ??= setTimeout(() => {
      pending = null;
      bb.realtime.publish(STATUS_CHANGED, null);
    }, 300);
  };

  bb.rpc.register(rpcContract, {
    async updates_check({ refresh }) {
      if (!refresh && cached && Date.now() - cached.checkedAt * 1000 < CHECK_TTL_MS) return cached;
      return runCheck();
    },
    async updates_status() {
      return { running: await isRunning(), log: await logTail() };
    },
    async updates_run({ target: what }) {
      if (await isRunning()) return { started: false, reason: "An update is already running." };
      const threads = await bb.sdk.threads.listRunning();
      if (threads.length > 0) {
        return {
          started: false,
          reason: `${threads.length} thread${threads.length === 1 ? " is" : "s are"} running. Updates restart bb and swap the tools under them — let them finish first.`,
        };
      }
      const fd = openSync(LOG, "w");
      try {
        const child = spawn(SCRIPT, ["update", what], { detached: true, stdio: ["ignore", fd, fd] });
        child.on("exit", () => {
          cached = null;
          statusChanged();
          runCheck().catch((error) => bb.log.warn(`updates check failed: ${String(error)}`));
        });
        child.unref();
      } finally {
        closeSync(fd);
      }
      statusChanged();
      return { started: true, reason: null };
    },
  });

  try {
    const watcher = watch(DIR, statusChanged);
    bb.onDispose(() => watcher.close());
  } catch (error) {
    bb.log.warn(`updates dir not watched, the page refreshes only on open: ${String(error)}`);
  }
  bb.onDispose(() => {
    if (pending) clearTimeout(pending);
  });
}

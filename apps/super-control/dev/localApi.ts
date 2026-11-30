import { spawn, spawnSync, type ChildProcess } from "node:child_process";
import { createConnection } from "node:net";
import { setTimeout as delay } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import type { Plugin, ProxyOptions } from "vite";

type Options = {
  origin: string;
  command: string;
  args: string[];
  cwd?: string;
  timeoutMs?: number;
  intervalMs?: number;
  log?: (message: string) => void;
};

// Vite owns only the Worker it starts. Existing healthy Workers are reused and
// never stopped by this supervisor. All child launches are local development.
export class LocalSuperApi {
  private child: ChildProcess | undefined;
  private pending: Promise<boolean> | undefined;
  private timer: ReturnType<typeof setInterval> | undefined;
  private closed = false;
  private ready = false;
  private lastError = "";
  private options: Options;

  constructor(options: Options) {
    this.options = options;
  }
  get childPid() {
    return this.child?.pid;
  }
  get error() {
    return this.lastError;
  }
  invalidate() {
    this.ready = false;
  }

  private listening(): Promise<boolean> {
    const url = new URL(this.options.origin);
    return new Promise((resolve) => {
      const socket = createConnection({
        host: url.hostname,
        port: Number(url.port),
      });
      const finish = (result: boolean) => {
        socket.destroy();
        resolve(result);
      };
      socket.setTimeout(500);
      socket.once("connect", () => finish(true));
      socket.once("error", () => finish(false));
      socket.once("timeout", () => finish(false));
    });
  }
  private async probe() {
    try {
      const response = await fetch(this.options.origin + "/api/super/session", {
        signal: AbortSignal.timeout(1200),
      });
      const body = (await response.json()) as {
        email?: unknown;
        error?: unknown;
      };
      return (
        (response.ok && typeof body.email === "string") ||
        (response.status === 401 && typeof body.error === "string")
      );
    } catch {
      return false;
    }
  }
  private launch() {
    if (this.closed || this.child) return;
    this.options.log?.(
      "[Super Control] Starting local API and Control service…",
    );
    const child = spawn(this.options.command, this.options.args, {
      cwd: this.options.cwd,
      windowsHide: true,
      stdio: ["ignore", "pipe", "pipe"],
      env: { ...process.env, WRANGLER_SEND_METRICS: "false" },
    });
    this.child = child;
    child.stdout?.on("data", (data) => process.stdout.write(data));
    child.stderr?.on("data", (data) => process.stderr.write(data));
    child.on("error", (error) => {
      this.lastError = error.message;
      if (this.child === child) {
        this.child = undefined;
        this.ready = false;
      }
    });
    child.on("exit", () => {
      if (this.child === child) {
        this.child = undefined;
        this.ready = false;
      }
      if (!this.closed)
        this.options.log?.(
          "[Super Control] Local API stopped; restarting automatically.",
        );
    });
  }
  async ensureReady(): Promise<boolean> {
    if (this.closed) return false;
    if (this.ready) return true;
    if (this.pending) return this.pending;
    this.pending = this.connect().finally(() => {
      this.pending = undefined;
    });
    return this.pending;
  }
  private async connect() {
    const deadline = Date.now() + (this.options.timeoutMs ?? 25000);
    while (!this.closed && Date.now() < deadline) {
      if (await this.probe()) {
        if (this.closed) return false;
        this.ready = true;
        this.lastError = "";
        return true;
      }
      if (!this.child) {
        if (await this.listening()) {
          this.lastError =
            "Port " +
            new URL(this.options.origin).port +
            " is occupied by a different or unresponsive server.";
          this.options.log?.("[Super Control] " + this.lastError);
          return false;
        }
        if (this.closed) return false;
        this.launch();
      }
      await delay(250);
    }
    this.lastError =
      "Super Control API did not become ready. Check the Worker output above.";
    return false;
  }
  start() {
    if (this.closed || this.timer) return;
    void this.ensureReady();
    this.timer = setInterval(async () => {
      if (this.closed || this.pending) return;
      if (this.ready && (await this.listening())) return;
      this.ready = false;
      void this.ensureReady();
    }, this.options.intervalMs ?? 2000);
    this.timer.unref();
  }
  stop() {
    if (this.closed) return;
    this.closed = true;
    this.ready = false;
    if (this.timer) clearInterval(this.timer);
    const child = this.child;
    this.child = undefined;
    if (!child?.pid) return;
    // Windows signals kill only the wrapper. Kill its owned process tree so a
    // stopped/restarted Vite server cannot leave orphaned Wrangler listeners.
    if (process.platform === "win32") {
      spawnSync("taskkill", ["/PID", String(child.pid), "/T", "/F"], {
        windowsHide: true,
        stdio: "ignore",
      });
    } else {
      child.kill("SIGTERM");
    }
  }
}

export function superControlLocalApi() {
  const root = fileURLToPath(new URL("../../../", import.meta.url));
  const manager = new LocalSuperApi({
    origin: "http://127.0.0.1:8788",
    command: process.execPath,
    args: [
      fileURLToPath(
        new URL("../../../scripts/dev-worker.mjs", import.meta.url),
      ),
      "super",
    ],
    cwd: root,
    log: (message) => console.info(message),
  });
  const unavailable = {
    error:
      "The local Super Control API is starting or restarting. Please try again in a moment.",
    code: "LOCAL_SUPER_API_UNAVAILABLE",
  };
  const plugin: Plugin = {
    name: "super-control-local-api",
    apply: "serve",
    configureServer(server) {
      manager.start();
      server.middlewares.use(async (req, res, next) => {
        if (!req.url?.startsWith("/api/super/")) return next();
        if (await manager.ensureReady()) return next();
        if (res.writableEnded || res.destroyed) return;
        res.writeHead(503, {
          "content-type": "application/json",
          "retry-after": "2",
          "cache-control": "no-store",
        });
        res.end(JSON.stringify(unavailable));
      });
      server.httpServer?.once("close", () => manager.stop());
    },
    closeBundle() {
      manager.stop();
    },
  };
  const configureProxy: NonNullable<ProxyOptions["configure"]> = (proxy) => {
    // Vite runs configure before registering its own proxy error handler.
    proxy.on("error", (_error, _request, response) => {
      manager.invalidate();
      if (
        "writeHead" in response &&
        !response.headersSent &&
        !response.writableEnded
      ) {
        response.writeHead(503, {
          "content-type": "application/json",
          "retry-after": "2",
          "cache-control": "no-store",
        });
        response.end(JSON.stringify(unavailable));
      }
    });
  };
  return { plugin, configureProxy };
}

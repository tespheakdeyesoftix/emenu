import { spawn } from "node:child_process";
import { mkdirSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = dirname(dirname(fileURLToPath(import.meta.url)));
const role = process.argv[2];
if (role !== "control" && role !== "super") {
  console.error("Choose a local worker: control or super.");
  process.exit(1);
}

// Keep registry discovery consistent. Super Control also runs an auxiliary
// Control Worker in the same runtime so its RPC does not depend on Windows
// cross-process debug-port connectivity. Both use the existing Control D1 store.
const registry = join(root, ".wrangler", "dev-registry");
mkdirSync(registry, { recursive: true });
const args =
  role === "control"
    ? [
        "dev",
        "worker/index.ts",
        "--ip",
        "127.0.0.1",
        "--port",
        "8787",
        "--persist-to",
        ".wrangler/state",
        "--inspector-port",
        "9230",
      ]
    : [
        "dev",
        "--config",
        join(root, "apps", "super-control", "wrangler.toml"),
        "--config",
        join(root, "apps", "control", "wrangler.toml"),
        "--ip",
        "127.0.0.1",
        "--port",
        "8788",
        "--inspector-port",
        "9231",
        "--persist-to",
        join(root, "apps", "control", ".wrangler", "state"),
      ];
const child = spawn(
  process.execPath,
  [
    join(root, "node_modules", "wrangler", "bin", "wrangler.js"),
    ...args,
    ...process.argv.slice(3),
  ],
  {
    cwd: join(root, "apps", role === "control" ? "control" : "super-control"),
    env: { ...process.env, WRANGLER_REGISTRY_PATH: registry },
    stdio: "inherit",
    windowsHide: true,
  },
);
child.on("error", (error) => {
  console.error("Could not start the local worker:", error.message);
  process.exitCode = 1;
});
child.on("exit", (code) => {
  process.exitCode = code ?? 1;
});
for (const signal of ["SIGINT", "SIGTERM"])
  process.on(signal, () => child.kill(signal));

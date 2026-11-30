import assert from "node:assert/strict";
import { createServer } from "node:http";
import { createServer as createTcpServer } from "node:net";
import { once } from "node:events";
import { fileURLToPath } from "node:url";
import { setTimeout as delay } from "node:timers/promises";
import { test } from "node:test";
import { LocalSuperApi } from "../apps/super-control/dev/localApi.ts";
const fixture = fileURLToPath(
  new URL("./fixtures/super-local-api.mjs", import.meta.url),
);
async function unusedPort() {
  const server = createTcpServer();
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  const port = server.address().port;
  await new Promise((resolve) => server.close(resolve));
  return port;
}
const supervisor = (port) =>
  new LocalSuperApi({
    origin: `http://127.0.0.1:${port}`,
    command: process.execPath,
    args: [fixture, String(port)],
    intervalMs: 60,
    timeoutMs: 6000,
  });
async function until(check) {
  const deadline = Date.now() + 6000;
  while (Date.now() < deadline) {
    if (await check()) return;
    await delay(60);
  }
  throw Error("Timed out waiting for API lifecycle");
}
async function listening(port) {
  try {
    const response = await fetch(`http://127.0.0.1:${port}/api/super/session`, {
      signal: AbortSignal.timeout(300),
    });
    return response.status === 200;
  } catch {
    return false;
  }
}
test("cold startup starts one local API and queued requests share startup", async () => {
  const port = await unusedPort(),
    api = supervisor(port);
  try {
    assert.deepEqual(
      await Promise.all([
        api.ensureReady(),
        api.ensureReady(),
        api.ensureReady(),
      ]),
      [true, true, true],
    );
    assert.ok(api.childPid);
    const result = await fetch(`http://127.0.0.1:${port}/api/super/businesses`);
    assert.equal((await result.json()).total, 1);
  } finally {
    api.stop();
    await until(async () => !(await listening(port)));
  }
});
test("unexpected worker exit recovers automatically without restarting the frontend", async () => {
  const port = await unusedPort(),
    api = supervisor(port);
  try {
    api.start();
    assert.equal(await api.ensureReady(), true);
    const first = api.childPid;
    process.kill(first, "SIGKILL");
    await until(() => api.childPid !== undefined && api.childPid !== first);
    assert.equal(await api.ensureReady(), true);
    assert.equal(await listening(port), true);
  } finally {
    api.stop();
    await until(async () => !(await listening(port)));
  }
});
test("an existing healthy API is reused and not stopped with the frontend", async () => {
  const port = await unusedPort();
  const external = createServer((_request, response) => {
    response.setHeader("content-type", "application/json");
    response.end(JSON.stringify({ email: "external@example.test" }));
  });
  external.listen(port, "127.0.0.1");
  await once(external, "listening");
  const api = supervisor(port);
  try {
    assert.equal(await api.ensureReady(), true);
    assert.equal(api.childPid, undefined);
    api.stop();
    assert.equal(await listening(port), true);
  } finally {
    api.stop();
    await new Promise((resolve) => external.close(resolve));
  }
});
test("an occupied unrelated port is reported without starting or killing processes", async () => {
  const port = await unusedPort();
  const external = createServer((_request, response) =>
    response.end("Different app"),
  );
  external.listen(port, "127.0.0.1");
  await once(external, "listening");
  const api = supervisor(port);
  try {
    assert.equal(await api.ensureReady(), false);
    assert.equal(api.childPid, undefined);
    assert.match(api.error, /occupied/);
    api.stop();
    assert.equal((await fetch(`http://127.0.0.1:${port}`)).status, 200);
  } finally {
    api.stop();
    await new Promise((resolve) => external.close(resolve));
  }
});
test("stopping during startup leaves no worker behind and cannot restart", async () => {
  const port = await unusedPort(),
    api = supervisor(port);
  const pending = api.ensureReady();
  api.stop();
  assert.equal(await pending, false);
  assert.equal(api.childPid, undefined);
  await delay(150);
  assert.equal(await listening(port), false);
  assert.equal(await api.ensureReady(), false);
});

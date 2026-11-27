# Local Control and Super Control workers

Run these commands from the repository root in separate terminals:

- `npm run dev:api` — Control API on port 8787, preserving `apps/control/.wrangler/state`.
- `npm run dev:super-worker` — Super Control API on port 8788.
- `npm run dev:super` — Super Control UI on port 5176.

The two worker commands use `scripts/dev-worker.mjs` and the same repository-local registry at `.wrangler/dev-registry`. Restart them with these commands so Super Control can discover the Control service binding. Avoid mixing a manually launched worker with a different `WRANGLER_REGISTRY_PATH`.

If Super Control reports `CONTROL_API_UNAVAILABLE`, ensure both API commands are running, then retry. A worker restart preserves the local database; no database reset or migration is required to reconnect the workers.

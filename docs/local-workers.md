# Local Control and Super Control workers

Run `npm run dev:super` from the repository root, then open `http://localhost:5176`.

The Super Control frontend automatically starts its API on port 8788. It runs a service-bound Control Worker in the same runtime, using `apps/control/.wrangler/state`, so the existing local database is preserved. The frontend monitors the backend and restarts it if it exits. Initial API requests wait for startup; recovery failures return a clear JSON error instead of a blank proxy error.

Run `npm run dev:api` separately when using Control, eMenu, POS, or other apps that need the API on port 8787. Super Control does not require that separate process. Both entry points use the existing Control D1 state directory.

`npm run dev:super-worker` remains available for running only the Super Control API. If that API is already healthy, the frontend reuses it. Closing the frontend stops only the backend it started; it does not stop a separately launched backend.

A normal frontend restart cleans up its owned Worker process tree. A stopped API recovers without resetting the database or applying migrations. To verify the process lifecycle independently, run `npm run test:super-local`.

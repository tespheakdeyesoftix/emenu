import { createServer } from "node:http";
const server = createServer((request, response) => {
  response.setHeader("content-type", "application/json");
  if (request.url === "/api/super/session")
    return response.end(JSON.stringify({ email: "local-super@example.test" }));
  response.end(
    JSON.stringify({ items: [{ id: "fixture-business" }], total: 1 }),
  );
});
server.listen(Number(process.argv[2]), "127.0.0.1");
process.on("SIGTERM", () => server.close(() => process.exit(0)));

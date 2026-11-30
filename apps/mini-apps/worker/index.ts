interface Env {
  ASSETS: Fetcher;
  CONTROL_API: Fetcher;
}
export default {
  async fetch(request: Request, env: Env) {
    const path = new URL(request.url).pathname;
    const response = path.startsWith("/api/mini-apps/")
      ? await env.CONTROL_API.fetch(request)
      : path.startsWith("/api/")
        ? new Response("Not found", { status: 404 })
        : await env.ASSETS.fetch(request);
    const result = new Response(response.body, response);
    result.headers.set("cache-control", "no-store");
    result.headers.set("referrer-policy", "no-referrer");
    result.headers.set("x-content-type-options", "nosniff");
    result.headers.set(
      "content-security-policy",
      "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; connect-src 'self'; frame-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'",
    );
    return result;
  },
};

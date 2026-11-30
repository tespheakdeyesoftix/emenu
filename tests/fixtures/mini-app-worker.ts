import worker from "../../apps/control/worker/index";
import { manageMiniApps } from "../../apps/control/worker/miniApps";
export default {
  async fetch(request: Request, env: any, ctx: ExecutionContext) {
    if (new URL(request.url).pathname === "/test/mini-admin") {
      const body: any = await request.json();
      const result = await manageMiniApps(
        env.DB,
        "super@example.test",
        body.method,
        body.id ?? null,
        body.business ?? null,
        body.branch ?? null,
        body.input ?? {},
        body.allowLocal ?? true,
        env.MINI_APP_ALLOWED_ORIGINS,
      );
      return Response.json(result);
    }
    return worker.fetch(request, env, ctx);
  },
};

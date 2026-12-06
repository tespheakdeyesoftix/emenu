import { authenticatePosSessionHash, activeProfile } from './posApi';
import { requirePosPlan, type PosContext } from './posApiCore';
import { readPosFeatureSetting } from "../../../shared/posFeatureSetting";
import { DurableObject } from "cloudflare:workers";
import type { Env } from "./index";
import { posResponse, withPosIdentity } from "./posSync";

type SubmittedOrderEvent = {
  type: "order.submitted";
  order: {
    id: string;
    order_number: string;
    table_id: string;
    branch_id: string;
    posting_date: string;
    submitted_at: string | null;
    total_quantity: number;
    total_amount: number;
    currency: string;
  };
};

const isUpgrade = (request: Request) =>
  request.headers.get("upgrade")?.toLowerCase() === "websocket";

export function connectPosOrderEvents(request: Request, env: Env) {
  if (request.method !== "GET")
    return posResponse({ error: "Method not allowed" }, 405, { allow: "GET" });
  if (!isUpgrade(request))
    return posResponse({ error: "WebSocket upgrade required" }, 426, {
      upgrade: "websocket",
    });

  return withPosIdentity(request, env, async ({ businessId }, tokenHash) => {
    if (!env.ORDER_EVENTS)
      return posResponse({ error: "Order events are unavailable" }, 503);
    const headers = new Headers(request.headers);
    headers.delete("authorization");
    headers.delete("x-order-events-session");
    headers.delete("x-order-events-branch");
    headers.set("x-order-events-key-hash", tokenHash);
    return env.ORDER_EVENTS.getByName(businessId).fetch(
      new Request(request, { headers }),
    );
  });
}

export function connectNativePosOrderEvents(request: Request, env: Env, context: PosContext) {
  if (request.method !== 'GET') return posResponse({ error: 'Method not allowed' }, 405);
  if (!isUpgrade(request)) return posResponse({ error: 'WebSocket upgrade required' }, 426);
  if (!env.ORDER_EVENTS) return posResponse({ error: 'Order events are unavailable' }, 503);
  const headers = new Headers(request.headers);
  headers.delete('authorization');
  headers.delete('x-order-events-key-hash');
  headers.set('x-order-events-session', context.identity.token_hash);
  headers.set('x-order-events-branch', context.profile.branch_id);
  return env.ORDER_EVENTS.getByName(context.identity.business_id).fetch(new Request(request, { headers }));
}

export class OrderEvents extends DurableObject<Env> {
  fetch(request: Request) {
    const tokenHash = request.headers.get("x-order-events-key-hash");
    const sessionHash = request.headers.get('x-order-events-session');
    const branchId = request.headers.get('x-order-events-branch');
    if (!isUpgrade(request) || !(tokenHash || (sessionHash && branchId)))
      return new Response(null, { status: 400 });

    const pair = new WebSocketPair();
    this.ctx.acceptWebSocket(pair[1], tokenHash ? [tokenHash] : []);
    if (sessionHash && branchId) pair[1].serializeAttachment({ sessionHash, branchId });
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async broadcast(businessId: string, event: SubmittedOrderEvent | { type: "exchange_rate.changed" } | { type: "sale.changed"; branch_id: string; profile_id: string }) {
    const sockets = this.ctx.getWebSockets();
    if (!sockets.length) return;

    // Recheck the key before publishing to sockets that may have been idle.
    const tokenHash = await this.env.DB.prepare(
      `SELECT i.token_hash FROM pos_integrations i JOIN businesses b ON b.id=i.business_id
       WHERE i.business_id=? AND b.is_active=1`,
    )
      .bind(businessId)
      .first<string>("token_hash");
    const message = JSON.stringify(event);
    for (const socket of sockets) {
      try {
        const native = socket.deserializeAttachment() as { sessionHash: string; branchId: string } | null;
        if (native) {
          const identity = await authenticatePosSessionHash(this.env.DB, native.sessionHash);
          requirePosPlan(identity.pos_enabled);
          const profile = await activeProfile(this.env.DB, identity);
          if (identity.business_id !== businessId || profile.branch_id !== native.branchId) {
            socket.close(4401, 'POS session scope changed');
          } else if (event.type === "exchange_rate.changed" ||
            (event.type === "sale.changed"
              ? native.branchId === event.branch_id && profile.id === event.profile_id
              : native.branchId === event.order.branch_id && readPosFeatureSetting(profile.pos_feature_setting).online_order)) {
            socket.send(message);
          }
          continue;
        }
        if (event.type !== "order.submitted") continue;
        if (tokenHash && this.ctx.getTags(socket).includes(tokenHash))
          socket.send(message);
        else socket.close(4401, "POS key is no longer valid");
      } catch {
        // Session expiry, device revocation, and removed profile grants require reauthentication.
        try { socket.close(4401, 'POS session is no longer valid'); } catch { /* Disconnected. */ }
      }
    }
  }

  webSocketClose(socket: WebSocket, code: number, reason: string) {
    // Complete the close handshake on runtimes predating automatic replies.
    if (code >= 1000 && code < 5000 && ![1004, 1005, 1006, 1015].includes(code)) {
      socket.close(code, reason);
    } else socket.close();
  }
}

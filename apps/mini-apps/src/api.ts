import { ref } from "vue";
export type Session = {
  appKey: string;
  adapter: "bookings" | "dashboard";
  businessId: string;
  branchId: string;
  branchName: string;
  displayName: string;
  timezone: string;
  currency: string;
  canManage: boolean;
  expiresAt: number;
};
declare global {
  interface Window {
    flutter_inappwebview?: {
      callHandler(name: string, ...args: unknown[]): Promise<unknown>;
    };
  }
}
export const session = ref<Session | null>(null);
let appKey = "",
  renewing: Promise<void> | null = null;
async function bridge() {
  if (!window.flutter_inappwebview)
    await new Promise<void>((resolve, reject) => {
      const ready = () => {
        clearTimeout(timer);
        resolve();
      };
      const timer = setTimeout(() => {
        window.removeEventListener("flutterInAppWebViewPlatformReady", ready);
        reject(new Error("Open this app from the Apps screen in POS."));
      }, 5000);
      window.addEventListener("flutterInAppWebViewPlatformReady", ready, {
        once: true,
      });
    });
  if (!window.flutter_inappwebview) throw Error("Open this app from POS.");
  return window.flutter_inappwebview;
}
export async function authenticate() {
  if (renewing) return renewing;
  renewing = (async () => {
    const host = await bridge();
    const launch = (await host.callHandler("miniAppReady")) as {
      code?: string;
      appKey?: string;
    };
    if (
      !launch?.code ||
      !launch.appKey ||
      !/^[a-z][a-z0-9-]{1,49}$/.test(launch.appKey)
    )
      throw Error("POS could not authorize this app.");
    appKey = launch.appKey;
    const result = await fetch(`/api/mini-apps/${appKey}/bootstrap`, {
      method: "POST",
      credentials: "same-origin",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ code: launch.code }),
    });
    const body = await result.json();
    if (!result.ok) throw Error(body.error || "Sign-in failed");
    session.value = await api<Session>("/session", {}, false);
  })().finally(() => {
    renewing = null;
  });
  return renewing;
}
export async function api<T>(
  path: string,
  init: RequestInit = {},
  retry = true,
): Promise<T> {
  const response = await fetch(`/api/mini-apps/${appKey}${path}`, {
    ...init,
    credentials: "same-origin",
    cache: "no-store",
    headers: {
      ...(init.body ? { "content-type": "application/json" } : {}),
      ...init.headers,
    },
  });
  if (response.status === 401 && retry) {
    await authenticate();
    return api<T>(path, init, false);
  }
  const body = await response.json();
  if (!response.ok) throw Error(body.error || "Request failed");
  return body as T;
}
export async function close() {
  try {
    await api("/session", { method: "DELETE" }, false);
  } finally {
    session.value = null;
    await window.flutter_inappwebview?.callHandler("miniAppClose");
  }
}
export function localDate() {
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: session.value?.timezone || "UTC",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(new Date());
}

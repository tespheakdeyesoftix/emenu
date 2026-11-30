export function adminSession(adminUrl: string, action: "read" | "clear" = "read", token = "") {
  return new Promise<string>((resolve) => {
    const url = new URL("auth-session.html", adminUrl.replace(/\/$/, "") + "/");
    const id = crypto.randomUUID();
    const frame = document.createElement("iframe");
    frame.hidden = true;
    frame.tabIndex = -1;
    frame.title = "eMenu session";
    frame.referrerPolicy = "no-referrer";
    let settled = false;
    const finish = (value = "") => {
      if (settled) return;
      settled = true;
      window.clearTimeout(timeout);
      window.removeEventListener("message", receive);
      frame.remove();
      resolve(value);
    };
    const receive = (event: MessageEvent) => {
      if (event.origin !== url.origin || event.source !== frame.contentWindow ||
        event.data?.type !== "emenu-session-response" || event.data.id !== id) return;
      finish(typeof event.data.token === "string" ? event.data.token : "");
    };
    const timeout = window.setTimeout(() => finish(), 5000);
    window.addEventListener("message", receive);
    frame.onload = () => frame.contentWindow?.postMessage({
      type: "emenu-session-request", id, action, token,
    }, url.origin);
    frame.onerror = () => finish();
    frame.src = url.href;
    document.body.append(frame);
  });
}

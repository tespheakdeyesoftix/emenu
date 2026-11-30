const siteUrl = import.meta.env.VITE_SITE_URL ||
  (import.meta.env.DEV ? "http://localhost:5175" : "https://angkor-emenu.pages.dev");
const allowedOrigins = new Set([new URL(siteUrl).origin]);
if (import.meta.env.DEV) {
  allowedOrigins.add("http://localhost:5175");
  allowedOrigins.add("http://127.0.0.1:5175");
}
window.addEventListener("message", (event: MessageEvent) => {
  if (window.parent === window || event.source !== window.parent || !allowedOrigins.has(event.origin)) return;
  const message = event.data;
  if (!message || message.type !== "emenu-session-request" ||
    typeof message.id !== "string" || message.id.length > 100 ||
    (message.action !== "read" && message.action !== "clear")) return;
  let token = "";
  try {
    token = localStorage.getItem("mf_token") || "";
    if (message.action === "clear") {
      if (token && token === message.token) localStorage.removeItem("mf_token");
      token = "";
    }
  } catch {
    // Browsers may restrict storage in embedded pages.
  }
  window.parent.postMessage({ type: "emenu-session-response", id: message.id, token }, event.origin);
});

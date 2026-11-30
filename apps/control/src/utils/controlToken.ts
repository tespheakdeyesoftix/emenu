// WebView setup sessions belong only to the current tab on a shared register.
export function controlTokenStorage() {
  return sessionStorage.getItem("pos_setup_view") === "1" ? sessionStorage : localStorage;
}

export async function acceptSetupCode(code: string, fromSettings = false) {
  sessionStorage.setItem("pos_setup_view", "1");
  sessionStorage.removeItem("mf_token");
  if (!/^[a-f0-9]{64}$/.test(code)) return;
  const api = import.meta.env.VITE_API_BASE_URL || "http://localhost:8787";
  const response = await fetch(`${api}/api/auth/${fromSettings ? "pos-control" : "pos-setup"}`, {
    method: "POST", credentials: "omit", cache: "no-store", redirect: "error",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ code }),
  });
  if (response.ok) {
    const { token } = await response.json();
    if (typeof token === "string" && /^[a-f0-9]{64}$/.test(token))
      sessionStorage.setItem("mf_token", token);
  }
}

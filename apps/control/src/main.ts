import { createApp } from "vue";
import { createPinia } from "pinia";
import App from "./App.vue";
import router from "./router";
import { i18n } from "./i18n";
import "./style.css";

import { acceptSetupCode } from "./utils/controlToken";

async function start() {
  const fragment = new URLSearchParams(location.hash.slice(1));
  const fromSettings = fragment.has("pos_control");
  if (fromSettings || (location.pathname === "/selling/pos-profiles" && fragment.has("pos_setup"))) {
    router.options.history.replace(location.pathname);
    const code = sessionStorage.getItem("pos_setup_code");
    sessionStorage.removeItem("pos_setup_code");
    try { await acceptSetupCode(code ?? "", fromSettings); }
    catch { /* The setup flow can return to the regular admin sign-in. */ }
    if (fromSettings && !sessionStorage.getItem("mf_token")) {
      document.body.textContent = "Admin Control could not verify your POS session. Close this screen and reopen it from Settings.";
      return;
    }
  }
  const handoff = fragment.get("auth");
  if (!fromSettings && !fragment.has("pos_setup") && handoff && /^[a-f0-9]{64}$/i.test(handoff)) {
    sessionStorage.removeItem("pos_setup_view");
    localStorage.setItem("mf_token", handoff);
    router.options.history.replace(`${location.pathname}${location.search}`);
  }
  createApp(App).use(createPinia()).use(router).use(i18n).mount("#app");
}
void start();

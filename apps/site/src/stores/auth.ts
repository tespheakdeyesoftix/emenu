import { defineStore } from "pinia";
import type { PlanOffer } from "../../../../shared/subscriptionPlans";
import { AUTH_VERSION, createPasswordProof } from "../utils/passwordProof";
import { isAccountIdentifier, normalizeAccountIdentifier } from "../../../../shared/accountIdentifier";
import { adminSession } from "../utils/adminSession";
const API = import.meta.env.VITE_API_BASE_URL || "http://localhost:8787";
const ADMIN = import.meta.env.VITE_ADMIN_URL || "http://localhost:5173";
type SessionUser = { id: string; email: string; displayName: string };
let sessionVersion = 0;
function storedToken() {
  try { return localStorage.getItem("mf_token") || ""; } catch { return ""; }
}
function persistToken(token: string) {
  try {
    if (token) localStorage.setItem("mf_token", token);
    else localStorage.removeItem("mf_token");
  } catch {
    // Keep the current session usable when browser storage is unavailable.
  }
}
export const useAuthStore = defineStore("auth", {
  state: () => ({
    modal: "" as "" | "register" | "login",
    user: null as SessionUser | null,
    token: "",
    sessionLoading: true,
    checkingSession: false,
    logoutLoading: false,
    sessionError: "",
    loading: false,
    error: "",
    plans: [] as PlanOffer[],
    plansLoading: false,
    plansError: "",
    selectedPriceId: "",
  }),
  getters: {
    adminUrl: () => ADMIN,
    selectedPlan: (state) => state.plans.find(plan => plan.priceId === state.selectedPriceId),
  },
  actions: {
    open(type: "register" | "login", priceId = "") {
      if (this.user) {
        this.goToAdmin();
        return;
      }
      this.modal = type;
      this.error = "";
      this.selectedPriceId = priceId;
      if (type === "register") void this.loadPlans();
    },
    close() {
      this.modal = "";
      this.error = "";
    },
    async refreshSession() {
      if (this.checkingSession || this.logoutLoading) return;
      this.checkingSession = true;
      const version = ++sessionVersion;
      try {
        const adminToken = await adminSession(ADMIN);
        if (version !== sessionVersion) return;
        const token = adminToken || this.token || storedToken();
        const response = await fetch(`${API}/api/auth/session`, {
          credentials: "include",
          headers: token ? { authorization: `Bearer ${token}` } : {},
          signal: AbortSignal.timeout(8000),
        });
        if (version !== sessionVersion) return;
        if (response.status === 401) {
          this.user = null;
          this.token = "";
          persistToken("");
          return;
        }
        if (!response.ok) return;
        const { user } = await response.json() as { user: SessionUser };
        if (version !== sessionVersion) return;
        this.user = user;
        this.token = token;
        persistToken(token);
        this.close();
      } catch {
        // Retry when the user returns to this page.
      } finally {
        this.checkingSession = false;
        this.sessionLoading = false;
      }
    },
    goToAdmin() {
      const token = this.token || storedToken();
      const url = new URL(ADMIN);
      if (token) url.hash = "auth=" + encodeURIComponent(token);
      location.href = url.href;
    },
    async logout() {
      if (this.logoutLoading) return;
      ++sessionVersion;
      this.logoutLoading = true;
      this.sessionError = "";
      const token = this.token || storedToken();
      try {
        const response = await fetch(`${API}/api/auth/logout`, {
          method: "POST",
          credentials: "include",
          headers: token ? { authorization: `Bearer ${token}` } : {},
          signal: AbortSignal.timeout(8000),
        });
        if (!response.ok && response.status !== 401) throw new Error();
        await adminSession(ADMIN, "clear", token);
        persistToken("");
        this.user = null;
        this.token = "";
        this.close();
      } catch {
        this.sessionError = "មិនអាចចាកចេញបានទេ។ សូមព្យាយាមម្ដងទៀត។";
      } finally {
        this.logoutLoading = false;
      }
    },
    async loadPlans() {
      if (this.plansLoading) return;
      this.plansLoading = true;
      this.plansError = "";
      try {
        const response = await fetch(`${API}/api/public/subscription-plans`, { cache: "no-store" });
        if (!response.ok) throw new Error();
        this.plans = (await response.json() as { plans: PlanOffer[] }).plans;
        if (!this.selectedPlan) this.selectedPriceId = "";
      } catch {
        this.plans = [];
        this.selectedPriceId = "";
        this.plansError = "មិនអាចផ្ទុកគម្រោងបានទេ។";
      } finally {
        this.plansLoading = false;
      }
    },
    async register(payload: Record<string, string>) {
      const plan = this.selectedPlan;
      if (!plan || this.plansLoading || this.loading) return;
      ++sessionVersion;
      this.loading = true;
      this.error = "";
      try {
        if (payload.password !== payload.confirmPassword)
          throw new Error("ពាក្យសម្ងាត់ទាំងពីរមិនត្រូវគ្នា។");
        const identifier = normalizeAccountIdentifier(payload.email);
        if (!isAccountIdentifier(identifier))
          throw new Error("សូមបញ្ចូលអ៊ីមែល ឬលេខទូរសព្ទដែលត្រឹមត្រូវ។");
        const passwordProof = await createPasswordProof(
          identifier,
          payload.password,
        );
        const {
          password: _password,
          confirmPassword: _confirmPassword,
          ...profile
        } = payload;
        const r = await fetch(`${API}/api/auth/register`, {
          method: "POST",
          headers: { "content-type": "application/json" },
          credentials: "include",
          body: JSON.stringify({
            ...profile,
            email: identifier,
            passwordProof,
            authVersion: AUTH_VERSION,
            planId: plan.id,
            priceId: plan.priceId,
          }),
        });
        const data = await r.json();
        if (!r.ok && data.code) {
          if (data.code === "PLAN_UNAVAILABLE") {
            this.selectedPriceId = "";
            await this.loadPlans();
            throw new Error("គម្រោង ឬតម្លៃបានផ្លាស់ប្តូរ។ សូមជ្រើសរើសគម្រោងម្តងទៀត។");
          }
          const messages: Record<string, string> = {
            INVALID_MENU_SLUG:
              "ឈ្មោះតំណម៉ឺនុយត្រូវមានពី ៣ ដល់ ៤៨ តួ និងប្រើតែអក្សរអង់គ្លេសតូច លេខ ឬសញ្ញា -។",
            MENU_SLUG_IN_USE:
              "ឈ្មោះតំណម៉ឺនុយនេះមានអ្នកប្រើរួចហើយ។ សូមជ្រើសរើសឈ្មោះផ្សេង។",
            PHONE_IN_USE:
              "លេខទូរសព្ទនេះមានគណនីរួចហើយ។ សូមចូលគណនី ឬប្រើលេខផ្សេង។",
            EMAIL_IN_USE:
              "អ៊ីមែលនេះមានគណនីរួចហើយ។ សូមចូលគណនី ឬប្រើអ៊ីមែលផ្សេង។",
            REGISTRATION_CONFLICT:
              "អ៊ីមែល លេខទូរសព្ទ ឬឈ្មោះតំណម៉ឺនុយនេះមានអ្នកប្រើរួចហើយ។",
          };
          throw new Error(
            messages[String(data.code)] ||
              "មិនអាចបង្កើតគណនីបានទេ។ សូមពិនិត្យព័ត៌មាន ហើយសាកល្បងម្ដងទៀត។",
          );
        }
        if (!r.ok)
          throw new Error(
            "មិនអាចបង្កើតគណនីបានទេ។ សូមពិនិត្យព័ត៌មាន ហើយសាកល្បងម្ដងទៀត។",
          );
        this.token = data.token;
        this.user = data.user;
        persistToken(data.token);
        this.goToAdmin();
      } catch (e) {
        this.error = e instanceof Error ? e.message : "មិនអាចបង្កើតគណនីបានទេ។";
      } finally {
        this.loading = false;
      }
    },
    async login(payload: Record<string, string>) {
      ++sessionVersion;
      this.loading = true;
      this.error = "";
      try {
        const identifier = normalizeAccountIdentifier(payload.email);
        if (!isAccountIdentifier(identifier))
          throw new Error("សូមបញ្ចូលអ៊ីមែល ឬលេខទូរសព្ទដែលត្រឹមត្រូវ។");
        const passwordProof = await createPasswordProof(
          identifier,
          payload.password,
        );
        const r = await fetch(`${API}/api/auth/login`, {
          method: "POST",
          headers: { "content-type": "application/json" },
          credentials: "include",
          body: JSON.stringify({
            email: identifier,
            passwordProof,
            authVersion: AUTH_VERSION,
          }),
        });
        const data = await r.json();
        if (!r.ok) throw new Error("អ៊ីមែល លេខទូរសព្ទ ឬពាក្យសម្ងាត់មិនត្រឹមត្រូវ។");
        this.token = data.token;
        this.user = data.user;
        persistToken(data.token);
        this.goToAdmin();
      } catch (e) {
        this.error = e instanceof Error ? e.message : "មិនអាចចូលគណនីបានទេ។";
      } finally {
        this.loading = false;
      }
    },
  },
});

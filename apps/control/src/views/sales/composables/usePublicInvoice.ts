import { onMounted, onScopeDispose, ref } from "vue";
import { useRoute } from "vue-router";
import type { InvoiceSnapshot } from "../invoiceDocument";
export function usePublicInvoice() {
  const route = useRoute(),
    snapshot = ref<InvoiceSnapshot | null>(null),
    loading = ref(true),
    error = ref(false);
  let controller: AbortController | undefined;
  async function load() {
    controller?.abort();
    const request = new AbortController();
    controller = request;
    loading.value = true;
    error.value = false;
    try {
      const token = String(route.params.token || "");
      if (!/^[a-f0-9]{64}$/.test(token)) throw Error("Unavailable");
      const base = import.meta.env.VITE_API_BASE_URL || "http://localhost:8787";
      const response = await fetch(base + "/api/public/invoices/" + token, {
        signal: request.signal,
        credentials: "omit",
        referrerPolicy: "no-referrer",
      });
      if (!response.ok) throw Error("Unavailable");
      const data = await response.json();
      if (!request.signal.aborted) snapshot.value = data;
    } catch {
      if (!request.signal.aborted) error.value = true;
    } finally {
      if (!request.signal.aborted) loading.value = false;
    }
  }
  let robots: HTMLMetaElement;
  onMounted(() => {
    robots = document.createElement("meta");
    robots.name = "robots";
    robots.content = "noindex,nofollow,noarchive";
    document.head.appendChild(robots);
    void load();
  });
  onScopeDispose(() => {
    controller?.abort();
    robots?.remove();
  });
  return { snapshot, loading, error, load };
}

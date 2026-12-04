import { onScopeDispose, ref } from "vue";
import { toast } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { BookingShare } from "../../../../../shared/bookingShares";
import { useAdminStore } from "../../stores/admin";
import { useBookingText } from "./bookingLabels";

export function useBookingSharing(bookingId: string) {
  const store = useAdminStore();
  const { locale } = useI18n();
  const { t, errorMessage } = useBookingText();
  const endpoint =
    "/api/admin/bookings/workspace/" +
    encodeURIComponent(bookingId) +
    "/shares";
  const controller = new AbortController();
  const shares = ref<BookingShare[]>([]);
  const activeLink = ref<{ id: string; url: string } | null>(null);
  const working = ref(false);
  const error = ref("");

  async function run(task: () => Promise<void>) {
    if (working.value) return;
    working.value = true;
    error.value = "";
    try {
      await task();
    } catch (cause) {
      if (!controller.signal.aborted) error.value = errorMessage(cause);
    } finally {
      working.value = false;
    }
  }
  function create() {
    return run(async () => {
      const result: BookingShare & { token: string } = await store.request(
        endpoint,
        {
          method: "POST",
          signal: controller.signal,
          body: JSON.stringify({ locale: locale.value === "km" ? "km" : "en" }),
        },
      );
      if (controller.signal.aborted) return;
      shares.value = [result, ...shares.value];
      activeLink.value = {
        id: result.id,
        url: new URL("/booking-summary/" + result.token, location.origin).href,
      };
    });
  }
  function revoke(id: string) {
    return run(async () => {
      await store.request(endpoint + "/" + encodeURIComponent(id), {
        method: "DELETE",
        signal: controller.signal,
      });
      shares.value = shares.value.filter((share) => share.id !== id);
      if (activeLink.value?.id === id) activeLink.value = null;
    });
  }
  async function copy() {
    if (!activeLink.value) return;
    try {
      await navigator.clipboard.writeText(activeLink.value.url);
      error.value = "";
      toast.success(t("Booking link copied", "បានចម្លងតំណការកក់"), {
        position: "top-center",
      });
    } catch {
      error.value = t(
        "Select the link and copy it manually.",
        "សូមជ្រើសតំណ ហើយចម្លងដោយដៃ។",
      );
    }
  }
  const load = () =>
    run(async () => {
      const result: { shares: BookingShare[] } = await store.request(endpoint, {
        signal: controller.signal,
      });
      shares.value = result.shares;
    });
  onScopeDispose(() => controller.abort());
  return { shares, activeLink, working, error, load, create, revoke, copy };
}

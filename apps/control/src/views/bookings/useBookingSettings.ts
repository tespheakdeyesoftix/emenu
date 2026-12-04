import { computed, onMounted, ref } from "vue";
import { useAdminStore, ControlRequestError } from "../../stores/admin";
import {
  bookingColorOverrides,
  resolveBookingColors,
  type ColorOverrides,
} from "../../../../../shared/bookingAppearance";
import { validBookingDate } from "../../../../../shared/booking";
import { useBookingText } from "./bookingLabels";
import type { Workspace } from "./useBookings";

type BranchRule = {
  id: string;
  name: string;
  enabled: boolean;
  active: boolean;
  blockedDates: string[];
  telegram: boolean;
};
type Settings = {
  slotMinutes: number;
  noticeMinutes: number;
  advanceDays: number;
  minPax: number;
  maxPax: number;
  termsEn: string;
  termsKm: string;
  revision: number;
  canEdit: boolean;
  statusColors: ColorOverrides;
  branches: BranchRule[];
  hours: { day: number; enabled: boolean; open: string; close: string }[];
  timezone: string;
  publication: {
    enabled: boolean;
    planIncluded: boolean;
    planName: string | null;
    effective: boolean;
    termsPublished: boolean;
  };
};
export function useBookingSettings(w: Workspace) {
  const store = useAdminStore(),
    { t, errorMessage } = useBookingText();
  const endpoint = "/api/admin/bookings/workspace/settings";
  const draft = ref<Settings | null>(null),
    colors = ref(resolveBookingColors()),
    dates = ref<Record<string, string>>({});
  const busy = ref(false),
    error = ref(""),
    saved = ref(false),
    stale = ref(false),
    baseline = ref("");
  const writable = computed(
    () => !!draft.value?.canEdit && !busy.value && !stale.value,
  );
  const numeric = [
    "slotMinutes",
    "noticeMinutes",
    "advanceDays",
    "minPax",
    "maxPax",
  ] as const;
  function payload() {
    const s = draft.value!;
    return {
      ...Object.fromEntries(
        numeric.map((key) => [
          key,
          s[key] === null || String(s[key]).trim() === ""
            ? null
            : Number(s[key]),
        ]),
      ),
      termsEn: s.termsEn,
      termsKm: s.termsKm,
      revision: s.revision,
      statusColors: bookingColorOverrides(colors.value),
      branches: s.branches.map((b) => ({
        id: b.id,
        blockedDates: b.blockedDates,
      })),
    };
  }
  const dirty = computed(
    () => !!draft.value && JSON.stringify(payload()) !== baseline.value,
  );
  function apply(s: Settings) {
    draft.value = s;
    colors.value = resolveBookingColors(s.statusColors);
    dates.value = {};
    w.colorOverrides.value = s.statusColors;
    baseline.value = JSON.stringify(payload());
    stale.value = false;
  }
  async function load() {
    if (busy.value) return;
    busy.value = true;
    error.value = "";
    saved.value = false;
    try {
      apply((await store.request(endpoint)) as Settings);
    } catch (e) {
      error.value = errorMessage(e);
    } finally {
      busy.value = false;
    }
  }
  function addDate(b: BranchRule) {
    const date = dates.value[b.id];
    if (!validBookingDate(date) || b.blockedDates.includes(date)) return;
    b.blockedDates = [...b.blockedDates, date].sort();
    dates.value[b.id] = "";
  }
  async function save() {
    if (!writable.value || !dirty.value) return;
    busy.value = true;
    error.value = "";
    saved.value = false;
    try {
      apply(
        (await store.request(endpoint, {
          method: "PUT",
          body: JSON.stringify(payload()),
        })) as Settings,
      );
      saved.value = true;
    } catch (e) {
      stale.value = e instanceof ControlRequestError && e.status === 409;
      error.value = stale.value
        ? t(
            "These settings changed. Reload to review the latest values.",
            "ការកំណត់បានផ្លាស់ប្តូរ។ សូមផ្ទុកឡើងវិញដើម្បីពិនិត្យ។",
          )
        : errorMessage(e);
    } finally {
      busy.value = false;
    }
  }
  onMounted(load);
  return {
    draft,
    colors,
    dates,
    busy,
    error,
    saved,
    stale,
    writable,
    dirty,
    load,
    save,
    addDate,
  };
}

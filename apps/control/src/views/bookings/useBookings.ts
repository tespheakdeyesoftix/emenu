import { provideBookingColors } from "./useBookingColors";
import type { ColorOverrides } from "../../../../../shared/bookingAppearance";
import { computed, ref, reactive, watch, onUnmounted } from "vue";
import { useRoute, useRouter } from "vue-router";
import { ControlRequestError, useAdminStore } from "../../stores/admin";
import { bookingDateAt, validBookingDate } from "../../../../../shared/booking";
import type {
  HostBooking,
  BookingResources,
  BookingOverview,
  BookingTransactionPage,
  BookingTransactionRow,
} from "../../../../../shared/bookingHost";
import { bookingPages, useBookingText } from "./bookingLabels";
import { useBookingViewPreference } from "./useBookingViewPreference";
import { useBookingMobile } from "./useBookingMobile";
export type Branch = { id: string; name: string; enabled: number };
export type Change = {
  id: number;
  actor: string;
  at: string;
  source: string;
  beforeJson: string | null;
  afterJson: string;
};
export type EditorSeed = Partial<HostBooking>;
const endpoint = "/api/admin/bookings/workspace";
type WorkspaceContext = {
  branches: Branch[];
  canManage: boolean;
  statusColors: ColorOverrides;
  timezone: string;
};
type WorkspacePage = WorkspaceContext & {
  bookings?: HostBooking[];
  overview?: BookingOverview;
  hasMore?: boolean;
  total?: number;
  scheduleTag?: string;
  unchanged?: boolean;
};
export function useBookings() {
  const mobile = useBookingMobile();
  const colorOverrides = provideBookingColors();
  const { t, errorMessage } = useBookingText();
  const store = useAdminStore(),
    route = useRoute(),
    router = useRouter();
  const isBookingId = (id: unknown): id is string =>
    typeof id === "string" && /^BK-[A-F0-9]{16}$/.test(id);
  const page = computed(
    () =>
      bookingPages.find((p) => p.id === route.params.bookingId)?.id ??
      (isBookingId(route.params.bookingId) ? "list" : "overview"),
  );
  const selected = computed(() =>
    isBookingId(route.params.bookingId)
      ? route.params.bookingId
      : isBookingId(route.query.booking)
        ? route.query.booking
        : "",
  );
  const tab = useBookingViewPreference(
      "calendar.view",
      ["month", "timeline"] as const,
      "month",
    ),
    date = ref(""),
    timezone = ref("UTC"),
    branches = ref<Branch[]>([]),
    canManage = ref(false);
  const filters = reactive({
    branchId: store.defaultBranchId,
    from: "",
    to: "",
    status: "",
    assigned: "",
    source: "",
    metric: "",
    search: "",
  });
  const records = ref<HostBooking[]>([]),
    busy = ref(false),
    error = ref(""),
    recordError = ref("");
  const range = ref({ startDate: "", endDate: "" }),
    version = ref(0),
    serverPage = ref(1),
    hasMore = ref(false),
    total = ref(0);
  const filterBranch = computed(() =>
    branches.value.length === 1 ? branches.value[0].id : filters.branchId,
  );
  watch(() => store.defaultBranchId, value => { filters.branchId = value; });
  const overview = ref<BookingOverview | null>(null);
  const reportRows = ref<BookingTransactionRow[]>([]);
  let reportScope = "";
  watch([page, filterBranch], () => {
    records.value = [];
    overview.value = null;
    reportRows.value = [];
  });
  const branch = computed(
    () =>
      filterBranch.value ||
      branches.value.find((b) => b.enabled)?.id ||
      branches.value[0]?.id ||
      "",
  );
  const resourcesLoading = ref(false);
  const resources = ref<BookingResources>({
    tables: [],
    groups: [],
    catalog: [],
    slotMinutes: 30,
  });
  const editor = ref<EditorSeed | null>(null);
  const schedulePage = computed(() => page.value === "calendar" || page.value === "tables");
  const resourceBranch = computed(() => editor.value?.branchId || (schedulePage.value ? branch.value : ""));
  const anchor = ref(Date.now()),
    today = computed(() => bookingDateAt(anchor.value, timezone.value));
  const selectedPlanDay = ref("");
  const planDate = computed({
    get: () =>
      selectedPlanDay.value > today.value ? selectedPlanDay.value : today.value,
    set(value: string) {
      selectedPlanDay.value =
        validBookingDate(value) && value > today.value ? value : "";
    },
  });
  const tableBoardDate = computed(() =>
    page.value === "tables" ? planDate.value : "",
  );
  function refreshClock() {
    anchor.value = Date.now();
    if (!editor.value) version.value++;
  }
  const timer = setInterval(() => {
    if (!document.hidden) refreshClock();
  }, 60000);
  function resumeWorkspace() {
    if (!document.hidden && Date.now() - anchor.value >= 60_000) refreshClock();
  }
  document.addEventListener("visibilitychange", resumeWorkspace);
  onUnmounted(() => {
    clearInterval(timer);
    document.removeEventListener("visibilitychange", resumeWorkspace);
  });
  const saleId = ref("");
  const canViewSales = computed(() => store.canAccessPage("salesList"));
  function openBill(id: string) {
    if (canViewSales.value) saleId.value = id;
  }
  const bookingRoute = (id: string) => ({
    name: "bookings",
    params: { bookingId: page.value },
    query: { ...route.query, booking: id },
  });
  const open = (id: string, query: Record<string, string> = {}) =>
    router.push(
      isBookingId(id)
        ? bookingRoute(id)
        : { name: "bookings", params: { bookingId: id }, query },
    );
  const close = () => {
    editor.value = null;
    recordError.value = "";
    if (selected.value) {
      const { booking, ...query } = route.query;
      return router.replace({
        name: "bookings",
        params: { bookingId: page.value },
        query,
      });
    }
  };
  const workspaceLocation = computed(() => {
    const { booking, ...query } = route.query;
    return router.resolve({
      name: "bookings",
      params: { bookingId: page.value },
      query,
    }).fullPath;
  });
  watch(
    workspaceLocation,
    () => {
      editor.value = null;
      for (const key of Object.keys(filters) as (keyof typeof filters)[]) {
        const value = route.query[key];
        if (key !== "branchId" || value !== undefined)
          filters[key] = typeof value === "string" ? value : "";
      }
      serverPage.value = 1;
    },
    { immediate: true },
  );
  const readBooking = (id: string) =>
    store.request(endpoint + "/" + id) as Promise<{
      booking: HostBooking;
      history: Change[];
    }>;
  const retryRecord = ref(0);
  watch(
    [selected, workspaceLocation, retryRecord],
    async ([id], _, cleanup) => {
      let current = true;
      cleanup(() => {
        current = false;
      });
      recordError.value = "";
      if (!id) {
        if (editor.value?.id) editor.value = null;
        return;
      }
      if (editor.value?.id === id) return;
      editor.value = null;
      try {
        const result = await readBooking(id);
        if (current) editor.value = result.booking;
      } catch (e) {
        if (current) recordError.value = errorMessage(e);
      }
    },
    { immediate: true },
  );
  watch(
    () => ({ ...filters }),
    () => {
      serverPage.value = 1;
    },
    { flush: "sync" },
  );
  const schedules = new Map<string, { tag: string; bookings: HostBooking[] }>();
  let pendingContext: Promise<WorkspaceContext> | undefined;
  let contextReady = false;
  function applyContext(ctx: WorkspaceContext) {
    branches.value = ctx.branches;
    if (ctx.branches.length === 1) filters.branchId = ctx.branches[0].id;
    else if (filters.branchId && !ctx.branches.some(branch => branch.id === filters.branchId)) filters.branchId = "";
    canManage.value = ctx.canManage && !store.isReadOnly;
    timezone.value = ctx.timezone;
    colorOverrides.value = ctx.statusColors;
    if (!date.value) date.value = bookingDateAt(Date.now(), ctx.timezone);
    contextReady = true;
  }
  watch([() => store.user.id, () => store.business.id], () => {
    schedules.clear();
    pendingContext = undefined;
    contextReady = false;
    records.value = [];
    branches.value = [];
    overview.value = null;
    reportRows.value = [];
    version.value++;
  }, { flush: "sync" });
  watch(
    [
      page,
      filterBranch,
      () => ({ ...filters }),
      date,
      tableBoardDate,
      range,
      tab,
      serverPage,
      version,
      branch,
    ],
    async (_, __, cleanup) => {
      let valid = true;
      cleanup(() => {
        valid = false;
      });
      if (page.value === "settings") {
        busy.value = false;
        error.value = "";
        return;
      }
      busy.value = true;
      error.value = "";
      try {
        if (!contextReady) {
          pendingContext ??= store.request(endpoint + "/context");
          const pending = pendingContext!;
          try {
            const ctx = await pending;
            if (!valid) return;
            applyContext(ctx);
          } finally {
            if (pendingContext === pending) pendingContext = undefined;
          }
          // Resolve the branch and business date before requesting page data.
          version.value++;
          return;
        }
        const single =
          page.value === "tables" ||
          (page.value === "calendar" && tab.value === "timeline");
        const params = new URLSearchParams();
        const branchId = single ? branch.value : filterBranch.value;
        if (schedulePage.value && (single ? !branchId : !range.value.startDate || !range.value.endDate)) {
          records.value = [];
          return;
        }
        if (branchId) params.set("branchId", branchId);
        if (page.value === "list") {
          params.set("includeTotal", "1");
          for (const [key, val] of Object.entries(filters))
            if (val && key !== "branchId") params.set(key, val);
        }
        if (page.value === "reports") {
          params.set("from", filters.from || today.value);
          params.set("to", filters.to || today.value);
          const scope = params.toString();
          if (reportScope !== scope) {
            reportRows.value = [];
            reportScope = scope;
          }
          const rows: BookingTransactionRow[] = [];
          let revision: string | undefined;
          let restarted = false;
          while (valid) {
            const res = (await store.request(endpoint + "/reports/transactions?" + params)) as
              WorkspaceContext & BookingTransactionPage;
            if (!valid) return;
            if (params.has("after") && revision !== res.revision) {
              if (restarted)
                throw Error(t(
                  "Bookings changed while loading the report. Refresh to try again.",
                  "ការកក់បានផ្លាស់ប្តូរពេលកំពុងផ្ទុករបាយការណ៍។ សូមផ្ទុកឡើងវិញ។",
                ));
              params.delete("after");
              rows.length = 0;
              restarted = true;
              continue;
            }
            revision = res.revision;
            rows.push(...res.report);
            if (!res.nextCursor) {
              applyContext(res);
              records.value = [];
              reportRows.value = rows;
              return;
            }
            params.set("after", res.nextCursor);
          }
          return;
        }
        if (page.value === "calendar" && !single && range.value.startDate) {
          params.set("view", "calendar");
          params.set("from", range.value.startDate);
          params.set("to", range.value.endDate);
        }
        if (single || page.value === "overview") {
          params.set(
            "board",
            tableBoardDate.value ||
              (page.value === "calendar" ? date.value || today.value : today.value),
          );
          params.set("view", page.value);
        }
        const scheduleKey = schedulePage.value || page.value === "overview" ? params.toString() : "";
        const cached = schedules.get(scheduleKey);
        if (cached) params.set("knownSchedule", cached.tag);
        let scheduleTag: string | undefined;
        let restarted = false;
        const rows: HostBooking[] = [];
        let i = page.value === "list" ? serverPage.value : 1;
        do {
          params.set("page", String(i++));
          const res = (await store.request(endpoint + "?" + params)) as WorkspacePage;
          if (!valid) return;
          applyContext(res);
          if (res.overview) overview.value = res.overview;
          if (res.unchanged && cached) {
            records.value = cached.bookings;
            hasMore.value = false;
            return;
          }
          params.delete("knownSchedule");
          if (params.get("page") === "1") scheduleTag = res.scheduleTag;
          else if (scheduleTag !== res.scheduleTag) {
            // A write between pages can shift a booking into or out of page one.
            scheduleTag = undefined;
            if (scheduleKey && !restarted) {
              restarted = true;
              rows.length = 0;
              i = 1;
              continue;
            }
          }
          if (res.total !== undefined) {
            total.value = res.total;
            const lastPage = Math.max(1, Math.ceil(res.total / 100));
            if (serverPage.value > lastPage) {
              serverPage.value = lastPage;
              return;
            }
          }
          rows.push(...(res.bookings ?? []));
          hasMore.value = !!res.hasMore;
          if (!res.hasMore || page.value === "list") break;
        } while (valid);
        if (!valid) return;
        records.value = rows;
        if (scheduleKey && scheduleTag) {
          schedules.delete(scheduleKey);
          if (schedules.size >= 4) schedules.delete(schedules.keys().next().value!);
          schedules.set(scheduleKey, { tag: scheduleTag, bookings: rows });
        }
      } catch (e) {
        if (valid) {
          error.value = errorMessage(e);
          if (e instanceof ControlRequestError && [401, 402, 403].includes(e.status)) {
            schedules.clear();
            records.value = [];
            overview.value = null;
            reportRows.value = [];
            canManage.value = false;
          }
        }
      } finally {
        if (valid) busy.value = false;
      }
    },
    { immediate: true },
  );
  // Calendar events use table labels. The timeline, floor plan and editor also display live bills.
  const labelsOnly = computed(() => page.value === "calendar" && tab.value !== "timeline" && !editor.value);
  watch(
    [resourceBranch, version, () => !!editor.value, labelsOnly],
    async ([id, , editing, labels], [previousBranch, , , previousLabels], cleanup) => {
      let valid = true;
      cleanup(() => {
        valid = false;
      });
      if (id !== previousBranch || (previousLabels && !labels))
        resources.value = {
          tables: [],
          groups: [],
          catalog: [],
          slotMinutes: 30,
        };
      resourcesLoading.value = Boolean(id);
      if (!id) return;
      try {
        const res = await store.request(
          endpoint +
            "/resources?branchId=" +
            encodeURIComponent(id) +
            (editing ? "&catalog=1" : labels ? "&occupancy=0" : ""),
        );
        if (valid) resources.value = res as BookingResources;
      } catch (e) {
        if (valid) error.value = errorMessage(e);
      } finally {
        if (valid) resourcesLoading.value = false;
      }
    },
    { immediate: true },
  );
  const canEditBranch = (id: string) =>
    canManage.value &&
    Boolean(branches.value.find((b) => b.id === id)?.enabled);
  const enabledBranches = computed(() => branches.value.filter((b) => b.enabled));
  const creationBranch = computed(() => {
    if (!canManage.value) return "";
    return canEditBranch(branch.value) ? branch.value : store.preferredBranchId(enabledBranches.value);
  });
  const creationIssue = computed(() => {
    if (creationBranch.value) return "";
    if (busy.value && !branches.value.length)
      return t("Checking booking access…", "កំពុងពិនិត្យសិទ្ធិកក់…");
    if (!enabledBranches.value.length)
      return t(
        "Enable Booking for the business and a branch in Super Control.",
        "សូមបើកការកក់សម្រាប់អាជីវកម្ម និងសាខាមួយនៅក្នុង Super Control។",
      );
    return t(
      "Booking creation is unavailable in read-only mode.",
      "មិនអាចបង្កើតការកក់ក្នុងរបៀបអានតែប៉ុណ្ណោះ។",
    );
  });
  const tableCreationIssue = computed(() =>
    creationIssue.value ||
    (canEditBranch(branch.value)
      ? ""
      : t("Booking is disabled for this branch.", "ការកក់ត្រូវបានបិទសម្រាប់សាខានេះ។")),
  );
  const edit = (seed: EditorSeed = {}) => {
    const branchId = seed.branchId || creationBranch.value;
    if (!branchId || !canEditBranch(branchId)) return;
    editor.value = {
      arrivalDate: date.value || today.value,
      ...seed,
      branchId,
    };
  };
  const save = async (data: Record<string, unknown>) => {
    const currentEditor = editor.value;
    const result = (await store.request(
      endpoint + (data.id ? "/" + data.id : ""),
      { method: data.id ? "PATCH" : "POST", body: JSON.stringify(data) },
    )) as { booking: HostBooking };
    version.value++;
    if (currentEditor && editor.value === currentEditor) {
      Object.assign(currentEditor, result.booking);
      if (!selected.value)
        await router.replace(bookingRoute(result.booking.id));
    }
    return result.booking;
  };
  return {
    mobile,
    page,
    colorOverrides,
    selected,
    tab,
    date,
    timezone,
    branches,
    branch,
    canEditBranch,
    creationIssue,
    tableCreationIssue,
    filters,
    records,
    busy,
    error,
    readBooking,
    retryRecord,
    recordError,
    bookingRoute,
    close,
    range,
    version,
    serverPage,
    hasMore,
    total,
    resources,
    resourcesLoading,
    overview,
    reportRows,
    editor,
    canManage,
    today,
    planDate,
    anchor,
    open,
    saleId,
    canViewSales,
    openBill,
    edit,
    save,
  };
}
export type Workspace = ReturnType<typeof useBookings>;

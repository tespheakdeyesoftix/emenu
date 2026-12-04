import { computed, reactive, ref, watch } from "vue";
import { toast } from "frappe-ui";
import { bookingPhone, bookingParty } from "../../../../../shared/booking";
import type {
  HostBooking,
  HostStatus,
} from "../../../../../shared/bookingHost";
import { localInstant } from "../../../../../shared/bookingTime";
import { isStaleBooking, useBookingText } from "./bookingLabels";
import type { Workspace } from "./useBookings";

import { arrivalOptions, isOpenAt, openingWindows } from "./bookingHours";

export function useBookingEditor(w: Workspace) {
  const { t, errorMessage } = useBookingText();
  const seed = w.editor.value!;
  const form = reactive({
    guestName: "",
    guestPhone: "",
    arrivalDate: "",
    arrivalTime: "",
    status: "requested",
    preference: "",
    preferenceText: "",
    note: "",
    internalNote: "",
    ...seed,
    adults: seed.adults ?? seed.pax ?? 1,
    children: seed.children ?? 0,
    tableId: seed.tableId || "",
    extraTables: [...(seed.extraTables || [])],
    quote: (seed.quote || []).map((line) => ({ ...line })),
    submissionId: Array.from(
      crypto.getRandomValues(new Uint32Array(4)),
      (word) => word.toString(16).padStart(8, "0"),
    ).join(""),
  });

  const totalPax = computed(() => Number(form.adults) + Number(form.children));
  const estimateDate = computed(() => form.arrivalDate);
  const estimateTime = ref("");
  const originalEstimateTime = ref("");
  function resetEstimate() {
    const at = seed.estimateAt;
    estimateTime.value = at
      ? new Intl.DateTimeFormat("en-GB", {
          timeZone: w.timezone.value,
          hour: "2-digit",
          minute: "2-digit",
          hourCycle: "h23",
        }).format(new Date(at))
      : "";
    originalEstimateTime.value = estimateTime.value;
  }
  resetEstimate();
  watch(w.timezone, resetEstimate);
  function sync(record: HostBooking) {
    Object.assign(seed, record);
    Object.assign(form, record, {
      tableId: record.tableId || "",
      extraTables: [...record.extraTables],
      quote: record.quote.map((line) => ({ ...line })),
    });
    resetEstimate();
    stale.value = false;
  }
  async function reload() {
    if (!seed.id || saving.value) return;
    saving.value = true;
    try {
      sync((await w.readBooking(seed.id)).booking);
      error.value = "";
      w.version.value++;
    } catch (e) {
      error.value = errorMessage(e);
    } finally {
      saving.value = false;
    }
  }
  const error = ref("");
  const saving = ref(false);
  const stale = ref(false);
  const seated = computed(() => seed.status === "checked_in");
  const readOnly = computed(
    () =>
      !w.canEditBranch(form.branchId || "") ||
      !!seed.checkinPending ||
      (!!seed.id &&
        !["requested", "confirmed", "checked_in"].includes(seed.status || "")),
  );
  const branches = computed(() =>
    w.branches.value
      .filter((branch) => branch.enabled || branch.id === form.branchId)
      .map((branch) => ({ value: branch.id, label: branch.name })),
  );
  const tables = computed(() =>
    w.resources.value.tables.map((table) => ({
      value: table.id,
      label: [
        w.resources.value.groups.find((group) => group.id === table.groupId)
          ?.name,
        table.label,
      ]
        .filter(Boolean)
        .join(" · "),
    })),
  );

  watch(
    () => form.branchId,
    (branchId) => {
      if (w.editor.value) w.editor.value.branchId = branchId;
      form.tableId = "";
      form.extraTables = [];
      form.quote = [];
    },
  );
  watch(
    () => form.tableId,
    (primary) => {
      form.extraTables = primary
        ? form.extraTables.filter((id) => id !== primary)
        : [];
    },
  );

  const windows = computed(() =>
    openingWindows(form.arrivalDate, w.resources.value.hours),
  );
  const times = computed(() => {
    const options = arrivalOptions(
      windows.value,
      w.resources.value.slotMinutes || 30,
      form.arrivalDate,
      w.timezone.value,
    );
    if (
      keepArrival.value &&
      !options.some((option) => option.value === seed.arrivalTime)
    ) {
      options.push({ value: form.arrivalTime });
      options.sort((a, b) => a.value.localeCompare(b.value));
    }
    return options;
  });
  const keepArrival = computed(
    () =>
      Boolean(seed.id) &&
      seed.arrivalDate === form.arrivalDate &&
      seed.arrivalTime === form.arrivalTime,
  );
  const closedDate = computed(
    () =>
      Boolean(form.arrivalDate && w.resources.value.hours) &&
      !windows.value.length &&
      !keepArrival.value,
  );
  const arrivalError = computed(() => {
    if (closedDate.value)
      return t(
        "Closed on this date. Choose another arrival date.",
        "សាខាបិទនៅថ្ងៃនេះ។ សូមជ្រើសរើសថ្ងៃផ្សេង។",
      );
    if (
      form.arrivalTime &&
      w.resources.value.hours &&
      !keepArrival.value &&
      !isOpenAt(windows.value, form.arrivalTime)
    )
      return t(
        "Choose an arrival time within opening hours.",
        "សូមជ្រើសម៉ោងមកដល់ក្នុងម៉ោងបើក។",
      );
    return "";
  });

  function setEstimateTime(value: string) {
    estimateTime.value = value.slice(0, 5);
  }

  async function save(nextStatus?: HostStatus) {
    if (saving.value || stale.value || readOnly.value) return false;
    saving.value = true;
    error.value = "";
    try {
      if (arrivalError.value) throw Error(arrivalError.value);
      if (
        (!seed.id || form.guestPhone !== seed.guestPhone) &&
        !bookingPhone(form.guestPhone)
      )
        throw Error(
          t(
            "Enter a valid guest phone number.",
            "សូមបញ្ចូលលេខទូរសព្ទភ្ញៀវឱ្យបានត្រឹមត្រូវ។",
          ),
        );
      if (!form.branchId || !form.arrivalDate || !form.arrivalTime)
        throw Error(
          t(
            "Enter the branch, arrival date and time.",
            "សូមបំពេញសាខា ថ្ងៃ និងម៉ោងមកដល់។",
          ),
        );
      const party = bookingParty({
        adults: form.adults,
        children: form.children,
      });
      if (!party)
        throw Error(
          t(
            "Enter a party size between 1 and 1,000.",
            "សូមបំពេញចំនួនភ្ញៀវពី ១ ដល់ ១,០០០ នាក់។",
          ),
        );
      // An unrelated edit must preserve the end of an existing overnight table hold.
      const keepStoredEstimate = seed.id && seed.estimateAt &&
        form.arrivalDate === seed.arrivalDate && form.arrivalTime === seed.arrivalTime &&
        estimateTime.value === originalEstimateTime.value;
      const estimateAt = keepStoredEstimate ? seed.estimateAt : estimateTime.value
        ? localInstant(estimateDate.value, estimateTime.value, w.timezone.value)
        : null;
      const arrival = localInstant(
        form.arrivalDate,
        form.arrivalTime,
        w.timezone.value,
      );
      if (!arrival)
        throw Error(t("Choose a valid arrival time.", "សូមជ្រើសម៉ោងមកដល់ត្រឹមត្រូវ។"));
      if (estimateTime.value && (!estimateAt || estimateAt <= arrival))
        throw Error(
          t(
            "Estimated departure must be after arrival.",
            "ម៉ោងចេញប៉ាន់ស្មានត្រូវនៅក្រោយម៉ោងមកដល់។",
          ),
        );
      sync(
        await w.save({
          ...form,
          ...party,
          status: nextStatus || form.status,
          tableId: form.tableId || null,
          estimateAt,
        }),
      );
      toast.success(t("Booking saved", "បានរក្សាទុកការកក់"), {
        position: "top-center",
      });
      return true;
    } catch (e) {
      error.value = errorMessage(e);
      stale.value = isStaleBooking(e);
      return false;
    } finally {
      saving.value = false;
    }
  }

  return {
    seed,
    form,
    totalPax,
    branches,
    tables,
    seated,
    readOnly,
    reload,
    stale,
    times,
    closedDate,
    arrivalError,
    estimateDate,
    estimateTime,
    setEstimateTime,
    error,
    saving,
    save,
  };
}
export type BookingEditorState = ReturnType<typeof useBookingEditor>;

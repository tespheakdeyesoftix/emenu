import { computed, ref, watch, type Ref } from "vue";
import { addBookingDays } from "../../../../../shared/booking";
import { localInstant } from "../../../../../shared/bookingTime";
import type { HostBooking } from "../../../../../shared/bookingHost";
import { useBookingText } from "./bookingLabels";
import type { Workspace } from "./useBookings";
import type { BookingMove } from "./useBookingTimeline";

export function useBookingMonth(
  w: Workspace,
  anchor: Ref<string>,
  records: Ref<HostBooking[]>,
) {
  const { t, errorMessage } = useBookingText();
  const days = computed(() => {
    const first = anchor.value.slice(0, 7) + "-01";
    const start = new Date(first + "T00:00Z");
    const next = new Date(start);
    next.setUTCMonth(next.getUTCMonth() + 1);
    const count =
      Math.ceil(
        (start.getUTCDay() + (next.getTime() - start.getTime()) / 86_400_000) /
          7,
      ) * 7;
    const firstVisible = addBookingDays(first, -start.getUTCDay());
    return Array.from({ length: count }, (_, index) =>
      addBookingDays(firstVisible, index),
    );
  });
  const byDate = computed(() => {
    const result = new Map<string, HostBooking[]>();
    for (const booking of records.value) {
      const items = result.get(booking.arrivalDate) ?? [];
      items.push(booking);
      result.set(booking.arrivalDate, items);
    }
    for (const items of result.values())
      items.sort(
        (a, b) =>
          a.arrivalTime.localeCompare(b.arrivalTime) ||
          a.id.localeCompare(b.id),
      );
    return result;
  });
  const branchForCreation = computed(
    () =>
      w.filters.branchId ||
      w.branches.value.find((branch) => branch.enabled)?.id ||
      "",
  );
  const validDate = (date: string) =>
    date >= w.today.value && days.value.includes(date);
  const canCreate = (date: string) =>
    validDate(date) && w.canEditBranch(branchForCreation.value);
  function create(date: string) {
    if (canCreate(date))
      w.edit({ branchId: branchForCreation.value, arrivalDate: date });
  }

  const picked = ref<HostBooking | null>(null);
  const target = ref("");
  const move = ref<BookingMove | null>(null);
  const saving = ref(false);
  const error = ref("");
  const movable = (booking: HostBooking) =>
    !w.busy.value &&
    !saving.value &&
    !booking.checkinPending &&
    (booking.status === "requested" || booking.status === "confirmed") &&
    w.canEditBranch(booking.branchId);
  const droppable = (date: string) =>
    !!picked.value &&
    movable(picked.value) &&
    validDate(date) &&
    date !== picked.value.arrivalDate;
  function clearDrag() {
    picked.value = null;
    target.value = "";
  }
  function startDrag(booking: HostBooking) {
    if (movable(booking)) picked.value = booking;
  }
  function previewDrop(date: string) {
    target.value = droppable(date) ? date : "";
  }
  function pick(event: DragEvent, booking: HostBooking) {
    if (!event.dataTransfer || !movable(booking)) {
      event.preventDefault();
      return;
    }
    startDrag(booking);
    event.dataTransfer.effectAllowed = "move";
    event.dataTransfer.setData("text/plain", booking.id);
  }
  function over(event: DragEvent, date: string) {
    if (!droppable(date)) return;
    event.preventDefault();
    if (event.dataTransfer) event.dataTransfer.dropEffect = "move";
    target.value = date;
  }
  function leave(event: DragEvent, date: string) {
    if (
      target.value === date &&
      !(event.currentTarget as HTMLElement).contains(
        event.relatedTarget as Node | null,
      )
    )
      target.value = "";
  }
  function drop(date: string) {
    const booking = picked.value;
    const allowed = droppable(date);
    clearDrag();
    if (!booking || !allowed) return;
    error.value = "";
    const arrivalAt = localInstant(date, booking.arrivalTime, w.timezone.value);
    if (!arrivalAt) {
      error.value = t(
        "The arrival time is unavailable on this date.",
        "ម៉ោងមកដល់មិនអាចប្រើបាននៅថ្ងៃទីបានជ្រើស។",
      );
      return;
    }
    const estimateAt = booking.estimateAt
      ? new Date(
          Date.parse(arrivalAt) +
            Date.parse(booking.estimateAt) -
            Date.parse(booking.arrivalAt),
        ).toISOString()
      : undefined;
    move.value = {
      kind: "move",
      day: date,
      branchId: booking.branchId,
      booking,
      proposed: {
        id: booking.id,
        revision: booking.revision,
        arrivalDate: date,
        arrivalTime: booking.arrivalTime,
        tableId: booking.tableId,
        extraTables: booking.extraTables,
        ...(estimateAt ? { estimateAt } : {}),
      },
    };
  }
  function cancel() {
    if (saving.value) return;
    move.value = null;
    error.value = "";
  }
  async function confirm() {
    if (!move.value || saving.value) return;
    if (!w.canEditBranch(move.value.branchId)) {
      cancel();
      return;
    }
    saving.value = true;
    error.value = "";
    try {
      await w.save(move.value.proposed);
      move.value = null;
    } catch (err) {
      error.value = errorMessage(err);
    } finally {
      saving.value = false;
    }
  }
  watch([days, () => w.filters.branchId], () => {
    clearDrag();
    cancel();
  });

  return {
    startDrag,
    previewDrop,
    days,
    byDate,
    canCreate,
    create,
    picked,
    target,
    move,
    saving,
    error,
    movable,
    clearDrag,
    pick,
    over,
    leave,
    drop,
    cancel,
    confirm,
  };
}

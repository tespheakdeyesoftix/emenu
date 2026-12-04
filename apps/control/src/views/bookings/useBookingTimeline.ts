import { computed, onBeforeUnmount, ref, watch, type Ref } from "vue";
import { addBookingDays } from "../../../../../shared/booking";
import { localInstant } from "../../../../../shared/bookingTime";
import type { HostBooking } from "../../../../../shared/bookingHost";
import { openingWindows } from "./bookingHours";
import { useBookingText } from "./bookingLabels";
import type { Workspace } from "./useBookings";
import { useBookingViewPreference } from "./useBookingViewPreference";
import { useDebouncedBookingControl } from "./useDebouncedBookingControl";

const timelineSteps = ["5", "10", "15", "20", "30", "45", "60", "90", "120", "180", "240"] as const;

type SlotPosition = { row: string; index: number };
type Selection = SlotPosition & { end: number };
const clock = (minute: number) =>
  String(Math.floor(minute / 60)).padStart(2, "0") +
  ":" +
  String(minute % 60).padStart(2, "0");
const minutes = (time: string) =>
  Number(time.slice(0, 2)) * 60 + Number(time.slice(3, 5));

type MoveFields = Pick<
  HostBooking,
  "id" | "revision" | "arrivalDate" | "arrivalTime" | "tableId" | "extraTables"
> & { estimateAt?: string };
export type TimelineEntry = {
  booking: HostBooking;
  start: number;
  end: number;
};
export type ResizeEdge = "start" | "end";
export type BookingMove = {
  kind: "move" | "resize";
  resize?: { entry: TimelineEntry; edge: ResizeEdge; boundary: number | null };
  booking: HostBooking;
  proposed: MoveFields;
  day: string;
  branchId: string;
};

export function useBookingTimeline(w: Workspace, datePending: Readonly<Ref<boolean>>) {
  const { t, errorMessage } = useBookingText();
  const day = computed(() => w.date.value || w.today.value);
  const active = computed(() =>
    w.records.value.filter(
      (b) =>
        b.branchId === w.branch.value &&
        b.arrivalDate <= day.value &&
        ["requested", "confirmed", "checked_in"].includes(b.status),
    ),
  );
  const windows = computed(() =>
    openingWindows(day.value, w.resources.value.hours),
  );
  const timelineStep = useBookingViewPreference(
    "timeline.slotMinutes",
    ["", ...timelineSteps] as const,
    "",
  );
  const interval = computed(
    () => Number(timelineStep.value) || w.resources.value.slotMinutes || 30,
  );
  type ZoomStep = (typeof timelineSteps)[number];
  const zoomChange = useDebouncedBookingControl<ZoomStep>((step) => {
    timelineStep.value = step;
  });
  onBeforeUnmount(zoomChange.flush);
  const zoomInterval = computed(() => Number(zoomChange.pending.value) || interval.value);
  const gridPending = computed(() => datePending.value || zoomChange.pending.value !== null);
  const zoomInStep = computed(() =>
    timelineSteps.filter((step) => Number(step) < zoomInterval.value).at(-1),
  );
  const zoomOutStep = computed(() =>
    timelineSteps.find((step) => Number(step) > zoomInterval.value),
  );
  function queueZoom(step: ZoomStep) {
    if (Number(step) === interval.value) zoomChange.cancel();
    else zoomChange.schedule(step);
  }
  const nextMidnight = computed(() =>
    localInstant(addBookingDays(day.value, 1), "00:00", w.timezone.value),
  );
  const release = (b: HostBooking) =>
    b.status === "checked_in" &&
    b.estimateAt &&
    Date.parse(b.estimateAt) < w.anchor.value
      ? new Date(w.anchor.value).toISOString()
      : b.releaseAt;

  // Focus the axis on service hours. Keep an off-hours arrival or a continuing hold visible.
  const limits = computed(() => {
    if (!windows.value.length) return { start: 0, end: 1440 };
    let start = Math.max(0, Math.min(...windows.value.map((win) => win.start)));
    let end = Math.min(1440, Math.max(...windows.value.map((win) => win.end)));
    const midnight = localInstant(day.value, "00:00", w.timezone.value);
    const opensAt = localInstant(day.value, clock(start), w.timezone.value);
    for (const b of active.value) {
      const until = release(b);
      if (b.arrivalDate === day.value) {
        const minute = minutes(b.arrivalTime);
        start = Math.min(start, minute);
        end = Math.max(end, Math.min(1440, minute + interval.value));
      } else if (
        b.tableId &&
        until &&
        midnight &&
        opensAt &&
        until > midnight &&
        until <= opensAt
      ) {
        start = 0;
      }
    }
    return { start, end };
  });
  const slots = computed(() => {
    const { start, end } = limits.value;
    const step = interval.value;
    const points = new Set<number>();
    // Keep each opening's slot origin, including split and overnight service.
    for (const win of windows.value) {
      const aligned =
        win.start + Math.max(0, Math.ceil((start - win.start) / step)) * step;
      const first = aligned < win.end ? aligned : Math.max(start, win.start);
      for (let m = first; m < Math.min(end, win.end); m += step) points.add(m);
    }
    for (const win of windows.value) {
      if (win.end > start && win.end < end) points.add(win.end);
    }
    for (let m = start; m < end; m += step) {
      if (!windows.value.some((win) => m >= win.start && m < win.end))
        points.add(m);
    }
    return [...points]
      .sort((a, b) => a - b)
      .map((minute) => {
        const time = clock(minute);
        const instant = localInstant(day.value, time, w.timezone.value);
        return {
          time,
          instant,
          open:
            !!instant &&
            windows.value.some(
              (win) => minute >= win.start && minute < win.end,
            ),
        };
      });
  });
  const axisEnd = computed(() =>
    limits.value.end === 1440
      ? nextMidnight.value
      : localInstant(day.value, clock(limits.value.end), w.timezone.value),
  );
  const tableNames = computed(
    () =>
      new Map(w.resources.value.tables.map((table) => [table.id, table.label])),
  );
  const groups = computed(() => {
    const unassigned = t("Unassigned", "មិនទាន់មានតុ");
    return [
      { id: "", name: "", rows: [{ id: "", label: unassigned }] },
      ...w.resources.value.groups
        .map((g) => ({
          id: g.id,
          name: g.name,
          rows: w.resources.value.tables.filter(
            (table) => table.groupId === g.id,
          ),
        }))
        .filter((g) => g.rows.length),
    ];
  });
  const entries = computed(() => {
    const result = new Map<string, TimelineEntry[]>();
    const ticks = slots.value;
    if (!ticks.length) return result;
    const first = ticks.find((s) => s.instant)?.instant;
    for (const booking of active.value) {
      const until = booking.tableId ? release(booking) : booking.estimateAt;
      if (
        (axisEnd.value && booking.arrivalAt >= axisEnd.value) ||
        (booking.tableId && until && first && until <= first)
      )
        continue;
      const start = Math.max(
        0,
        ticks.reduce(
          (last, s, i) =>
            s.instant && s.instant <= booking.arrivalAt ? i : last,
          -1,
        ),
      );
      const boundary = until
        ? ticks.findIndex((s) => s.instant && s.instant >= until)
        : -1;
      const end =
        booking.tableId || booking.estimateAt
          ? Math.max(start + 1, boundary < 0 ? ticks.length : boundary)
          : start + 1;
      for (const row of [booking.tableId || "", ...booking.extraTables]) {
        if (!result.has(row)) result.set(row, []);
        result.get(row)!.push({ booking, start, end });
      }
    }
    return result;
  });

  const selection = ref<Selection | null>(null);
  const drag = ref<{
    booking: HostBooking;
    row: string;
    start: number;
    offset: number;
  } | null>(null);
  const target = ref<SlotPosition | null>(null);
  const pendingMove = ref<BookingMove | null>(null);
  const saving = ref(false);
  const message = ref("");
  const failure = ref("");
  const editable = computed(
    () =>
      w.canEditBranch(w.branch.value) &&
      !gridPending.value &&
      !saving.value &&
      !w.resourcesLoading.value &&
      !w.busy.value,
  );
  const movable = (b: HostBooking) =>
    editable.value && !b.checkinPending && b.status !== "checked_in";
  function clearDrag() {
    target.value = null;
    drag.value = null;
  }
  watch([day, w.branch], () => {
    clearDrag();
    pendingMove.value = null;
    selection.value = null;
    message.value = failure.value = "";
  });
  const selectionDraft = computed(() => {
    const span = selection.value;
    if (!span || !editable.value || drag.value || pendingMove.value)
      return null;
    const { row, index, end } = span;
    const first = Math.min(index, end);
    const last = Math.max(index, end);
    const ticks = slots.value;
    const arrival = ticks[first];
    const boundary =
      ticks.slice(last + 1).find((slot) => slot.instant)?.instant ?? axisEnd.value;
    if (
      !arrival ||
      !ticks[last] ||
      !boundary ||
      (row && !tableNames.value.has(row))
    )
      return null;
    // The editor records departure on the arrival date. Midnight is the exclusive day boundary.
    const estimateAt =
      boundary === nextMidnight.value
        ? new Date(Date.parse(boundary) - 60_000).toISOString()
        : boundary;
    const occupied = entries.value
      .get(row)
      ?.some((entry) => entry.start <= last && entry.end > first);
    let error = "";
    if (
      !arrival.instant ||
      estimateAt <= arrival.instant ||
      ticks.slice(first, last + 1).some((slot) => !slot.open)
    )
      error = t(
        "Choose a range within opening hours.",
        "សូមជ្រើសរើសចន្លោះពេលក្នុងម៉ោងបើក។",
      );
    else if (occupied)
      error = t("This range includes a booking.", "ចន្លោះពេលនេះមានការកក់រួចហើយ។");
    return {
      table: tableNames.value.get(row) || t("Unassigned", "មិនទាន់មានតុ"),
      error,
      seed: {
        branchId: w.branch.value,
        arrivalDate: day.value,
        tableId: row || null,
        arrivalTime: arrival.time,
        estimateAt,
      },
    };
  });
  function openSelection() {
    const draft = selectionDraft.value;
    selection.value = null;
    if (!draft) return;
    failure.value = draft.error;
    message.value = "";
    if (!draft.error) w.edit(draft.seed);
  }
  function pick(
    event: DragEvent,
    b: HostBooking,
    row: string,
    start: number,
    cursor: number,
  ) {
    if (!movable(b) || !event.dataTransfer) {
      event.preventDefault();
      return;
    }
    event.dataTransfer.effectAllowed = "move";
    event.dataTransfer.setData("text/plain", b.id);
    startDrag(b, row, start, cursor);
  }
  function startDrag(
    b: HostBooking,
    row: string,
    start: number,
    cursor: number,
  ) {
    if (!movable(b) || pendingMove.value) return;
    selection.value = null;
    failure.value = message.value = "";
    target.value = { row, index: start };
    drag.value = {
      booking: b,
      row,
      start,
      offset: Math.max(0, cursor - start),
    };
  }
  function destination(row: string, index: number) {
    const picked = drag.value;
    if (!picked || !movable(picked.booking)) return null;
    const start = index - picked.offset;
    if (!slots.value[start]?.open || (!row && picked.row)) return null;
    return { row, index: start };
  }
  function proposeMove(
    picked: NonNullable<typeof drag.value>,
    dest: SlotPosition,
  ): BookingMove | null {
    const b = picked.booking;
    const { row } = dest;
    const slot = slots.value[dest.index];
    const sameTable = picked.row === row;
    const sameTime = picked.start === dest.index;
    if (!slot || (!sameTime && !slot.open)) return null;
    if (!sameTable && (b.tableId === row || b.extraTables.includes(row)))
      return null;
    const primary = !picked.row || b.tableId === picked.row;
    const oldDay = day.value,
      branchId = w.branch.value;
    return {
      kind: "move",
      booking: b,
      day: oldDay,
      branchId,
      proposed: {
        id: b.id,
        revision: b.revision,
        arrivalDate: sameTime ? b.arrivalDate : oldDay,
        arrivalTime: sameTime ? b.arrivalTime : slot.time,
        tableId: primary ? row || null : b.tableId,
        extraTables: primary
          ? b.extraTables
          : b.extraTables.map((id) => (id === picked.row ? row : id)),
        ...(b.estimateAt && !sameTime
          ? {
              estimateAt: new Date(
                Date.parse(slot.instant!) +
                  Date.parse(b.estimateAt) -
                  Date.parse(b.arrivalAt),
              ).toISOString(),
            }
          : {}),
      },
    };
  }
  const dragPreview = computed(() =>
    drag.value && target.value ? proposeMove(drag.value, target.value) : null,
  );
  function drop(row: string, index: number) {
    const picked = drag.value;
    const dest = destination(row, index);
    clearDrag();
    if (!picked || !dest || (picked.row === row && picked.start === dest.index))
      return;
    const proposal = proposeMove(picked, dest);
    if (!proposal) {
      failure.value = t(
        "This table is already assigned to this booking.",
        "តុនេះត្រូវបានចាត់តាំងឱ្យការកក់នេះរួចហើយ។",
      );
      return;
    }
    pendingMove.value = proposal;
  }
  function canResize(entry: TimelineEntry, edge: ResizeEdge) {
    if (
      !editable.value ||
      entry.booking.checkinPending ||
      entry.booking.arrivalDate !== day.value
    )
      return false;
    return edge === "end" || movable(entry.booking);
  }
  function resizeProposal(
    entry: TimelineEntry,
    edge: ResizeEdge,
    boundary: number,
  ): BookingMove | null {
    if (!canResize(entry, edge)) return null;
    const b = entry.booking;
    const boundaryInstant =
      boundary === slots.value.length
        ? axisEnd.value
        : slots.value[boundary]?.instant;
    if (
      !boundaryInstant ||
      (nextMidnight.value && boundaryInstant >= nextMidnight.value)
    )
      return null;
    const proposed: MoveFields = {
      id: b.id,
      revision: b.revision,
      arrivalDate: b.arrivalDate,
      arrivalTime: b.arrivalTime,
      tableId: b.tableId,
      extraTables: [...b.extraTables],
    };
    if (edge === "end") {
      if (boundaryInstant <= b.arrivalAt || boundaryInstant === b.estimateAt)
        return null;
      proposed.estimateAt = boundaryInstant;
    } else {
      const end =
        b.estimateAt ||
        (b.tableId
          ? b.releaseAt
          : slots.value[entry.end]?.instant || axisEnd.value);
      if (
        boundaryInstant === b.arrivalAt ||
        !slots.value[boundary]?.open ||
        (end && boundaryInstant >= end)
      )
        return null;
      proposed.arrivalTime = slots.value[boundary].time;
      // Unassigned requests without an estimate initially occupy a single slot on the board.
      if (!b.tableId && !b.estimateAt && end) proposed.estimateAt = end;
    }
    return {
      kind: "resize",
      resize: { entry, edge, boundary },
      booking: b,
      proposed,
      day: day.value,
      branchId: w.branch.value,
    };
  }
  function chooseResize(entry: TimelineEntry, edge: ResizeEdge) {
    if (pendingMove.value || !canResize(entry, edge)) return;
    failure.value = message.value = "";
    const b = entry.booking;
    pendingMove.value = {
      kind: "resize",
      resize: { entry, edge, boundary: null },
      booking: b,
      day: day.value,
      branchId: w.branch.value,
      proposed: {
        id: b.id,
        revision: b.revision,
        arrivalDate: b.arrivalDate,
        arrivalTime: b.arrivalTime,
        tableId: b.tableId,
        extraTables: [...b.extraTables],
      },
    };
  }
  const resizeOptions = computed(() => {
    const edit = pendingMove.value?.resize;
    if (!edit) return [];
    const formatter = new Intl.DateTimeFormat("en-GB", {
      timeZone: w.timezone.value,
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23",
    });
    const original =
      edit.edge === "start"
        ? edit.entry.booking.arrivalAt
        : edit.entry.booking.estimateAt;
    const current = original
      ? formatter.format(new Date(original))
      : t("No estimate", "មិនទាន់កំណត់");
    return [
      { value: "current", label: current },
      ...Array.from({ length: slots.value.length + 1 }, (_, i) => i).flatMap(
        (i) => {
          if (!resizeProposal(edit.entry, edit.edge, i)) return [];
          const instant = slots.value[i]?.instant || axisEnd.value;
          return instant
            ? [{ value: String(i), label: formatter.format(new Date(instant)) }]
            : [];
        },
      ),
    ];
  });
  function selectResizeBoundary(value: string) {
    const edit = pendingMove.value?.resize;
    if (!edit || saving.value) return;
    const index = Number(value);
    if (value === "current") {
      pendingMove.value = null;
      chooseResize(edit.entry, edit.edge);
    } else {
      const proposal = resizeProposal(edit.entry, edit.edge, index);
      if (proposal) pendingMove.value = proposal;
    }
  }
  function requestResize(
    entry: TimelineEntry,
    edge: ResizeEdge,
    boundary: number,
  ) {
    if (pendingMove.value || boundary === entry[edge]) return;
    const proposal = resizeProposal(entry, edge, boundary);
    message.value = "";
    failure.value = proposal
      ? ""
      : t(
          "Choose a valid time on the arrival date. Departure must follow arrival.",
          "សូមជ្រើសម៉ោងក្នុងថ្ងៃមកដល់។ ម៉ោងចេញត្រូវនៅក្រោយម៉ោងមកដល់។",
        );
    pendingMove.value = proposal;
  }
  function cancelMove() {
    if (!saving.value) pendingMove.value = null;
  }
  async function confirmMove() {
    const move = pendingMove.value;
    if (!move || saving.value || move.resize?.boundary === null) return;
    const { day: oldDay, branchId, proposed, booking: b } = move;
    if (
      day.value !== oldDay ||
      w.branch.value !== branchId ||
      !editable.value ||
      b.checkinPending ||
      (move.kind === "move" && !movable(b))
    ) {
      cancelMove();
      return;
    }
    saving.value = true;
    try {
      await w.save(proposed);
      if (day.value === oldDay && w.branch.value === branchId)
        message.value =
          (move.kind === "resize"
            ? t("Booking times updated", "បានកែប្រែម៉ោងកក់")
            : t("Booking moved", "បានផ្លាស់ទីការកក់")) +
          " · " +
          (b.guestName || b.guestPhone) +
          " · " +
          proposed.arrivalTime;
    } catch (err) {
      if (day.value === oldDay && w.branch.value === branchId)
        failure.value = errorMessage(err);
      w.version.value++;
    } finally {
      pendingMove.value = null;
      saving.value = false;
    }
  }
  return {
    day,
    interval,
    timelineStep,
    zoomInterval,
    gridPending,
    queueZoom,
    zoomInStep,
    zoomOutStep,
    slots,
    groups,
    entries,
    tableNames,
    selection,
    drag,
    dragPreview,
    target,
    saving,
    message,
    failure,
    editable,
    movable,
    selectionDraft,
    openSelection,
    pick,
    startDrag,
    canResize,
    resizeProposal,
    requestResize,
    chooseResize,
    resizeOptions,
    selectResizeBoundary,
    pendingMove,
    cancelMove,
    confirmMove,
    destination,
    drop,
    clearDrag,
  };
}

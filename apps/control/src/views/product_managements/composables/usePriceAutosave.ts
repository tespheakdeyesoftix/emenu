import { computed, onBeforeUnmount, reactive } from "vue";
import type { PriceCell } from "../../../../../../shared/manageProductPrices";

export function usePriceAutosave(
  send: (cell: PriceCell, amount: number | null) => Promise<unknown>,
  saved: (cell: PriceCell, amount: number | null) => void,
  messages: {
    required: () => string;
    invalid: () => string;
    failed: () => string;
  },
) {
  const drafts = reactive<Record<string, string | number>>({}),
    statuses = reactive<Record<string, string>>({}),
    errors = reactive<Record<string, string>>({});
  const dirty = reactive(new Set<string>()),
    saving = reactive(new Set<string>());
  const cells = new Map<string, PriceCell>(),
    versions = new Map<string, number>(),
    jobs = new Map<string, Promise<boolean>>(),
    timers = new Map<string, ReturnType<typeof setTimeout>>();
  let writes: Promise<unknown> = Promise.resolve();
  const pending = computed(() => dirty.size > 0 || saving.size > 0),
    hasErrors = computed(() => Object.keys(errors).length > 0);
  function seed(cell: PriceCell, value: string | number) {
    cells.set(cell.key, cell);
    if (!dirty.has(cell.key) && !saving.has(cell.key)) drafts[cell.key] = value;
  }
  function cancel(key: string) {
    clearTimeout(timers.get(key));
    timers.delete(key);
  }
  function queue(cell: PriceCell) {
    cells.set(cell.key, cell);
    versions.set(cell.key, (versions.get(cell.key) || 0) + 1);
    dirty.add(cell.key);
    delete errors[cell.key];
    statuses[cell.key] = "";
    cancel(cell.key);
    timers.set(
      cell.key,
      setTimeout(() => void persist(cell.key), 650),
    );
  }
  function persist(key: string): Promise<boolean> {
    cancel(key);
    if (jobs.has(key)) return jobs.get(key)!;
    if (!dirty.has(key)) return Promise.resolve(true);
    const cell = cells.get(key)!;
    const raw = String(drafts[key] ?? "").trim(),
      amount = raw === "" ? null : Number(raw);
    const error =
      cell.isNormal && amount === null
        ? messages.required()
        : amount !== null && (!Number.isFinite(amount) || amount < 0)
          ? messages.invalid()
          : "";
    if (error) {
      errors[key] = error;
      statuses[key] = "error";
      return Promise.resolve(false);
    }
    const version = versions.get(key);
    saving.add(key);
    statuses[key] = "saving";
    delete errors[key];
    const job = writes
      .then(async () => {
        try {
          await send(cell, amount);
          saved(cell, amount);
          if (versions.get(key) === version) {
            dirty.delete(key);
            statuses[key] = "saved";
          }
          return true;
        } catch (cause) {
          if (versions.get(key) === version) {
            errors[key] =
              cause instanceof Error ? cause.message : messages.failed();
            statuses[key] = "error";
          }
          return false;
        }
      })
      .finally(() => {
        saving.delete(key);
        jobs.delete(key);
        if (versions.get(key) !== version) void persist(key);
      });
    jobs.set(key, job);
    writes = job.then(() => undefined);
    return job;
  }
  async function flush() {
    do {
      await Promise.all([...new Set([...dirty, ...saving])].map(persist));
      if (hasErrors.value) return false;
    } while (pending.value);
    return true;
  }
  function reset() {
    if (pending.value) return;
    timers.forEach(clearTimeout);
    timers.clear();
    cells.clear();
    versions.clear();
    for (const record of [drafts, statuses, errors])
      for (const key of Object.keys(record)) delete record[key];
  }
  onBeforeUnmount(() => {
    timers.forEach(clearTimeout);
    timers.clear();
  });
  return {
    drafts,
    statuses,
    errors,
    pending,
    hasErrors,
    seed,
    queue,
    persist,
    flush,
    reset,
  };
}

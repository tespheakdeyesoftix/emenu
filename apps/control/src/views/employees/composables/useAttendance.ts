import { onScopeDispose, ref, shallowRef, watch } from "vue";
import { useI18n } from "vue-i18n";
import type {
  AttendanceOptions,
  AttendanceStatus,
} from "../../../../../../shared/employeeAttendance";
import {
  employeeEndpoint,
  employeeError,
  jsonRequest,
  useEmployeeClient,
} from "./employeeClient";

export function attendancePath(path: string, params?: Record<string, string>) {
  return `${employeeEndpoint}${path}${params ? `?${new URLSearchParams(params)}` : ""}`;
}

export function useAttendanceQuery<T>(
  path: () => string,
  { keepPreviousData = false } = {},
) {
  const { t, locale } = useI18n();
  const { store } = useEmployeeClient();
  const data = shallowRef<T>();
  const error = ref("");
  const loading = ref(false);
  let request: AbortController | undefined;
  async function load() {
    request?.abort();
    const target = path();
    if (!target) {
      data.value = undefined;
      loading.value = false;
      error.value = "";
      return;
    }
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    try {
      const result = await store.request(target, { signal: controller.signal });
      if (!controller.signal.aborted) data.value = result;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value = employeeError(
          cause,
          t("employee.loadFailed"),
          locale.value,
        );
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  watch(
    path,
    () => {
      if (!keepPreviousData) data.value = undefined;
      void load();
    },
    { immediate: true },
  );
  onScopeDispose(() => request?.abort());
  return { data, error, loading, load };
}

export function useAttendanceSave() {
  const { t, locale } = useI18n();
  const { store } = useEmployeeClient();
  const saving = ref(false);
  const saveError = ref("");
  async function save<T extends object = object>(
    path: string,
    method: string,
    input: unknown,
  ): Promise<T | false> {
    if (saving.value || store.isReadOnly) return false;
    saving.value = true;
    saveError.value = "";
    try {
      return await store.request(path, jsonRequest(method, input));
    } catch (cause) {
      saveError.value = employeeError(
        cause,
        t("employee.saveFailed"),
        locale.value,
      );
      return false;
    } finally {
      saving.value = false;
    }
  }
  return { store, saving, saveError, save };
}

export const attendanceBranchChoices = (options?: AttendanceOptions) =>
  options?.branches.map((branch) => ({
    label: branch.name,
    value: branch.id,
  })) ?? [];

export const statusTheme = {
  present: "green",
  absent: "red",
  day_off: "gray",
  on_leave: "blue",
  unmarked: "gray",
  not_scheduled: "gray",
} as const satisfies Record<AttendanceStatus, string>;

export function localDateTime(value: string, timezone: string) {
  const timestamp = new Date(
    value.includes("T") ? value : `${value.replace(" ", "T")}Z`,
  );
  return new Intl.DateTimeFormat("sv-SE", {
    timeZone: timezone,
    dateStyle: "short",
    timeStyle: "short",
    hourCycle: "h23",
  })
    .format(timestamp)
    .replace(" ", "T");
}

export const attendanceDate = (date: string) =>
  date.split("-").reverse().join("/");
export function attendanceTime(value: string | null, timezone: string) {
  if (!value) return "—";
  const [date, time] = localDateTime(value, timezone).split("T");
  return `${attendanceDate(date)} ${time}`;
}

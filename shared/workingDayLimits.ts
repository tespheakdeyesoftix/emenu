export type WorkingDayTimeSettings = {
  working_day_warning_enabled: boolean;
  working_day_warning_hours: number;
  working_day_stop_sales_enabled: boolean;
  working_day_stop_sales_hours: number;
};
export const maxWorkingDayLimitHours = 8760;
export const defaultWorkingDayTimeSettings: Readonly<WorkingDayTimeSettings> = {
  working_day_warning_enabled: true,
  working_day_warning_hours: 12,
  working_day_stop_sales_enabled: true,
  working_day_stop_sales_hours: 20,
};
export function workingDayTimeSettings(
  config: Partial<WorkingDayTimeSettings> = {},
): WorkingDayTimeSettings {
  const hours = (value: number | undefined, fallback: number) =>
    Number.isSafeInteger(value) &&
    value! >= 1 &&
    value! <= maxWorkingDayLimitHours
      ? value!
      : fallback;
  return {
    working_day_warning_enabled:
      config.working_day_warning_enabled ??
      defaultWorkingDayTimeSettings.working_day_warning_enabled,
    working_day_warning_hours: hours(config.working_day_warning_hours, 12),
    working_day_stop_sales_enabled:
      config.working_day_stop_sales_enabled ??
      defaultWorkingDayTimeSettings.working_day_stop_sales_enabled,
    working_day_stop_sales_hours: hours(
      config.working_day_stop_sales_hours,
      20,
    ),
  };
}
export function workingDayLimitStatus(
  config: Partial<WorkingDayTimeSettings> & { working_day_enabled?: boolean },
  day: { id: string; opened_at: string; closed_at?: string | null } | null,
  now: string,
) {
  if (!config.working_day_enabled || !day || day.closed_at) return null;
  const timestamp = (value: string) =>
    Date.parse(
      value.replace(" ", "T") + (/Z$|[+-]\d\d:\d\d$/i.test(value) ? "" : "Z"),
    );
  const opened = timestamp(day.opened_at),
    current = timestamp(now);
  if (!Number.isFinite(opened) || !Number.isFinite(current)) return null;
  const settings = workingDayTimeSettings(config);
  const warning = settings.working_day_warning_enabled
    ? opened + settings.working_day_warning_hours * 3_600_000
    : null;
  const stop = settings.working_day_stop_sales_enabled
    ? opened + settings.working_day_stop_sales_hours * 3_600_000
    : null;
  return {
    working_day_id: day.id,
    opened_at: day.opened_at,
    warning_at: warning == null ? null : new Date(warning).toISOString(),
    stop_sales_at: stop == null ? null : new Date(stop).toISOString(),
    warning_due: warning != null && current >= warning,
    sales_blocked: stop != null && current >= stop,
  };
}

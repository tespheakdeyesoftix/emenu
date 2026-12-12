import {
  defaultWorkingDayTimeSettings,
  maxWorkingDayLimitHours,
  workingDayLimitStatus,
  workingDayTimeSettings,
  type WorkingDayTimeSettings,
} from "../../../shared/workingDayLimits";
import {
  boolean,
  conflict,
  integer,
  type Guard,
  type PosContext,
} from "./posApiCore";

export function readWorkingDayTimeSettings(
  input: Record<string, unknown>,
  saved?: Partial<WorkingDayTimeSettings>,
) {
  const previous = { ...defaultWorkingDayTimeSettings, ...saved };
  return {
    working_day_warning_enabled: boolean(
      input.working_day_warning_enabled ?? previous.working_day_warning_enabled,
      "working_day_warning_enabled",
    ),
    working_day_warning_hours: integer(
      input.working_day_warning_hours ?? previous.working_day_warning_hours,
      "working_day_warning_hours",
      1,
      maxWorkingDayLimitHours,
    ),
    working_day_stop_sales_enabled: boolean(
      input.working_day_stop_sales_enabled ??
        previous.working_day_stop_sales_enabled,
      "working_day_stop_sales_enabled",
    ),
    working_day_stop_sales_hours: integer(
      input.working_day_stop_sales_hours ??
        previous.working_day_stop_sales_hours,
      "working_day_stop_sales_hours",
      1,
      maxWorkingDayLimitHours,
    ),
  };
}
export function guardWorkingDaySales(
  context: PosContext,
  day: { id: string; opened_at: string; closed_at: string | null } | null,
  guard: Guard,
) {
  const { config, identity, profile, now } = context;
  const settings = workingDayTimeSettings(config);
  if (
    !config.working_day_enabled ||
    !settings.working_day_stop_sales_enabled ||
    !day
  )
    return;
  const state = workingDayLimitStatus(config, day, now);
  if (!state || state.sales_blocked)
    conflict(
      "This working day has reached its sales time limit. Settle existing bills and close the working day before starting new sales.",
      "WORKING_DAY_SALES_STOPPED",
    );
  guard.query += ` AND EXISTS (SELECT 1 FROM working_days WHERE business_id=? AND branch_id=? AND id=? AND closed_at IS NULL
    AND julianday(?) < julianday(opened_at) + ? / 24.0)
    AND EXISTS (SELECT 1 FROM pos_profiles WHERE business_id=? AND id=? AND config_json IS ? AND pending_config_json IS ?)`;
  guard.params.push(
    identity.business_id,
    profile.branch_id,
    day.id,
    now,
    settings.working_day_stop_sales_hours,
    identity.business_id,
    profile.id,
    profile.config_json,
    profile.pending_config_json,
  );
}

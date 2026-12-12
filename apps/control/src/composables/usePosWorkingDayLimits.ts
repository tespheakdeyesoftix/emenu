import { computed } from "vue";
import type { ProfileConfig } from "../../../../shared/posProfile";
import {
  maxWorkingDayLimitHours,
  workingDayTimeSettings,
} from "../../../../shared/workingDayLimits";

export function usePosWorkingDayLimits(
  props: Readonly<{ modelValue: ProfileConfig }>,
  update: (value: ProfileConfig) => void,
) {
  const settings = computed(() => workingDayTimeSettings(props.modelValue));
  function setWarning(enabled: boolean) {
    update({
      ...props.modelValue,
      working_day_warning_enabled: enabled,
      working_day_warning_hours: settings.value.working_day_warning_hours,
    });
  }
  function setStopSales(enabled: boolean) {
    update({
      ...props.modelValue,
      working_day_stop_sales_enabled: enabled,
      working_day_stop_sales_hours: settings.value.working_day_stop_sales_hours,
    });
  }
  function setHours(
    field: "working_day_warning_hours" | "working_day_stop_sales_hours",
    value: string | number,
  ) {
    update({ ...props.modelValue, [field]: Number(value) });
  }
  return {
    settings,
    maxHours: maxWorkingDayLimitHours,
    setWarning,
    setStopSales,
    setHours,
  };
}

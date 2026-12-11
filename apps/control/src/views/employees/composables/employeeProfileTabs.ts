import { BriefcaseBusiness, HeartPulse, UserRound } from "lucide-vue-next";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { employeeGenders } from "../../../../../../shared/employees";

export function useEmployeeProfileTabs() {
  const { t } = useI18n();
  return computed(() => [
    { id: "personal", label: t("employee.personalDetails"), icon: UserRound },
    {
      id: "employment",
      label: t("employee.employment"),
      icon: BriefcaseBusiness,
    },
    {
      id: "contacts",
      label: t("employee.emergencyContacts"),
      icon: HeartPulse,
    },
  ]);
}

export function employeeGender(value: string | null) {
  return employeeGenders.find((gender) => gender === value?.toLowerCase());
}

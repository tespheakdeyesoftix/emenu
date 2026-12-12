import {
  employeeCommissionMetrics,
  type EmployeeCommissionMetric,
} from "../../../../../../shared/employeeCommissionSummary";
import type { SaleReportColumn } from "../../../../../../shared/saleReports";

export const employeeCommissionColumns: SaleReportColumn[] = [
  { key: "label", format: "text", sortable: true },
  ...employeeCommissionMetrics
    .filter((key) => key !== "employees")
    .map((key): SaleReportColumn => ({
      key,
      format: key.endsWith("_minor") ? "money" : "number",
      sortable: true,
    })),
];

export const employeeCommissionPalette = {
  employees: { icon: "lucide-users", accent: "blue", color: "#2563eb" },
  sessions: { icon: "lucide-calendar-check", accent: "blue", color: "#0891b2" },
  minutes: { icon: "lucide-clock", accent: "amber", color: "#d97706" },
  standard_minor: {
    icon: "lucide-banknote",
    accent: "violet",
    color: "#7c3aed",
  },
  overtime_minor: { icon: "lucide-timer", accent: "amber", color: "#ca8a04" },
  commission_minor: { icon: "lucide-wallet", accent: "teal", color: "#0f766e" },
  service_minor: {
    icon: "lucide-chart-line",
    accent: "blue",
    color: "#1d4ed8",
  },
  included_minor: {
    icon: "lucide-circle-check",
    accent: "teal",
    color: "#16a34a",
  },
  pending_minor: {
    icon: "lucide-hourglass",
    accent: "amber",
    color: "#ea580c",
  },
} satisfies Record<
  EmployeeCommissionMetric,
  { icon: string; accent: string; color: string }
>;

export const employeeCommissionColors = Object.fromEntries(
  employeeCommissionMetrics.map((key) => [
    key,
    employeeCommissionPalette[key].color,
  ]),
) as Record<EmployeeCommissionMetric, string>;

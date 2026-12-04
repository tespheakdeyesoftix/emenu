import type { DateRangeValue } from "frappe-ui";
import type {
  EmployeeListSort,
  EmployeeSettingCategory,
} from "../../../../../shared/employees";

export const employeeSettingFilters = {
  departmentId: { label: "nav.employeeDepartments", category: "departments" },
  positionId: { label: "nav.employeePositions", category: "positions" },
  employmentTypeId: {
    label: "nav.employeeEmploymentTypes",
    category: "employmentTypes",
  },
} as const satisfies Record<
  string,
  { label: string; category: EmployeeSettingCategory }
>;
export type EmployeeSettingFilter = keyof typeof employeeSettingFilters;

export type EmployeeFilters = Record<
  EmployeeSettingFilter | "branchId" | "status",
  string
> & {
  joinDate: DateRangeValue;
  sort: EmployeeListSort;
};
export const defaultEmployeeFilters: EmployeeFilters = {
  branchId: "",
  status: "",
  departmentId: "",
  positionId: "",
  employmentTypeId: "",
  joinDate: [],
  sort: "nameAZ",
};
export type EmployeeFilterKey = keyof EmployeeFilters;
export const employeeFilterLayout = {
  joinDate: { label: "employee.joinDateRange", width: 210 },
  status: { label: "employee.status", width: 140 },
  branchId: { label: "employee.branch", width: 150 },
  departmentId: { label: "nav.employeeDepartments", width: 165 },
  positionId: { label: "nav.employeePositions", width: 150 },
  employmentTypeId: { label: "nav.employeeEmploymentTypes", width: 176 },
  sort: { label: "sales.sortBy", width: 170 },
} satisfies Record<EmployeeFilterKey, { label: string; width: number }>;
export const employeeFilterOrder = Object.keys(
  employeeFilterLayout,
) as EmployeeFilterKey[];

export const employeeDirectoryColumns = [
  {
    key: "employeeName",
    label: "employee.name",
    width: 190,
    group: "identity",
  },
  {
    key: "employeeCode",
    label: "employee.code",
    width: 145,
    group: "identity",
  },
  {
    key: "branchIds",
    label: "employee.assignedBranches",
    width: 190,
    group: "employment",
  },
  {
    key: "departmentId",
    label: "nav.employeeDepartments",
    width: 155,
    group: "employment",
  },
  {
    key: "positionId",
    label: "nav.employeePositions",
    width: 135,
    group: "employment",
  },
  { key: "status", label: "employee.status", width: 100, group: "employment" },
  {
    key: "joinDate",
    label: "employee.joinDate",
    width: 125,
    group: "employment",
  },
  {
    key: "employmentTypeId",
    label: "nav.employeeEmploymentTypes",
    width: 160,
    group: "employment",
  },
] as const;
export type EmployeeColumnKey =
  (typeof employeeDirectoryColumns)[number]["key"];
export const employeeColumnKeys = employeeDirectoryColumns.map(
  (column) => column.key,
);
export const defaultEmployeeColumns = employeeColumnKeys.filter(
  (key) => key !== "employmentTypeId",
);
export const employeeColumnGroups = {
  identity: "employee.columnIdentity",
  employment: "employee.employment",
};

export function selectedEmployeeColumns(keys: readonly EmployeeColumnKey[]) {
  return keys.flatMap(
    (key) =>
      employeeDirectoryColumns.find((column) => column.key === key) ?? [],
  );
}

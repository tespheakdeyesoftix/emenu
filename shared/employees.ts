export const employeeStatuses = ["active", "inactive", "separated"] as const;
export const employeeGenders = ["male", "female"] as const;
export type EmployeeStatus = (typeof employeeStatuses)[number];

export const employeeSettingCategories = {
  positions: "employeePositions",
  departments: "employeeDepartments",
  employmentTypes: "employeeEmploymentTypes",
  separationReasons: "employeeSeparationReasons",
  leaveTypes: "employeeLeaveTypes",
} as const;
export type EmployeeSettingCategory = keyof typeof employeeSettingCategories;
export const employeeSettingKeys = Object.keys(
  employeeSettingCategories,
) as EmployeeSettingCategory[];

export type EmployeeSetting = {
  id: string;
  name: string;
  description: string | null;
  isActive: boolean;
};
export type EmployeeSettings = Record<
  EmployeeSettingCategory,
  EmployeeSetting[]
>;

export type EmployeeReference = { id: string; name: string; code: string };
export type EmployeeBranch = { id: string; name: string; isActive: number };
export type EmployeeOptions = {
  settings: EmployeeSettings;
  branches: EmployeeBranch[];
};

export type EmployeeEmergencyContact = {
  name: string;
  phone: string;
  relationship: string | null;
  alternatePhone: string | null;
  email: string | null;
  note: string | null;
};

export type EmployeeListRow = {
  id: string;
  employeeCode: string;
  employeeName: string;
  hasPhoto: boolean;
  canEdit: boolean;
  branchIds: string[];
  primaryBranchId: string | null;
  departmentId: string | null;
  positionId: string | null;
  employmentTypeId: string | null;
  status: EmployeeStatus;
  allowPosAssignment: boolean;
  joinDate: string | null;
};

export const employeeListSorts = [
  "nameAZ",
  "nameZA",
  "codeAZ",
  "joinNewest",
  "joinOldest",
] as const;
export type EmployeeListSort = (typeof employeeListSorts)[number];
export type EmployeePage = {
  employees: EmployeeListRow[];
  page: number;
  total: number;
  hasMore: boolean;
};

export type EmployeeProfile = EmployeeListRow & {
  revision: string;
  allowPayrollGeneration: boolean;
  dateOfBirth: string | null;
  gender: string | null;
  phoneNumber1: string | null;
  phoneNumber2: string | null;
  emailAddress: string | null;
  address: string | null;
  reportsTo: EmployeeReference | null;
  separationDate: string | null;
  separationReasonId: string | null;
  separationNote: string | null;
  emergencyContacts: EmployeeEmergencyContact[];
  note: string | null;
  createdAt: string;
  updatedAt: string;
};

export type EmployeeHeadcount = { id: string | null; count: number };
export type EmployeeOverview = {
  counts: Record<EmployeeStatus | "total", number>;
  byBranch: EmployeeHeadcount[];
  byDepartment: EmployeeHeadcount[];
};

export const employeePhotoMaxBytes = 800 * 1024;

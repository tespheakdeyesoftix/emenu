import type {
  EmployeeOptions,
  EmployeePage,
  EmployeeOverview,
  EmployeeProfile,
  EmployeeReference,
  EmployeeSetting,
  EmployeeSettingCategory,
} from "../../../../../../shared/employees";
import { ControlRequestError, useAdminStore } from "../../../stores/admin";

export const employeeEndpoint = "/api/admin/employees";
export const jsonRequest = (method: string, body: unknown) => ({
  method,
  body: JSON.stringify(body),
});

export function employeeError(
  error: unknown,
  fallback: string,
  locale: string,
) {
  if (error instanceof ControlRequestError)
    return (locale === "en" ? error.serverMessage : error.message) || fallback;
  return fallback;
}

export function useEmployeeClient() {
  const store = useAdminStore();
  return {
    store,
    options: (
      overview = false,
      signal?: AbortSignal,
    ): Promise<EmployeeOptions> =>
      store.request(
        `${employeeEndpoint}${overview ? "/overview" : ""}/options`,
        { signal },
      ),
    directory: (
      query: URLSearchParams,
      signal: AbortSignal,
    ): Promise<EmployeePage> =>
      store.request(`${employeeEndpoint}?${query}`, { signal }),
    overview: (
      branchId: string,
      signal?: AbortSignal,
    ): Promise<EmployeeOverview> =>
      store.request(
        `${employeeEndpoint}/overview?${new URLSearchParams({ branchId })}`,
        { signal },
      ),
    profile: (id: string, signal?: AbortSignal): Promise<EmployeeProfile> =>
      store.request(`${employeeEndpoint}/${id}`, { signal }),
    photo: (id: string, signal?: AbortSignal): Promise<Blob> =>
      store.request(`${employeeEndpoint}/${id}/photo`, { signal }, "blob"),
    deleteProfile: (
      profile: EmployeeProfile,
      signal?: AbortSignal,
    ): Promise<{ deleted: true }> =>
      store.request(
        `${employeeEndpoint}/${profile.id}?${new URLSearchParams({ revision: profile.revision })}`,
        { method: "DELETE", signal },
      ),
    references: (
      query: string,
      signal: AbortSignal,
    ): Promise<{ employees: EmployeeReference[] }> =>
      store.request(
        `${employeeEndpoint}/reporting-managers?${new URLSearchParams({ q: query })}`,
        { signal },
      ),
    settings: (
      category: EmployeeSettingCategory,
      signal?: AbortSignal,
    ): Promise<{ items: EmployeeSetting[]; revision: string }> =>
      store.request(`${employeeEndpoint}/settings/${category}`, { signal }),
  };
}

export const settingChoices = (items: EmployeeSetting[], current?: string) =>
  items
    .filter(
      (item) => current === undefined || item.isActive || item.id === current,
    )
    .map((item) => ({ label: item.name, value: item.id }))
    .sort((a, b) => a.label.localeCompare(b.label));

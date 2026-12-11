export function payrollRunDestination(value: unknown) {
  if (typeof value !== "string" || !/^[a-zA-Z0-9_-]{1,80}$/.test(value)) return;
  return { name: "employeePayroll", params: { payrollId: value } };
}

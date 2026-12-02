/** Unclosed sale states shared by the Admin list and its pending scope. */
export const pendingSaleStatuses = [
  "open",
  "submitted",
  "bill_requested",
] as const;
export function isPendingSaleStatus(value: string) {
  return (pendingSaleStatuses as readonly string[]).includes(value);
}

export const userPermissionKeys = [
  "allow_start_working_day", "allow_close_working_day",
  "allow_start_cashier_shift", "allow_close_cashier_shift",
  "allow_change_product_price", "allow_change_tax_rule", "allow_change_currency_exchange_rate", "allow_free_item", "allow_discount_on_item",
  "allow_discount_on_bill", "allow_process_payment", "allow_accept_payment", "allow_cancel_print_bill",
  "allow_void_bill", "allow_void_closed_bill", "allow_edit_closed_bill",
  "allow_prepare_payroll",
] as const;
export type UserPermission = typeof userPermissionKeys[number];
export type UserPermissions = Record<UserPermission, boolean>;

// These grants are disabled for non-owners unless explicitly enabled.
// Older Admin clients may omit them without resetting saved choices.
export const explicitUserPermissionKeys: readonly UserPermission[] = [
  "allow_void_bill", "allow_void_closed_bill", "allow_edit_closed_bill",
  "allow_accept_payment", "allow_change_tax_rule", "allow_change_currency_exchange_rate",
  "allow_prepare_payroll",
];

export function userPermissions(value: unknown, role: string): UserPermissions {
  let parsed = value;
  if (typeof value === "string") {
    try { parsed = JSON.parse(value); } catch { parsed = {}; }
  }
  const settings = parsed && typeof parsed === "object" && !Array.isArray(parsed)
    ? parsed as Record<string, unknown> : {};
  return Object.fromEntries(userPermissionKeys.map(key => [
    key, role === "owner" || (typeof settings[key] === "boolean" ? settings[key]
      : !explicitUserPermissionKeys.includes(key) &&
        (role === "manager" || !["allow_start_working_day", "allow_close_working_day"].includes(key))),
  ])) as UserPermissions;
}

export type SaleType = {
  code: string;
  name: string;
  enabled: boolean;
  require_table: boolean;
  sort_order: number;
};
export const defaultSaleTypes: readonly SaleType[] = [
  {
    code: "dine_in",
    name: "Dine In",
    enabled: true,
    require_table: false,
    sort_order: 0,
  },
  {
    code: "take_away",
    name: "Take Away",
    enabled: true,
    require_table: false,
    sort_order: 1,
  },
  {
    code: "delivery",
    name: "Delivery",
    enabled: true,
    require_table: false,
    sort_order: 2,
  },
  {
    code: "pickup",
    name: "Pickup",
    enabled: true,
    require_table: false,
    sort_order: 3,
  },
];

// A missing/null profile selection follows the business, including future types.
export function enabledProfileSaleTypes(
  types: readonly SaleType[],
  allowed: readonly string[] | null | undefined,
) {
  return types.filter(
    (type) => type.enabled && (allowed == null || allowed.includes(type.code)),
  );
}

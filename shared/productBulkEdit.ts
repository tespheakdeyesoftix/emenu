import { productTypeCodes } from "./productTypes";

export type ProductBulkField = {
  field: string;
  type: "text" | "textarea" | "boolean" | "number" | "link" | "select";
  label?: string;
  options?: readonly { value: string; label: string }[];
  maxLength?: number;
  min?: number;
  max?: number;
  integer?: boolean;
  nullable?: boolean;
  required?: boolean;
  source?: "categories" | "revenueGroups";
};

// Only independent editable columns belong here. Identity, audit, pricing and
// structured routing fields keep their existing dedicated write contracts.
export const productBulkFields: readonly ProductBulkField[] = [
  {
    field: "product_type",
    type: "select",
    label: "productService.productType",
    required: true,
    options: productTypeCodes.map((value) => ({
      value,
      label: "productService.types." + value,
    })),
  },
  {
    field: "service_duration_min",
    type: "number",
    label: "productService.duration",
    min: 1,
    max: Number.MAX_SAFE_INTEGER,
    integer: true,
    nullable: true,
  },
  { field: "name_km", type: "text", maxLength: 120, required: true },
  { field: "name_en", type: "text", maxLength: 120, nullable: true },
  { field: "name_zh", type: "text", maxLength: 120, nullable: true },
  { field: "description", type: "textarea", maxLength: 10000 },
  { field: "unit", type: "text", maxLength: 40 },
  { field: "category_id", type: "link", source: "categories", required: true },
  {
    field: "revenue_group",
    type: "link",
    source: "revenueGroups",
    required: true,
  },
  ...[
    "is_active",
    "allow_sale",
    "is_available",
    "is_featured",
    "require_select_employee",
    "allow_discount",
    "allow_change_price",
    "allow_free",
    "allow_append_quantity",
    "is_open_quantity",
    "is_open_price",
    "is_open_product",
  ].map((field) => ({ field, type: "boolean" as const })),
  { field: "rating", type: "number", min: 0, max: 5, nullable: true },
  {
    field: "calories",
    type: "number",
    min: 0,
    max: 999999,
    integer: true,
    nullable: true,
  },
  {
    field: "prep_minutes",
    type: "number",
    min: 0,
    max: 999999,
    integer: true,
    nullable: true,
  },
  { field: "sort_order", type: "number", min: 0, max: 999999, integer: true },
];

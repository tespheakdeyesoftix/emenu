export type ProductFilterKey =
  | "category_id"
  | "product_type"
  | "active"
  | "revenue_group"
  | "allow_sale"
  | "published"
  | "menu_id"
  | "menu_assignment"
  | "printer_id"
  | "printer_assignment"
  | "tags"
  | "sort";
export type ProductFilterChoices = Record<
  Exclude<ProductFilterKey, "tags">,
  { value: string; label: string }[]
>;
export const productFilterOrder: ProductFilterKey[] = [
  "category_id",
  "product_type",
  "active",
  "revenue_group",
  "allow_sale",
  "published",
  "menu_id",
  "menu_assignment",
  "printer_assignment",
  "printer_id",
  "tags",
  "sort",
];
export const productFilterPriority: ProductFilterKey[] = [
  "category_id",
  "product_type",
  "active",
  "revenue_group",
  "sort",
];
export const productFilterWidths: Record<ProductFilterKey, number> = {
  category_id: 192,
  product_type: 176,
  active: 128,
  revenue_group: 160,
  allow_sale: 144,
  published: 144,
  menu_id: 192,
  menu_assignment: 176,
  printer_id: 192,
  printer_assignment: 176,
  tags: 120,
  sort: 192,
};
export const productFilterLabels: Record<ProductFilterKey, string> = {
  category_id: "pages.catalog.productCategory.label",
  product_type: "productService.productType",
  active: "pages.catalog.productStatus.label",
  revenue_group: "revenueGroups.label",
  allow_sale: "pages.catalog.posOptions.allowSale",
  published: "pages.catalog.productForm.publish",
  menu_id: "productManagement.assignedMenu",
  menu_assignment: "productOverview.menuAssignment",
  printer_id: "productManagement.assignedPrinter",
  printer_assignment: "productManagement.printerAssignment",
  tags: "tags.title",
  sort: "customers.sortBy",
};

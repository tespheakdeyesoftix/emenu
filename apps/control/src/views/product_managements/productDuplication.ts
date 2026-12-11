export type DuplicateField = {
  key: string;
  group: "details" | "prices" | "modifiers" | "presentation" | "pos";
  label: string;
  empty: unknown;
  copy: boolean;
};
export const productDuplicateFields: readonly DuplicateField[] = [
  {
    key: "productType",
    group: "details",
    label: "productService.productType",
    empty: "standard",
    copy: true,
  },
  {
    key: "serviceDurationMin",
    group: "prices",
    label: "productService.duration",
    empty: "",
    copy: true,
  },
  {
    key: "nameKm",
    group: "details",
    label: "productBulkEdit.fields.name_km",
    empty: "",
    copy: false,
  },
  {
    key: "nameEn",
    group: "details",
    label: "productBulkEdit.fields.name_en",
    empty: "",
    copy: false,
  },
  {
    key: "nameZh",
    group: "details",
    label: "productBulkEdit.fields.name_zh",
    empty: "",
    copy: false,
  },
  {
    key: "code",
    group: "details",
    label: "productManagement.columns.code",
    empty: "",
    copy: false,
  },
  {
    key: "categoryId",
    group: "details",
    label: "productBulkEdit.fields.category_id",
    empty: "",
    copy: true,
  },
  {
    key: "revenueGroup",
    group: "details",
    label: "productBulkEdit.fields.revenue_group",
    empty: "",
    copy: true,
  },
  {
    key: "unit",
    group: "details",
    label: "productBulkEdit.fields.unit",
    empty: "",
    copy: true,
  },
  {
    key: "tagIds",
    group: "details",
    label: "tags.title",
    empty: [],
    copy: true,
  },
  {
    key: "menuIds",
    group: "details",
    label: "productDuplicate.menus",
    empty: [],
    copy: false,
  },
  {
    key: "priceCents",
    group: "prices",
    label: "productManagement.columns.priceCents",
    empty: 0,
    copy: true,
  },
  {
    key: "portions",
    group: "prices",
    label: "productDuplicate.portions",
    empty: [],
    copy: true,
  },
  {
    key: "priceOverrides",
    group: "prices",
    label: "productDuplicate.priceOverrides",
    empty: {},
    copy: true,
  },
  {
    key: "modifierGroups",
    group: "modifiers",
    label: "pages.catalog.productTabs.modifiers",
    empty: [],
    copy: true,
  },
  {
    key: "description",
    group: "presentation",
    label: "productBulkEdit.fields.description",
    empty: "",
    copy: true,
  },
  {
    key: "images",
    group: "presentation",
    label: "productDuplicate.images",
    empty: [],
    copy: false,
  },
  {
    key: "rating",
    group: "presentation",
    label: "productBulkEdit.fields.rating",
    empty: "",
    copy: false,
  },
  {
    key: "sortOrder",
    group: "presentation",
    label: "productBulkEdit.fields.sort_order",
    empty: 0,
    copy: false,
  },
  ...Object.entries({
    isFeatured: "is_featured",
    isAvailable: "is_available",
    isActive: "is_active",
    allowSale: "allow_sale",
    requireSelectEmployee: "require_select_employee",
    allowDiscount: "allow_discount",
    allowChangePrice: "allow_change_price",
    isOpenProduct: "is_open_product",
    allowFree: "allow_free",
    allowAppendQuantity: "allow_append_quantity",
    isOpenQuantity: "is_open_quantity",
    isOpenPrice: "is_open_price",
  }).map(([key, column]) => ({
    key,
    group: "pos" as const,
    label: "productBulkEdit.fields." + column,
    empty: false,
    copy: true,
  })),
  {
    key: "kitchenPrinters",
    group: "pos",
    label: "productDuplicate.kitchenPrinters",
    empty: [],
    copy: true,
  },
  {
    key: "labelPrinterIds",
    group: "pos",
    label: "productDuplicate.labelPrinters",
    empty: [],
    copy: true,
  },
];
export const defaultProductCopyFields = () =>
  productDuplicateFields
    .filter((field) => field.copy)
    .map((field) => field.key);
export function validProductCopyFields(value: unknown): string[] | null {
  if (!Array.isArray(value)) return null;
  return [
    ...new Set(
      value.filter(
        (key): key is string =>
          typeof key === "string" &&
          productDuplicateFields.some((field) => field.key === key),
      ),
    ),
  ];
}
export function readProductCopyFields(
  storage: Pick<Storage, "getItem">,
  key: string,
): string[] {
  try {
    return (
      validProductCopyFields(JSON.parse(storage.getItem(key) || "null")) ??
      defaultProductCopyFields()
    );
  } catch {
    return defaultProductCopyFields();
  }
}
export type ProductDuplicateSource = {
  draft: Record<string, unknown>;
  priceDrafts: Record<string, string>;
  menuIds: string[];
  description: string;
};
export function buildProductDuplicate(
  source: ProductDuplicateSource,
  fields: readonly string[],
) {
  const copied = new Set(fields),
    clone = <T,>(value: T): T => JSON.parse(JSON.stringify(value));
  const draft: Record<string, unknown> = {};
  for (const field of productDuplicateFields) {
    if (["menuIds", "priceOverrides", "kitchenPrinters"].includes(field.key))
      continue;
    draft[field.key] = clone(
      copied.has(field.key)
        ? (source.draft[field.key] ?? field.empty)
        : field.empty,
    );
  }
  const images = draft.images as { id: string; url: string }[];
  draft.primaryMediaId = images.some(
    (image) => image.id === source.draft.primaryMediaId,
  )
    ? source.draft.primaryMediaId
    : images[0]?.id || "";
  draft.mediaIds = images.map((image) => image.id);
  draft.imageUrl =
    images.find((image) => image.id === draft.primaryMediaId)?.url || "";
  draft.allowSendToKitchen =
    copied.has("kitchenPrinters") && Boolean(source.draft.allowSendToKitchen);
  draft.printerIds = draft.allowSendToKitchen
    ? clone(source.draft.printerIds || [])
    : [];
  const targetKeys = new Set([
    "base",
    ...(draft.portions as { id: string }[]).map((portion) => portion.id),
  ]);
  const priceDrafts = copied.has("priceOverrides")
    ? Object.fromEntries(
        Object.entries(source.priceDrafts).filter(([key]) =>
          targetKeys.has(key.slice(key.lastIndexOf(":") + 1)),
        ),
      )
    : {};
  return {
    draft,
    priceDrafts,
    menuIds: copied.has("menuIds") ? [...source.menuIds] : [],
    description: copied.has("description") ? source.description : "",
  };
}

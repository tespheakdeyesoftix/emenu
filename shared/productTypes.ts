export const productTypeCodes = [
  "standard",
  "raw_material",
  "recipe_item",
  "finished_product",
  "bundle",
  "service",
  "voucher",
] as const;

export type ProductType = (typeof productTypeCodes)[number];

export function productServiceFields(
  body: Record<string, unknown>,
):
  | { error: string }
  | {
      productType: ProductType | undefined;
      serviceDurationMin: number | null | undefined;
    } {
  const productType =
    body.productType === undefined ? body.product_type : body.productType;
  const duration =
    body.serviceDurationMin === undefined
      ? body.service_duration_min
      : body.serviceDurationMin;
  if (
    productType !== undefined &&
    (typeof productType !== "string" ||
      !productTypeCodes.includes(productType as ProductType))
  )
    return { error: "Choose a valid product type" } as const;
  if (
    duration !== undefined &&
    duration !== null &&
    duration !== "" &&
    (typeof duration !== "number" ||
      !Number.isSafeInteger(duration) ||
      duration <= 0)
  )
    return {
      error: "Service duration must be a positive whole number of minutes",
    } as const;
  return {
    productType: productType as ProductType | undefined,
    serviceDurationMin:
      duration === "" ? null : (duration as number | null | undefined),
  };
}

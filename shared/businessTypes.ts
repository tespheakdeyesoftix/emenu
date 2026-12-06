export const spaMassageBusinessType = "Spa & Massage";

// Deployment-managed options. These are intentionally not a database/KV catalogue.
export const businessTypes = [
  { business_type_group: "food_beverage", business_type: "Restaurant" },
  { business_type_group: "food_beverage", business_type: "Café & Drinks" },
  { business_type_group: "food_beverage", business_type: "Bakery & Desserts" },
  {
    business_type_group: "retail_trade",
    business_type: "Grocery & Convenience",
  },
  {
    business_type_group: "retail_trade",
    business_type: "Retail & General Merchandise",
  },
  {
    business_type_group: "retail_trade",
    business_type: "Wholesale & Distribution",
  },
  {
    business_type_group: "health_beauty",
    business_type: "Pharmacy & Health Products",
  },
  { business_type_group: "health_beauty", business_type: spaMassageBusinessType },
  { business_type_group: "health_beauty", business_type: "Barber Shop" },
  { business_type_group: "health_beauty", business_type: "Hair Salon" },
  { business_type_group: "health_beauty", business_type: "Nail Salon" },
  { business_type_group: "health_beauty", business_type: "Beauty Salon" },
  {
    business_type_group: "hospitality_accommodation",
    business_type: "Hotel & Accommodation",
  },
  { business_type_group: "automotive_transport", business_type: "Automotive" },
  {
    business_type_group: "home_construction_agriculture",
    business_type: "Home & Construction",
  },
  {
    business_type_group: "home_construction_agriculture",
    business_type: "Agriculture & Pet Supplies",
  },
  {
    business_type_group: "professional_personal_services",
    business_type: "Professional Services",
  },
  {
    business_type_group: "professional_personal_services",
    business_type: "Laundry & Cleaning",
  },
  { business_type_group: "education", business_type: "Education & Training" },
  {
    business_type_group: "entertainment_events",
    business_type: "Entertainment & Recreation",
  },
  {
    business_type_group: "entertainment_events",
    business_type: "Event & Ticket Sales",
  },
  { business_type_group: "other", business_type: "Other" },
] as const;

export type BusinessType = (typeof businessTypes)[number]["business_type"];
export type BusinessTypeGroup =
  (typeof businessTypes)[number]["business_type_group"];
export type BusinessClassification = {
  businessType: BusinessType;
  businessTypeGroup: BusinessTypeGroup;
};
export const defaultBusinessClassification: BusinessClassification = {
  businessType: "Restaurant",
  businessTypeGroup: "food_beverage",
};

const groupLabels: Record<BusinessTypeGroup, string> = {
  food_beverage: "Food & Beverage",
  retail_trade: "Retail & Trade",
  health_beauty: "Health & Beauty",
  hospitality_accommodation: "Hospitality & Accommodation",
  automotive_transport: "Automotive & Transport",
  home_construction_agriculture: "Home, Construction & Agriculture",
  professional_personal_services: "Professional & Personal Services",
  education: "Education",
  entertainment_events: "Entertainment & Events",
  other: "Other",
};
export const businessTypeGroups = Object.entries(groupLabels).map(
  ([value, label]) => ({
    value: value as BusinessTypeGroup,
    label,
    types: businessTypes.filter((type) => type.business_type_group === value),
  }),
);

export function businessClassification(
  type: unknown,
): BusinessClassification | null {
  if (typeof type !== "string") return null;
  const item = businessTypes.find((item) => item.business_type === type.trim());
  return item
    ? {
        businessType: item.business_type,
        businessTypeGroup: item.business_type_group,
      }
    : null;
}

/** Optional for legacy clients; an explicit group must match the static type. */
export function parseBusinessClassification(
  input: Record<string, unknown>,
  fallback: BusinessClassification = defaultBusinessClassification,
): BusinessClassification | null {
  const selected = businessClassification(
    input.businessType === undefined
      ? fallback.businessType
      : input.businessType,
  );
  return selected &&
    (input.businessTypeGroup === undefined ||
      input.businessTypeGroup === selected.businessTypeGroup)
    ? selected
    : null;
}

export const businessTypeGroupLabel = (group: string) =>
  groupLabels[group as BusinessTypeGroup] || group;
export const hasBusinessClassificationFields = (
  input: Record<string, unknown>,
) =>
  [
    "businessType",
    "businessTypeGroup",
    "business_type",
    "business_type_group",
  ].some((field) => Object.hasOwn(input, field));

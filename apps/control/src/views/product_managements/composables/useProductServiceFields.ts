import { computed } from "vue";
import { useI18n } from "vue-i18n";
import {
  productServiceFields,
  productTypeCodes,
  type ProductType,
} from "../../../../../../shared/productTypes";

export function useProductServiceFields(draft: {
  productType: ProductType;
  serviceDurationMin: number | "";
}) {
  const { t } = useI18n();
  return {
    productTypeOptions: computed(() =>
      productTypeCodes.map((value) => ({
        value,
        label: t("productService.types." + value),
      })),
    ),
    serviceFields: () =>
      productServiceFields({
        productType: draft.productType,
        serviceDurationMin:
          draft.serviceDurationMin === "" ? null : draft.serviceDurationMin,
      }),
  };
}

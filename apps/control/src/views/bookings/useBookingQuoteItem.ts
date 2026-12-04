import { computed, ref, watch } from "vue";
import type {
  BookingCatalogItem,
  BookingModifierGroup,
  QuoteLine,
} from "../../../../../shared/bookingHost";
import {
  bookingMoneyFactor,
  formatQuoteMoney,
  hasPrecision,
  quoteAmounts,
  quoteUnitPrice,
  validQuotePrice,
  validQuoteQuantity,
} from "../../../../../shared/bookingQuote";
import { useBookingText } from "./bookingLabels";

export const productKey = (item: QuoteLine) =>
  JSON.stringify([item.menuId, item.productId]);
export function groupBookingProducts(catalog: BookingCatalogItem[]) {
  const groups = new Map<string, BookingCatalogItem[]>();
  for (const item of catalog) {
    const key = productKey(item);
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key)!.push(item);
  }
  return groups;
}
export const productOptions = (groups: Map<string, BookingCatalogItem[]>) =>
  Array.from(groups, ([value, [item]]) => ({
    value,
    label: [item.productName, item.menuName, item.productCode]
      .filter(Boolean)
      .join(" · "),
  }));

export function useBookingQuoteItem(props: {
  original: QuoteLine;
  catalog: BookingCatalogItem[];
  editing: boolean;
}) {
  const { t } = useBookingText();
  const draft = ref<QuoteLine>({
    ...props.original,
    modifiers: [...(props.original.modifiers || [])],
  });
  const quantity = ref(String(draft.value.quantity));
  const formatBase = (p: QuoteLine) =>
    (
      (p.priceOverride ?? p.basePrice ?? p.unitPrice) /
      bookingMoneyFactor(p.currency)
    ).toFixed(2);
  const price = ref(formatBase(draft.value));
  const discountType = ref(
    draft.value.discountBps
      ? "percent"
      : draft.value.discountMinor
        ? "fixed"
        : "none",
  );
  const discount = ref(
    draft.value.discountBps
      ? String(draft.value.discountBps / 100)
      : draft.value.discountMinor
        ? String(
            draft.value.discountMinor /
              bookingMoneyFactor(draft.value.currency),
          )
        : "",
  );
  const groups = computed(() => groupBookingProducts(props.catalog));
  const products = computed(() => {
    const options = productOptions(groups.value);
    if (!groups.value.has(productKey(draft.value)))
      options.push({
        value: productKey(draft.value),
        label: draft.value.productName + " · " + draft.value.menuName,
      });
    return options;
  });
  const portions = computed(
    () => groups.value.get(productKey(draft.value)) || [],
  );
  const choice = computed(() =>
    portions.value.find((p) => p.portionId === draft.value.portionId),
  );
  const portionOptions = computed(() => {
    const choices: QuoteLine[] = [...portions.value];
    if (!choice.value) choices.push(draft.value);
    return choices.map((p) => ({
      value: p.portionId,
      label: p.portionName || t("Standard", "ធម្មតា"),
    }));
  });
  function selectChoice(p: BookingCatalogItem, replaceProduct: boolean) {
    const { modifierGroups, ...item } = p;
    draft.value = {
      ...item,
      basePrice: item.unitPrice,
      priceOverride: null,
      modifiers: replaceProduct ? [] : draft.value.modifiers,
      note: draft.value.note,
      isFree: draft.value.isFree,
    };
    price.value = formatBase(draft.value);
  }
  function selectProduct(key: unknown) {
    if (key === productKey(draft.value)) return;
    const item = groups.value.get(String(key))?.[0];
    if (item) selectChoice(item, true);
  }
  function selectPortion(id: string) {
    const item = portions.value.find((p) => p.portionId === id);
    if (item && item.portionId !== draft.value.portionId)
      selectChoice(item, false);
  }
  const selected = (id: string) =>
    (draft.value.modifiers || [])
      .filter((m) => m.groupId === id)
      .map((m) => m.id);
  function setModifiers(group: BookingModifierGroup, ids: string[]) {
    draft.value.modifiers = [
      ...(draft.value.modifiers || []).filter((m) => m.groupId !== group.id),
      ...group.options.filter((m) => ids.includes(m.id)),
    ];
  }
  const money = (value: number) =>
    formatQuoteMoney(value, draft.value.currency);
  const options = (g: BookingModifierGroup) =>
    g.options.map((m) => ({
      value: m.id,
      label: m.name + (m.price ? " (+" + money(m.price) + ")" : ""),
    }));
  const factor = computed(() => bookingMoneyFactor(draft.value.currency));
  watch(discountType, () => {
    discount.value = "";
  });
  const result = computed(() => {
    const p = draft.value,
      qty = Number(quantity.value),
      major = Number(price.value);
    if (!validQuoteQuantity(qty))
      return {
        error: t(
          "Enter a quantity from 0.001 to 999, with up to three decimal places.",
          "បញ្ចូលចំនួនពី 0.001 ដល់ 999 ដែលមានទសភាគរហូតដល់បីខ្ទង់។",
        ),
      };
    const base = p.basePrice ?? p.unitPrice;
    const minor =
      price.value === ""
        ? base
        : Math.round(major * 100) / (100 / factor.value);
    if (
      (price.value !== "" && !hasPrecision(major, 100)) ||
      !validQuotePrice(minor, p.currency)
    )
      return {
        error: t(
          "Enter a non-negative price with up to two decimal places.",
          "បញ្ចូលតម្លៃចាប់ពីសូន្យ ដែលមានទសភាគរហូតដល់ពីរខ្ទង់។",
        ),
      };
    const mods = p.modifiers || [];
    const old = props.original,
      saved = old.modifiers || [];
    const sameOptions =
      props.editing &&
      productKey(old) === productKey(p) &&
      old.portionId === p.portionId &&
      saved.length === mods.length &&
      saved.every((m) =>
        mods.some((n) => n.groupId === m.groupId && n.id === m.id),
      );
    if (!sameOptions) {
      if (!choice.value)
        return {
          error: t(
            "Choose an available product and portion.",
            "ជ្រើសរើសផលិតផល និងទំហំដែលមាន។",
          ),
        };
      for (const group of choice.value.modifierGroups)
        if (group.required && !selected(group.id).length)
          return {
            error:
              t("Choose an option for ", "ជ្រើសរើសជម្រើសសម្រាប់ ") + group.name,
          };
    }
    const value = Number(discount.value),
      scale = discountType.value === "percent" ? 100 : factor.value;
    if (
      !p.isFree &&
      discountType.value !== "none" &&
      (discount.value === "" || value < 0 || !hasPrecision(value, scale))
    )
      return {
        error: t("Enter a valid discount.", "បញ្ចូលការបញ្ចុះតម្លៃឱ្យបានត្រឹមត្រូវ។"),
      };
    const { discountMinor: oldFixed, discountBps: oldPercent, ...rest } = p;
    const line: QuoteLine = {
      ...rest,
      basePrice: base,
      priceOverride: minor === base ? null : minor,
      unitPrice: quoteUnitPrice(minor, mods, !!p.isFree, p.currency),
      quantity: qty,
      ...(!p.isFree && discountType.value === "percent" && value
        ? { discountBps: Math.round(value * 100) }
        : {}),
      ...(!p.isFree && discountType.value === "fixed" && value
        ? { discountMinor: Math.round(value * factor.value) }
        : {}),
    };
    const amounts = quoteAmounts(line);
    return amounts
      ? { line, amounts }
      : {
          error: t(
            "Check the line total and discount. A discount cannot exceed the subtotal or 100%.",
            "ពិនិត្យតម្លៃសរុប និងការបញ្ចុះតម្លៃ។ ការបញ្ចុះមិនអាចលើសតម្លៃសរុប ឬ 100% ទេ។",
          ),
        };
  });
  return {
    draft,
    quantity,
    price,
    discountType,
    discount,
    factor,
    products,
    choice,
    portionOptions,
    selectProduct,
    selectPortion,
    selected,
    setModifiers,
    options,
    money,
    result,
  };
}

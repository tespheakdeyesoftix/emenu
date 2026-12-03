import { computed, ref, watch, type Ref } from "vue";
import type {
  SaleFormContext,
  SaleFormDraft,
  SaleFormLine,
  SaleFormQuote,
} from "../saleForm";
import { saleMinorAmount } from "../saleForm";

export function saleTaxDefaults(taxes: SaleFormContext["taxes"] | undefined) {
  return {
    taxRuleId: taxes?.default_tax_rule_id || "",
    applyTax: Boolean(
      taxes &&
      (taxes.default_tax_rule_id
        ? taxes.tax_rules.some(
            (rule) =>
              rule.id === taxes.default_tax_rule_id &&
              rule.tax_mode !== "disabled",
          )
        : taxes.tax_mode !== "disabled" && taxes.tax_rate_bps > 0),
    ),
  };
}

export function useSaleFormAmounts(source: {
  draft: Ref<SaleFormDraft>;
  context: Ref<SaleFormContext | null>;
  quote: Ref<SaleFormQuote | null>;
  money: (value: number) => string;
  currency: Readonly<Ref<"USD" | "KHR">>;
  t: (key: string, values?: Record<string, string>) => string;
}) {
  const taxPopoverOpen = ref(false);
  const taxRules = computed(() =>
    (source.context.value?.taxes.tax_rules ?? []).filter(
      (rule) => rule.tax_mode !== "disabled",
    ),
  );
  const branchTaxRulesNeedingSetup = computed(() =>
    source.draft.value.profileId
      ? []
      : (source.context.value?.taxes.tax_rules ?? []).filter(
          (rule) => !["inclusive", "exclusive"].includes(rule.tax_mode),
        ),
  );
  const taxChoices = computed(() =>
    taxRules.value.map((rule) => ({ value: rule.id, label: rule.tax_name })),
  );
  const taxRulesDisabled = computed(() =>
    Boolean(
      source.context.value?.taxes.tax_rules.length && !taxRules.value.length,
    ),
  );
  const taxAvailable = computed(() =>
    Boolean(
      taxRules.value.length ||
      (source.context.value?.taxes.tax_mode &&
        source.context.value.taxes.tax_mode !== "disabled" &&
        source.context.value.taxes.tax_rate_bps > 0),
    ),
  );
  const taxPopoverChoices = computed(() => [
    { value: "none", label: source.t("saleForm.noTax") },
    ...taxChoices.value.map((choice) => ({
      ...choice,
      value: "rule:" + choice.value,
    })),
    ...branchTaxRulesNeedingSetup.value.map((rule) => ({
      value: "setup:" + rule.id,
      label: source.t("saleForm.taxRuleNeedsMode", { name: rule.tax_name }),
      disabled: true,
    })),
    ...(taxAvailable.value && !taxChoices.value.length
      ? [
          {
            value: "default",
            label: `${source.t("saleForm.defaultTax")} (${(source.context.value?.taxes.tax_rate_bps ?? 0) / 100}%)`,
          },
        ]
      : []),
  ]);
  const taxSelection = computed(() => {
    if (!source.draft.value.applyTax) return "none";
    const id =
      source.draft.value.taxRuleId ||
      source.context.value?.taxes.default_tax_rule_id;
    return id ? "rule:" + id : "default";
  });
  const selectedTaxRule = computed(() =>
    taxRules.value.find((rule) => rule.id === source.draft.value.taxRuleId),
  );
  const taxInclusive = computed(
    () =>
      source.draft.value.applyTax &&
      (selectedTaxRule.value?.tax_mode ??
        source.context.value?.taxes.tax_mode) === "inclusive",
  );
  const itemDiscountMinor = computed(
    () =>
      source.quote.value?.lines.reduce(
        (sum, line) => sum + (line.discount_minor || 0),
        0,
      ) ?? 0,
  );
  const billDiscountMinor = computed(() =>
    Math.max(
      0,
      (source.quote.value?.totals.discount_minor ?? 0) -
        itemDiscountMinor.value,
    ),
  );
  const billDiscountEligibleSubtotalMinor = computed(
    () => source.quote.value?.bill_discount_base_minor ?? null,
  );
  const noBillDiscountEligibleItems = computed(
    () => billDiscountEligibleSubtotalMinor.value === 0,
  );
  function setApplyTax(value: boolean) {
    if (value && !taxAvailable.value) return;
    source.draft.value.applyTax = value;
    if (value && !selectedTaxRule.value)
      source.draft.value.taxRuleId =
        taxRules.value.find(
          (rule) => rule.id === source.context.value?.taxes.default_tax_rule_id,
        )?.id ||
        taxRules.value[0]?.id ||
        "";
  }
  function selectTax(value: string) {
    if (value === "none") {
      setApplyTax(false);
    } else if (
      value === "default" &&
      taxAvailable.value &&
      !taxChoices.value.length
    ) {
      source.draft.value.taxRuleId = "";
      setApplyTax(true);
    } else if (value.startsWith("rule:")) {
      const rule = taxRules.value.find((rule) => rule.id === value.slice(5));
      if (!rule) return;
      source.draft.value.taxRuleId = rule.id;
      setApplyTax(true);
    }
  }
  function setTaxPopoverOpen(value: boolean) {
    taxPopoverOpen.value = value;
  }
  watch(source.draft, () => {
    taxPopoverOpen.value = false;
  });
  function lineDiscountLabel(line: SaleFormLine) {
    const quoted = source.quote.value?.lines.find(
      (entry) => entry.line_key === line.key,
    );
    const amount = quoted?.discount_minor;
    const parts: string[] = [];
    if (amount != null) parts.push(source.money(amount ? -amount : 0));
    else if (!line.discountBps) {
      const requested = saleMinorAmount(line.discount, source.currency.value);
      parts.push(source.money(requested ? -requested : 0));
    }
    if (line.discountBps) parts.push(`${line.discountBps / 100}%`);
    return parts.join(" · ");
  }
  return {
    taxChoices,
    branchTaxRulesNeedingSetup,
    taxPopoverChoices,
    taxSelection,
    taxPopoverOpen,
    setTaxPopoverOpen,
    selectTax,
    taxAvailable,
    taxRulesDisabled,
    taxInclusive,
    setApplyTax,
    itemDiscountMinor,
    billDiscountMinor,
    billDiscountEligibleSubtotalMinor,
    noBillDiscountEligibleItems,
    lineDiscountLabel,
  };
}

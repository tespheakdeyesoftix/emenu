import { computed } from "vue";
import {
  saleInputAmount,
  saleMinorAmount,
  type SaleFormCommission,
} from "../saleForm";
import { useSaleFormContext } from "./useSaleForm";

export function useSaleCommissionRate(
  props: Readonly<{ assignment: SaleFormCommission }>,
) {
  const { context, currency, money, t } = useSaleFormContext();
  const rates = computed(() => {
    const settings = context.value?.commission_rates;
    if (!settings || settings.currency !== currency.value) return [];
    return (
      [
        ["standard_rates", "standard_rate"],
        ["overtime_rates", "ot_rate"],
      ] as const
    ).flatMap(([section, rateType]) =>
      settings[section].map((rate) => ({
        ...rate,
        rateType,
        value: JSON.stringify([
          rateType,
          rate.label,
          rate.duration_min,
          rate.rate_minor,
        ]),
      })),
    );
  });
  const typeOptions = computed(() => [
    { value: "standard_rate", label: t("saleForm.standardCommission") },
    { value: "ot_rate", label: t("saleForm.overtimeCommission") },
  ]);
  const durationRates = computed(() =>
    rates.value.filter((rate) => rate.rateType === props.assignment.rateType),
  );
  const selectedDuration = computed(() => {
    if (props.assignment.durationMin == null) return "";
    const matching = durationRates.value.filter(
      (rate) => rate.duration_min === props.assignment.durationMin,
    );
    return (
      matching.find(
        (rate) =>
          rate.rate_minor != null &&
          rate.rate_minor ===
            saleMinorAmount(props.assignment.amount, currency.value),
      )?.value ?? "current"
    );
  });
  const durationOptions = computed(() => [
    ...(selectedDuration.value === "current"
      ? [
          {
            value: "current",
            label: t("portions.durationShort", {
              minutes: props.assignment.durationMin,
            }),
            description: t("saleForm.currentCommission"),
          },
        ]
      : []),
    ...durationRates.value.map((rate) => ({
      value: rate.value,
      label: t("portions.durationShort", { minutes: rate.duration_min }),
      description: `${rate.label} · ${rate.rate_minor == null ? "—" : money(rate.rate_minor)}`,
      disabled: rate.rate_minor == null,
    })),
  ]);
  function selectDuration(value: string | number | null | undefined) {
    const rate = durationRates.value.find((rate) => rate.value === value);
    if (!rate || rate.rate_minor == null) return;
    Object.assign(props.assignment, {
      rateType: rate.rateType,
      amount: saleInputAmount(rate.rate_minor, currency.value),
      durationMin: rate.duration_min,
    });
  }
  function selectType(value: string | number | null | undefined) {
    if (
      (value !== "standard_rate" && value !== "ot_rate") ||
      value === props.assignment.rateType
    )
      return;
    const duration = props.assignment.durationMin;
    props.assignment.rateType = value;
    const matching = durationRates.value.find(
      (rate) => rate.duration_min === duration && rate.rate_minor != null,
    );
    if (matching) selectDuration(matching.value);
    else {
      props.assignment.durationMin = null;
      props.assignment.amount = "";
    }
  }
  const hasConfiguredRates = computed(() => durationRates.value.length > 0);
  return {
    selectedDuration,
    typeOptions,
    durationOptions,
    selectType,
    selectDuration,
    hasConfiguredRates,
  };
}

export const spaCommissionPath = "/settings/spa-commission-rates";
export const spaCommissionSections = [
  "standard_rates",
  "overtime_rates",
] as const;
export type SpaCommissionSection = (typeof spaCommissionSections)[number];

export type SpaCommissionRate = {
  label: string;
  duration_min: number;
  rate_minor: number;
};

export type SpaCommissionRates = Record<
  SpaCommissionSection,
  SpaCommissionRate[]
>;
export type SpaCommissionCurrency = "USD" | "KHR";

export type SpaCommissionSettings = SpaCommissionRates & {
  branchId: string;
  currency: SpaCommissionCurrency;
  revision: string;
};

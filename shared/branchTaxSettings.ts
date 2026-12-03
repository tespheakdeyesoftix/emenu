import type { PosTaxRule } from "./posProfile";

export const branchTaxModes = ["inclusive", "exclusive"] as const;

export type BranchTaxSettings = {
  tax_rules: PosTaxRule[];
  default_tax_rule_id: string | null;
};
export type BranchTaxSettingsRecord = BranchTaxSettings & { revision: number };

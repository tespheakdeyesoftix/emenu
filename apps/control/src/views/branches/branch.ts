import type { BranchTaxSettingsRecord } from "../../../../../shared/branchTaxSettings";

export type BranchSummary = {
  id: string;
  name: string;
  slug: string;
  isDefault: number;
  isActive: number;
};
export type BranchInfo = BranchSummary & {
  address: string;
  phone: string;
  mapUrl: string;
};
export type BranchRecord = {
  branch: BranchInfo;
  tax_settings: BranchTaxSettingsRecord;
  information_revision: string;
};
export type BranchInformationDraft = Pick<
  BranchInfo,
  "name" | "phone" | "address"
>;

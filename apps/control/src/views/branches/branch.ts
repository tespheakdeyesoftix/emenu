import type { BranchTaxSettingsRecord } from "../../../../../shared/branchTaxSettings";
import type { PosFeatureSetting } from "../../../../../shared/posFeatureSetting";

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
  businessType: string;
  businessTypeGroup: string;
  latitude: number | null;
  longitude: number | null;
  orderRadiusMeters: number | null;
  enableSubmitOrder: number | null;
};
export type BranchRecord = {
  branch: BranchInfo;
  tax_settings: BranchTaxSettingsRecord;
  information_revision: string;
  pos_features?: PosFeatureSetting;
};
export type BranchInformationDraft = Pick<
  BranchInfo,
  "name" | "phone" | "address"
>;

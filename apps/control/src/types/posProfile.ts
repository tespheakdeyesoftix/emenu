import type { PaymentKind, PaymentTypeGroup, PosCurrency, ProfileConfigView } from "../../../../shared/posProfile";

export type PosProfile = {
  id: string;
  name: string;
  branch_id: string;
  branch_name: string;
  is_active: boolean;
  config: ProfileConfigView;
  pending_config: ProfileConfigView | null;
};

export type PosProfileUser = { id: string; name: string; email: string; role: "owner" | "manager" | "editor" };

type NamedOption = { id: string; name: string };
export type CatalogOption = NamedOption & { parent_id: string | null };
export type PosTableGroup = NamedOption & { branch_id: string };
export type PosPaymentOption = NamedOption & { kind: PaymentKind; payment_type_group?: PaymentTypeGroup | null; currency: PosCurrency | null };

export type PosProfileOptions = {
  delivery_companies?: import("../../../../shared/deliveryCompanies").DeliveryCompanyView[];
  document_series?: import("../../../../shared/managedDocumentSeries").ManagedDocumentSeries[];
  sale_types?: import("../../../../shared/saleTypes").SaleType[];
  branches: NamedOption[];
  table_groups: PosTableGroup[];
  categories: CatalogOption[];
  menus: CatalogOption[];
  payment_types: PosPaymentOption[];
  customers: NamedOption[];
  price_lists?: NamedOption[];
};

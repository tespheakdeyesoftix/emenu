import type { SaleDetail } from "./saleDetail";
export type InvoiceFormat = "a4" | "a5" | "tax";
export type InvoiceBusiness = {
  name: string;
  address: string;
  phone: string;
  email: string;
  logoUrl: string;
};
export type InvoiceSourceProps = {
  locale?: string;
  detail: SaleDetail;
  business: InvoiceBusiness;
};
export type InvoiceDocumentProps = InvoiceSourceProps & {
  format: InvoiceFormat;
};

export type InvoiceSnapshot = InvoiceSourceProps & {
  format: InvoiceFormat;
  locale: "en" | "km";
};

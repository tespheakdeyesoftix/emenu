export type PosProfileQuota = { active: number; limit: number | null };

export type PosCurrency = "USD" | "KHR";
export type PaymentKind = "cash" | "card" | "qr" | "other";

export const paymentKindByGroup = {
  Cash: "cash",
  "Credit Card": "card",
  Bank: "other",
  "QR Payment": "qr",
  "On Account": "other",
  FOC: "other",
  Other: "other",
} as const satisfies Record<string, PaymentKind>;

export type PaymentTypeGroup = keyof typeof paymentKindByGroup;
export const paymentTypeGroups = Object.keys(paymentKindByGroup) as PaymentTypeGroup[];
export const defaultPaymentRequiresCustomer = (group?: PaymentTypeGroup | null) =>
  group === "On Account" || group === "FOC";
export const defaultPaymentGroup: Record<PaymentKind, PaymentTypeGroup> = {
  cash: "Cash",
  card: "Credit Card",
  qr: "QR Payment",
  other: "Other",
};

export const posTaxModes = ["disabled", "inclusive", "exclusive"] as const;
export type PosTaxMode = (typeof posTaxModes)[number];

export type PosTaxRule = {
  id: string;
  tax_name: string;
  tax_mode: PosTaxMode;
  tax_1_name: string;
  tax_1_rate: number;
  calculate_tax_1_after_discount: boolean;
  tax_2_name: string;
  tax_2_rate: number;
  calculate_tax_2_after_adding_tax_1: boolean;
  calculate_tax_2_after_discount: boolean;
  tax_3_name: string;
  tax_3_rate: number;
  calculate_tax_3_after_adding_tax_1: boolean;
  calculate_tax_3_after_adding_tax_2: boolean;
  calculate_tax_3_after_discount: boolean;
};

export const posTableStatusColors = {
  vacant: "#2F7656",
  occupied: "#245EB2",
  bill_requested: "#B45309",
  hold: "#6B4AA0",
  booked: "#AE356C",
} as const;
export type PosTableStatus = keyof typeof posTableStatusColors;
export type PosTableStatusColors = Record<PosTableStatus, string>;
export const posTableStatuses = Object.keys(posTableStatusColors) as PosTableStatus[];

export const receiptBillFields = ["number","date","timeIn","timeOut","table","cashier","closedBy","customer","saleType","deliveryCompany","guests","note","currency","subtotal","discount","tax","tip","total"] as const;
export type ReceiptBillCell = {
  field: typeof receiptBillFields[number];
  label: string;
  label_align: "left" | "center" | "right";
  value_align: "left" | "center" | "right";
  stacked: boolean;
  format: "standard" | "dateTime" | "date" | "isoDate" | "time24" | "time12" | "amountOnly" | "currencyCode" | "grouped";
};

export type ReceiptSettings = {
    template_id: "pos_receipt";
    template_name?: string;
    product_language?: "default" | "en" | "km";
    paper_mm: 58 | 80;
    header_font: "noto_khmer" | "kh_muol";
    heading: string;
    business_name_km?: string;
    business_name_en?: string;
    show_business_name?: boolean;
    khmer_size_pt?: number | null;
    draft_title?: string;
    paid_title?: string;
    title_font?: "noto_khmer" | "battambang" | "kh_muol";
    title_size_pt?: number | null;
    show_logo?: boolean;
    logo_url?: string | null;
    summary_margin_percent?: number;
    summary_labels?: Partial<Record<"subtotal" | "discount" | "billDiscount" | "tip" | "total" | "secondaryTotal" | "payment" | "change" | "exchangeRate", string>>;
    show_secondary_total?: boolean;
    total_divider_top?: boolean;
    total_divider_bottom?: boolean;
    show_exchange_rate?: boolean;
    rate_in_secondary_currency?: boolean;
    show_bill_note?: boolean;
    receipt_number_code?: "none" | "barcode" | "qr";
    bank_qr_url?: string | null;
    bank_qr_width_mm?: number | null;
    bank_qr_height_mm?: number | null;
    logo_position?: "top" | "left";
    logo_width_mm?: number | null;
    logo_height_mm?: number | null;
    address?: string;
    phone?: string;
    vatin?: string;
    bill_info?: {equal_label_widths?: boolean; cells: (ReceiptBillCell | null)[][]; column_widths?: [number, number, number]};
    items?: {
      titles?: Partial<Record<"number" | "description" | "quantity" | "price" | "discount" | "amount", string>>;
      widths?: Partial<Record<"number" | "description" | "quantity" | "price" | "discount" | "amount", number>>;
      header_background?: boolean;
      header_border_top?: boolean;
      header_border_bottom?: boolean;
      item_divider?: boolean;
      header_font?: "noto_khmer" | "battambang" | "kh_muol";
      item_font?: "noto_khmer" | "battambang" | "kh_muol";
      header_size_pt?: number | null;
      item_size_pt?: number | null;
      hidden_columns?: ("number" | "discount")[];
      hidden_details?: ("code" | "modifiers" | "note" | "free")[];
    };
    footer: string;
    request_bill_copies: number;
    close_sale_copies: number;
  };

export type ProfileConfig = Partial<import("./workingDayLimits").WorkingDayTimeSettings> & {
  telegram_notifications?: import("./posProfileTelegram").PosProfileTelegramSettings;
  customer_display?: import('./customerDisplay').CustomerDisplaySettings;
  currency_rounding_enabled?: boolean;
  pos_receipt?: ReceiptSettings & {variants?: ReceiptSettings[]; variants_version?: number};
  working_day_series_id?: string | null;
  cashier_shift_series_id?: string | null;
  sale_series_id?: string | null;
  allow_close_working_day?: boolean;
  sale_document_number_on?: "print_bill" | "close_order";
  working_day_enabled: boolean;
  cashier_shift_enabled: boolean;
  show_cash_float_closing_amount?: boolean;
  accept_online_order?: boolean;
  table_mode: "disabled" | "optional" | "required";
  table_group_ids?: string[] | null;
  prompt_guest_cover?: boolean;
  table_status_colors?: PosTableStatusColors;
  catalog_mode: "menu" | "category";
  selected_ids: string[] | null;
  default_menu_id: string | null;
  default_price_list_id?: string | null;
  default_sale_type?: string;
  default_delivery_company?: string | null;
  allowed_sale_types?: string[] | null;
  payment_types: {
    id: string;
    currency: PosCurrency;
    allow_cash_float?: boolean;
    require_customer?: boolean;
  }[];
  default_payment_type_id: string;
  default_customer_id: string;
  tax_mode: PosTaxMode;
  tax_rate_bps: number;
  tax_rules: PosTaxRule[];
  default_tax_rule_id: string | null;
};

export type ProfileConfigView = ProfileConfig & {
  default_sale_type: string;
  default_delivery_company: string | null;
  allowed_sale_types: string[] | null;
  show_cash_float_closing_amount: boolean;
  accept_online_order: boolean;
  default_tax_rule: PosTaxRule | null;
};

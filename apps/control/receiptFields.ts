type Examples = Record<string, [meaning: string, example: string]>;

function fields(prefix: string, definitions: Examples) {
  return Object.entries(definitions).map(([key, [meaning, example]]) => ({
    path: prefix + "." + key,
    meaning,
    example,
  }));
}

const amounts: Examples = {
  subtotal_minor: [
    "Subtotal before discount and tax, in minor currency units.",
    "500",
  ],
  discount_minor: ["Discount amount in minor units.", "0"],
  tax_1_amount: ["Tax level 1 amount in minor units.", "50"],
  tax_2_amount: ["Tax level 2 amount in minor units.", "0"],
  tax_3_amount: ["Tax level 3 amount in minor units.", "0"],
  tax_minor: ["Total tax in minor units.", "50"],
  total_tax_amount: ["Sum of the three tax levels, in minor units.", "50"],
  total_minor: ["Final amount in minor units.", "550"],
  total_amount: [
    "Calculated subtotal less discount plus tax, in minor units.",
    "550",
  ],
};

export const saleFields = fields("sale", {
  id: ["Sale identifier.", "sale_1042"],
  document_number: ["Issued document number.", "INV-1042"],
  business_id: ["Business that owns the sale.", "biz_cafe"],
  branch_id: ["Branch identifier.", "branch_main"],
  profile_id: ["Register profile identifier.", "profile_front"],
  working_day_id: ["Working day identifier when enabled.", "day_24"],
  shift_id: ["Cashier shift identifier when enabled.", "shift_pm"],
  reverses_sale_id: ["Original sale on a reversal.", ""],
  reversed_by_sale_id: ["Sale reversing this document.", ""],
  revision: ["Saved sale revision.", "2"],
  business_date: ["Posting date in the business timezone.", "2026-11-24"],
  status: ["Sale status: open, submitted, bill_requested, paid or cancelled. A closed, settled sale uses paid.", "paid"],
  currency: ["ISO code for the sale currency.", "USD"],
  secondary_exchange_rate: [
    "Secondary currency units per base currency unit.",
    "4000",
  ],
  tax_mode: ["Tax calculation mode for this sale.", "exclusive"],
  tax_rate_bps: ["Tax rate in basis points. 100 equals 1%.", "1000"],
  ...amounts,
  tip_minor: ["Tip in minor units.", "0"],
  table_id: ["Dining table identifier.", "table_a12"],
  table_code: ["Dining table code.", "A12"],
  table_label: ["Dining table display label.", "Patio A12"],
  guest_cover: ["Number of guests.", "2"],
  customer_id: ["Customer identifier.", "customer_walk_in"],
  customer_name: ["Customer name recorded on the sale.", "Walk-in"],
  note: ["Sale note.", "Takeaway"],
  reason: ["Cancellation or reversal reason, when recorded.", ""],
  created_at: ["Creation timestamp.", "2026-11-24T07:25:00Z"],
  created_by: ["User who created the sale.", "user_dara"],
  updated_at: ["Last update timestamp.", "2026-11-24T07:30:00Z"],
  updated_by: ["User who last updated the sale.", "user_dara"],
  settled_at: ["Settlement timestamp.", "2026-11-24T07:30:00Z"],
  settled_by: ["User who settled the sale.", "user_dara"],
  additional_table_bill: [
    "Whether this is an additional bill on the table.",
    "false",
  ],
  split_root_id: ["Root sale identifier for a split.", ""],
  split_rounding_minor: ["Split rounding adjustment in minor units.", "0"],
  bill_discount_amount_minor: [
    "Amount attributable to the bill-level discount.",
    "0",
  ],
  receipt_json: [
    "Saved receipt snapshot. Serialize the sale API receipt object as JSON.",
    '{"branch_name":"Main"}',
  ],
  tax_rule_json: [
    "Saved tax rule. Serialize the sale API tax_rule object as JSON.",
    '{"tax_name":"VAT"}',
  ],
  bill_discount_json: [
    "Saved discount. Serialize the sale API bill_discount object as JSON.",
    "",
  ],
  subtotal: ["Formatted subtotal.", "$5.00"],
  tax: ["Formatted tax.", "$0.50"],
  discount: ["Formatted discount.", "$0.00"],
  total: ["Formatted sale total.", "$5.50"],
});
export const productFields = fields("product", {
  id: ["Sale line identifier.", "line_1"],
  sale_id: ["Parent sale identifier.", "sale_1042"],
  line_number: ["Position on the bill.", "1"],
  line_key: ["Stable order line key.", "orderline_1"],
  product_id: ["Catalog product identifier.", "coffee"],
  product_code: ["Product code.", "C01"],
  product_name: ["Product name recorded on this line.", "កាហ្វេទឹកដោះគោ"],
  portion_id: ["Selected portion identifier.", "normal"],
  portion_name: ["Selected portion name.", "Normal"],
  category_id: ["Recorded category identifier.", "drinks"],
  category_name: ["Recorded category name.", "Drinks"],
  price_list_id: ["Applied price list identifier.", "standard"],
  quantity: ["Quantity ordered.", "2"],
  unit_price_minor: ["Billed unit price in minor units.", "250"],
  base_price_override_minor: ["Manual base price before modifiers.", ""],
  ...amounts,
  note: ["Kitchen or line note.", "Less ice"],
  modifiers_json: [
    "Selected modifier snapshots. Serialize the API line modifiers array as JSON.",
    '[{"id":"oat","group_id":"milk","label_en":"Oat milk","price_minor":0}]',
  ],
  is_free: ["Whether the line was marked free.", "false"],
  free_reason: ["Recorded reason for making the line free.", ""],
  price_change_reason: ["Reason for a manual price.", ""],
  discount_bps: ["Line discount in basis points.", "0"],
  discount_note: ["Line discount note.", ""],
  status: ["Order line status.", "submitted"],
  order_session: [
    "Identifier shared by the lines in an order batch.",
    "order_batch_1",
  ],
  ordered_at: ["Time this line was ordered.", "2026-11-24T07:25:00Z"],
  ordered_by: ["Ordering user's identifier.", "user_dara"],
  ordered_by_name: ["Ordering user's name.", "Dara"],
  void_reason: ["Reason for voiding the line.", ""],
});
export const paymentFields = fields("payment", {
  id: ["Payment line identifier.", "pay_1"],
  sale_id: ["Parent sale identifier.", "sale_1042"],
  line_number: ["Payment line position.", "1"],
  payment_type_id: ["Configured payment type identifier.", "cash_usd"],
  payment_type_name: ["Configured tender name.", "Cash"],
  payment_kind: ["Payment group.", "cash"],
  currency: ["Tender currency.", "USD"],
  entry_type: ["Tender, change, or reversal.", "tender"],
  amount_minor: [
    "Signed payment in minor units of the tender currency.",
    "600",
  ],
  amount: ["Formatted payment in the tender currency.", "$6.00"],
  reference: ["Payment reference when supplied.", ""],
  reverses_payment_id: ["Payment reversed by this entry.", ""],
});
export const contextFields = [
  ...fields("assets", {
    print_logo_url: ["Shared print logo for this POS profile. A logo_mm block uses this image when available.", ""],
  }),
  ...["working_day", "cashier_shift"].flatMap((prefix) =>
    fields(prefix, {
      opened_by_name: ["Name of the user who opened this record.", "Dara"],
      closed_by_name: ["Name of the user who closed this record.", ""],
    }),
  ),
  ...fields("business", {
    name_km: ["Khmer business name.", "ហាងកាហ្វេអង្គរ"],
    name_en: ["English business name.", "Angkor Café"],
    contact: ["Contact line for this location.", "Phnom Penh · 012 000 000"],
    vattin: ["Business VAT registration number.", "SAMPLE-001"],
    logo_url: ["Business logo URL. Use logo_mm to print the image.", ""],
    id: ["Business identifier.", "biz_cafe"],
    name: ["Registered business name.", "Angkor Café"],
    timezone: ["Business timezone.", "Asia/Phnom_Penh"],
    currency: ["Business currency.", "USD"],
    secondary_currency: ["Secondary currency.", "KHR"],
    secondary_exchange_rate: ["Business exchange rate.", "4000"],
  }),
  ...fields("bill", {
    number: ["Displayed bill number.", "INV-1042"],
    table: ["Table code.", "A12"],
    date: ["Localized bill date and time.", "24 Nov · 14:30"],
    cashier: ["Cashier name.", "Dara"],
  }),
  ...fields("printer", {
    name: ["Destination printer used for this job.", "Hot Kitchen"],
  }),
  ...fields("label", {
    index: ["One-based unit index on stickers.", "1"],
    total: ["Total units across the order on stickers.", "3"],
  }),
  ...fields("profile", {
    id: ["Current POS profile ID.", "profile_front"],
    name: ["Current POS profile name.", "Front desk"],
    branch_id: ["Profile branch ID.", "branch_main"],
    branch_name: ["Profile branch name.", "Main"],
  }),
  ...fields("operator", {
    id: ["Current operator ID.", "user_dara"],
    name: ["Current operator display name.", "Dara"],
    role: ["Current operator business role.", "manager"],
  }),
  ...fields("working_day", {
    id: ["Current working day ID.", "day_24"],
    document_number: ["Working day document number.", "WD-24"],
    branch_id: ["Operating branch ID.", "branch_main"],
    business_date: ["Working day posting date.", "2026-11-24"],
    timezone: ["Working day timezone.", "Asia/Phnom_Penh"],
    base_currency: ["Base currency at opening.", "USD"],
    opened_at: ["Day opening timestamp.", "2026-11-24T00:00:00Z"],
    opened_by: ["User who opened the day.", "user_dara"],
    closed_at: ["Day closing timestamp.", ""],
    closed_by: ["User who closed the day.", ""],
  }),
  ...fields("cashier_shift", {
    id: ["Current shift ID.", "shift_pm"],
    document_number: ["Shift document number.", "SH-24"],
    branch_id: ["Shift branch.", "branch_main"],
    profile_id: ["Shift register profile.", "profile_front"],
    working_day_id: ["Shift working day.", "day_24"],
    opened_at: ["Shift opening timestamp.", "2026-11-24T06:00:00Z"],
    opened_by: ["User who opened the shift.", "user_dara"],
    closed_at: ["Shift closing timestamp.", ""],
    closed_by: ["User who closed the shift.", ""],
    activity_revision: ["Shift activity revision.", "2"],
    base_currency: ["Opening base currency.", "USD"],
    exchange_rate: ["Opening exchange rate.", "4000"],
    note: ["Shift note.", ""],
  }),
  ...fields("sale.receipt", {
    business_name: ["Historical business name.", "Angkor Café"],
    branch_name: ["Historical branch name.", "Main"],
    profile_name: ["Historical register name.", "Front desk"],
    copies: ["Receipt copy count.", "1"],
    tax_rule_id: ["Selected tax rule ID.", "vat"],
    posting_date: ["Explicit posting date.", "2026-11-24"],
    table_label: ["Snapshot table label.", "Patio A12"],
    cancel_print_reason: ["Reason for cancelling bill printing.", ""],
  }),
  ...fields("sale.receipt.template", {
    title: ["Historical receipt title.", "Receipt"],
    footer: ["Historical receipt footer.", "Thank you"],
    show_tax: ["Historical show-tax setting.", "true"],
  }),
  ...fields("sale.bill_discount", {
    amount_minor: ["Fixed bill discount in minor units.", ""],
    percent_bps: ["Percentage bill discount in basis points.", ""],
    note: ["Bill discount reason.", ""],
  }),
  ...fields("sale.tax_rule", {
    id: ["Tax rule ID.", "vat"],
    tax_name: ["Tax rule name.", "VAT"],
    tax_mode: ["Tax rule mode.", "exclusive"],
  }),
  ...[1, 2, 3].flatMap((n) =>
    fields("sale.tax_rule", {
      ["tax_" + n + "_name"]: [
        "Tax level " + n + " name.",
        n === 1 ? "VAT" : "",
      ],
      ["tax_" + n + "_rate"]: [
        "Tax level " + n + " percentage.",
        n === 1 ? "10" : "0",
      ],
      ["calculate_tax_" + n + "_after_discount"]: [
        "Apply level " + n + " tax after discount.",
        "true",
      ],
      ...Object.fromEntries(
        Array.from({ length: n - 1 }, (_, i) => [
          "calculate_tax_" + n + "_after_adding_tax_" + (i + 1),
          ["Include the earlier tax in this level’s base.", "false"],
        ]),
      ),
    }),
  ),
];
export function sampleValues(list: typeof saleFields) {
  return Object.fromEntries(list.map((f) => [f.path, f.example]));
}

import {
  emptySaleLine,
  saleInputAmount,
  type SaleFormDraft,
  type SaleFormRecord,
} from "./saleForm";

export function emptySaleDraft(): SaleFormDraft {
  return {
    attachments: [],
    newComments: [],
    documentSeriesId: "",
    documentNumber: "",
    branchId: "",
    profileId: "",
    workingDayId: "",
    shiftId: "",
    customerId: "",
    tableId: "",
    saleType: "",
    deliveryCompany: "",
    postingDate: "",
    guests: "",
    taxRuleId: "",
    applyTax: false,
    billDiscountMode: "none",
    billDiscountValue: 0,
    billDiscountNote: "",
    note: "",
    lines: [emptySaleLine()],
    payments: [],
  };
}
export function saleDraftFromRecord(saved: SaleFormRecord): SaleFormDraft {
  return {
    ...emptySaleDraft(),
    attachments: (saved.activity?.attachments ?? []).map((file) => ({
      ...file,
    })),
    documentSeriesId: saved.document_series_id || "",
    documentNumber: saved.document_number || "",
    branchId: saved.branch_id,
    profileId: saved.profile_id || "",
    workingDayId: saved.working_day_id || "",
    shiftId: saved.shift_id || "",
    customerId: saved.customer_id,
    tableId: saved.table_id || "",
    saleType: saved.sale_type,
    deliveryCompany: saved.delivery_company || "",
    postingDate: saved.business_date,
    guests: saved.guest_cover ?? "",
    taxRuleId: saved.receipt.tax_rule_id || "",
    applyTax:
      saved.receipt.apply_tax ??
      (saved.tax_mode !== undefined
        ? saved.tax_mode !== "disabled"
        : Boolean(saved.receipt.tax_rule_id)),
    note: saved.note || "",
    billDiscountMode: saved.bill_discount
      ? saved.bill_discount.percent_bps != null
        ? "percent"
        : "amount"
      : "none",
    billDiscountValue: saved.bill_discount
      ? saved.bill_discount.percent_bps != null
        ? saved.bill_discount.percent_bps / 100
        : saleInputAmount(saved.bill_discount.amount_minor ?? 0, saved.currency)
      : 0,
    billDiscountNote: saved.bill_discount?.note || "",
    lines: saved.lines.map((line, index) => ({
      ...emptySaleLine(),
      key: line.line_key || `legacy_${index + 1}`,
      productId: line.product_id,
      productName: line.product_name,
      productCode: line.product_code,
      portionId: line.portion_id || "",
      portionName: line.portion_name,
      requireSelectEmployee: Boolean(line.require_select_employee),
      serviceDurationMin: line.service_duration_min ?? null,
      commissions: line.commissions?.map((commission) => ({
        employeeId: commission.employee_id,
        employeeName: commission.employee_name || "",
        rateType: commission.rate_type,
        amount: saleInputAmount(commission.rate, saved.currency),
        durationMin:
          commission.duration_min ?? line.service_duration_min ?? null,
        note: commission.note,
      })),
      unit: line.unit || "",
      quantity: line.quantity,
      price: saleInputAmount(
        line.base_price_override_minor ??
          Math.max(
            0,
            line.unit_price_minor -
              line.modifiers.reduce(
                (sum, option) => sum + option.price_minor,
                0,
              ),
          ),
        saved.currency,
      ),
      basePriceOverride: line.base_price_override_minor,
      priceListId: line.price_list_id,
      modifierIds: line.modifiers.map((option) => option.id),
      discount: saleInputAmount(line.discount_minor, saved.currency),
      discountBps: line.discount_bps,
      discountMode: line.discount_bps != null ? "percent" : "amount",
      discountPercent: line.discount_bps != null ? line.discount_bps / 100 : 0,
      discountNote: line.discount_note || "",
      note: line.note || "",
      priceReason: line.price_change_reason || "",
      isFree: Boolean(line.is_free),
      freeReason: line.free_reason || "",
      orderedAt: line.ordered_at,
      orderSession: line.order_session,
    })),
  };
}
export function cloneSaleDraft(
  source: SaleFormDraft,
  today: string,
): SaleFormDraft {
  return {
    ...source,
    attachments: [],
    newComments: [],
    documentNumber: "",
    lines: source.lines.map((line) => ({
      ...line,
      key: crypto.randomUUID(),
      modifierIds: [...line.modifierIds],
      commissions: line.commissions?.map((row) => ({ ...row })),
      orderedAt: undefined,
      orderSession: undefined,
    })),
    postingDate: today,
    workingDayId: "",
    shiftId: "",
    payments: [],
  };
}

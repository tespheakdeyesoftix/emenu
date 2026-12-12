import {
  computed,
  inject,
  onScopeDispose,
  provide,
  ref,
  watch,
  type InjectionKey,
} from "vue";
import { useI18n } from "vue-i18n";
import { toast } from "frappe-ui";
import { useAdminStore } from "../../../stores/admin";
import { formatPosAmount } from "../../../utils/currency";
import {
  emptySaleLine,
  saleLinePayload,
  saleMinorAmount,
  validSaleLine,
  validSaleDate,
  type SaleFormContext,
  type SaleFormLine,
  type SaleFormOptions,
  type SaleFormQuote,
  type SaleFormRecord,
} from "../saleForm";
import {
  emptySaleDraft,
  saleDraftFromRecord,
  cloneSaleDraft,
} from "../saleFormDraft";
import { saleFormApi } from "../services/saleFormApi";
import { useSaleItems } from "./useSaleItems";
import { useSaleItemEditor } from "./useSaleItemEditor";
import { useSalePayments } from "./useSalePayments";
import { useSaleFormChoices } from "./useSaleFormChoices";
import { useSaleQuote } from "./useSaleQuote";
import { useSaleDocumentDuplicates } from "./useSaleDocumentDuplicates";
import { useSaleFormPrint } from "./useSaleFormPrint";
import { useSaleFormLayout } from "./useSaleFormLayout";
import { saleTaxDefaults, useSaleFormAmounts } from "./useSaleFormAmounts";
import { useSaleBillDiscount } from "./useSaleBillDiscount";
import { useSaleActivity } from "./useSaleActivity";

export type SaleFormProps = { saleId?: string; open?: boolean; startWithPayment?: boolean };
const formKey: InjectionKey<ReturnType<typeof useSaleForm>> =
  Symbol("sale-form");
export function useSaleFormContext() {
  const form = inject(formKey);
  if (!form) throw new Error("Sale form provider is missing");
  return form;
}
export function useSaleForm(
  props: Readonly<SaleFormProps>,
  emit: { (event: "close"): void; (event: "saved", id: string): void },
) {
  const { t, locale } = useI18n();
  const store = useAdminStore(),
    api = saleFormApi(store);
  const draft = ref(emptySaleDraft());
  const options = ref<SaleFormOptions>({
    document_series: [],
    branches: [],
    profiles: [],
    customers: [],
  });
  const context = ref<SaleFormContext | null>(null),
    record = ref<SaleFormRecord | null>(null);
  const loading = ref(false),
    contextLoading = ref(false),
    saving = ref(false);
  const printLoading = ref(false),
    linkedSaleId = ref("");
  const openPaymentOnLoad = ref(false);
  const error = ref(""),
    saveError = ref(""),
    discardOpen = ref(false),
    initial = ref("");
  const branchTaxEditorOpen = ref(false),
    branchTaxError = ref("");
  const canManageBranchTax = computed(
    () =>
      !draft.value.profileId &&
      store.accessibleControlPages?.includes("branches") &&
      !store.isReadOnly,
  );
  const quote = ref<SaleFormQuote | null>(null);
  let loadRequest: AbortController | undefined,
    contextRequest: AbortController | undefined;
  let lastSave = { body: "", key: "" };
  const scope = computed(() => ({
    branchId: draft.value.branchId,
    profileId: draft.value.profileId,
  }));
  const editing = computed(() => Boolean(record.value));
  const currency = computed(
    () =>
      record.value?.currency ??
      context.value?.currency ??
      store.business.currency,
  );
  const items = useSaleItems(draft, currency);
  const activity = useSaleActivity(draft, record);
  const itemEditor = useSaleItemEditor(draft, currency, api, scope);
  const payments = useSalePayments(draft, context, quote, currency, record);
  const layout = useSaleFormLayout({ draft, options, context });
  const choices = useSaleFormChoices(draft, options, context, t);
  const billDiscount = useSaleBillDiscount(draft, currency);
  const amounts = useSaleFormAmounts({
    t,
    draft,
    context,
    quote,
    money,
    currency,
  });
  const reference = computed(
    () => draft.value.documentNumber.trim() || t("saleForm.newReference"),
  );
  const documentSeriesChoices = computed(() => [
    { value: "", label: t("saleForm.defaultNumbering") },
    ...(options.value.document_series ?? []).map((series) => ({
      value: series.id,
      label: series.name,
    })),
  ]);
  const title = computed(() => {
    if (props.startWithPayment) return t("saleForm.recordPayment");
    return t(editing.value ? "saleForm.editTitle" : "saleForm.newTitle");
  });
  const editable = computed(
    () =>
      !record.value ||
      (!record.value.reverses_sale_id &&
        (["open", "submitted"].includes(record.value.status) ||
          (record.value.origin === "admin" && record.value.status === "paid"))),
  );
  const blocked = computed(() =>
    !editable.value
      ? t("saleForm.notEditable")
      : (context.value?.unavailable ?? ""),
  );
  const disabled = computed(
    () =>
      saving.value ||
      activity.uploadingAttachments.value ||
      printLoading.value ||
      contextLoading.value ||
      Boolean(blocked.value),
  );
  const selectedLines = computed(() =>
    draft.value.lines.filter((line) => line.productId),
  );
  const linesValid = computed(
    () =>
      selectedLines.value.length > 0 &&
      selectedLines.value.every((line) => validSaleLine(line, currency.value)),
  );
  const fieldsValid = computed(
    () =>
      Boolean(
        draft.value.branchId &&
        draft.value.customerId &&
        draft.value.saleType &&
        draft.value.postingDate,
      ) &&
      validSaleDate(draft.value.postingDate) &&
      (draft.value.saleType !== "delivery" ||
        Boolean(draft.value.deliveryCompany)) &&
      draft.value.documentNumber.trim().length <= 120 &&
      !/[\u0000-\u001f\u007f]/.test(draft.value.documentNumber) &&
      (draft.value.guests === "" ||
        (Number.isInteger(Number(draft.value.guests)) &&
          Number(draft.value.guests) >= 1 &&
          Number(draft.value.guests) <= 1000)),
  );
  const financialPayload = computed(() => ({
    document_number: draft.value.documentNumber.trim() || null,
    document_series_id: draft.value.documentSeriesId || null,
    branch_id: draft.value.branchId,
    profile_id: draft.value.profileId || null,
    working_day_id: draft.value.workingDayId || null,
    shift_id: draft.value.shiftId || null,
    ...(record.value ? { revision: record.value.revision } : {}),
    lines: selectedLines.value.map((line) =>
      saleLinePayload(line, currency.value),
    ),
    customer_id: draft.value.customerId,
    table_id: draft.value.tableId || null,
    sale_type: draft.value.saleType,
    delivery_company:
      draft.value.saleType === "delivery"
        ? draft.value.deliveryCompany || null
        : null,
    posting_date: draft.value.postingDate,
    guest_cover: draft.value.guests === "" ? null : Number(draft.value.guests),
    note: draft.value.note || null,
    apply_tax: draft.value.applyTax,
    tax_rule_id: draft.value.applyTax ? draft.value.taxRuleId || null : null,
    bill_discount: billDiscount.billDiscountPayload.value,
    payments: draft.value.payments.map((payment) => ({
      id: payment.key,
      payment_type_id: payment.paymentTypeId,
      currency: payment.currency,
      amount_minor: saleMinorAmount(payment.amount, payment.currency),
      payment_date: payment.paymentDate,
      reference: payment.reference || null,
    })),
  }));
  const payload = computed(() => ({
    ...financialPayload.value,
    activity: activity.activityPayload.value,
  }));
  const ready = computed(
    () =>
      !loading.value &&
      !contextLoading.value &&
      Boolean(context.value) &&
      linesValid.value &&
      billDiscount.billDiscountValid.value &&
      payments.paymentsValid.value &&
      !blocked.value,
  );
  const quoteState = useSaleQuote({
    api,
    scope,
    payload: financialPayload,
    record,
    ready,
    quote,
    failedMessage: () => t("saleForm.quoteFailed"),
  });
  const canSave = computed(
    () =>
      !disabled.value &&
      !payments.paymentEditorOpen.value &&
      ready.value &&
      fieldsValid.value &&
      activity.activityValid.value &&
      Boolean(quote.value) &&
      !quoteState.quoteLoading.value &&
      !quoteState.quoteError.value,
  );
  const paymentStatus = computed(() => {
    const saved = record.value?.payment_status ?? "unpaid";
    return props.startWithPayment ? saved : (quote.value?.payment_status ?? saved);
  });
  const recordingPayment = computed(
    () => props.startWithPayment && draft.value.payments.length > 0,
  );
  const closesSale = computed(
    () => recordingPayment.value && quote.value?.payment_status === "paid",
  );
  watch(
    () => openPaymentOnLoad.value && canSave.value,
    (ready) => {
      if (!ready) return;
      openPaymentOnLoad.value = false;
      if (record.value?.origin === "admin" && quote.value?.balance_minor)
        payments.addPayment();
    },
  );
  const snapshot = () => JSON.stringify(payload.value);
  const dirty = computed(
    () => Boolean(initial.value) && snapshot() !== initial.value,
  );
  const numbering = useSaleDocumentDuplicates({
    number: computed(() => draft.value.documentNumber),
    excludeId: computed(() => record.value?.id || ""),
    initial: computed(() =>
      record.value &&
      record.value.document_number === draft.value.documentNumber.trim()
        ? {
            duplicate_sales: record.value.duplicate_sales ?? [],
            duplicate_count: record.value.duplicate_count ?? 0,
          }
        : null,
    ),
    request: api.duplicateNumbers,
  });
  function money(value: number) {
    return formatPosAmount(value, currency.value);
  }
  function paymentMoney(value: number, paymentCurrency: "USD" | "KHR") {
    return formatPosAmount(value, paymentCurrency);
  }
  function localized(value: {
    label_km?: string;
    label_en?: string;
    label_zh?: string;
    name?: string;
  }) {
    return (
      (locale.value === "km" ? value.label_km : value.label_en) ||
      value.label_en ||
      value.label_km ||
      value.label_zh ||
      value.name ||
      ""
    );
  }
  function lineQuote(line: SaleFormLine) {
    return quote.value?.lines.find((item) => item.line_key === line.key);
  }
  async function loadContext(reset: boolean) {
    contextRequest?.abort();
    context.value = null;
    contextLoading.value = false;
    if (!draft.value.branchId) return;
    const controller = new AbortController();
    contextRequest = controller;
    contextLoading.value = true;
    try {
      const result = await api.context(scope.value, controller.signal);
      if (controller.signal.aborted) return;
      context.value = result;
      if (!result.tables.length) {
        draft.value.tableId = "";
        draft.value.guests = "";
      }
      if (reset)
        Object.assign(draft.value, {
          customerId:
            result.config.default_customer_id || draft.value.customerId,
          postingDate: result.business_date,
          saleType:
            result.config.default_sale_type || result.sale_types[0]?.code || "",
          deliveryCompany: result.config.default_delivery_company || "",
          ...saleTaxDefaults(result.taxes),
          documentSeriesId:
            draft.value.documentSeriesId ||
            result.config.sale_series_id ||
            options.value.document_series?.[0]?.id ||
            "",
        });
    } catch (cause) {
      if (!controller.signal.aborted) throw cause;
    } finally {
      if (!controller.signal.aborted) contextLoading.value = false;
    }
  }
  async function changeBranch(branchId: string) {
    if (editing.value || saving.value || branchId === draft.value.branchId)
      return;
    itemEditor.closeItemEditor();
    Object.assign(draft.value, {
      branchId,
      profileId: "",
      tableId: "",
      guests: "",
      workingDayId: "",
      shiftId: "",
      lines: [emptySaleLine()],
      payments: [],
    });
    try {
      await loadContext(true);
    } catch (cause) {
      error.value =
        cause instanceof Error ? cause.message : t("saleForm.loadFailed");
    }
  }
  function openBranchTaxSettings() {
    if (disabled.value || !canManageBranchTax.value) return;
    amounts.setTaxPopoverOpen(false);
    branchTaxEditorOpen.value = true;
  }
  async function refreshBranchTaxSettings() {
    branchTaxError.value = "";
    try {
      await loadContext(false);
    } catch (cause) {
      branchTaxError.value =
        cause instanceof Error ? cause.message : t("saleForm.loadFailed");
    }
  }
  async function changeProfile(profileId: string) {
    if (saving.value || profileId === draft.value.profileId) return;
    draft.value.profileId = profileId;
    draft.value.shiftId = "";
    try {
      await loadContext(false);
      Object.assign(draft.value, saleTaxDefaults(context.value?.taxes));
    } catch (cause) {
      error.value =
        cause instanceof Error ? cause.message : t("saleForm.loadFailed");
    }
  }
  function changeWorkingDay(dayId: string) {
    draft.value.workingDayId = dayId;
    draft.value.shiftId = "";
    const day = context.value?.working_days.find((day) => day.id === dayId);
    if (day) draft.value.postingDate = day.business_date;
  }
  function changeShift(shiftId: string) {
    draft.value.shiftId = shiftId;
    const shift = context.value?.cashier_shifts.find(
      (shift) => shift.id === shiftId,
    );
    if (shift?.working_day_id) {
      draft.value.workingDayId = shift.working_day_id;
      const day = context.value?.working_days.find(
        (day) => day.id === shift.working_day_id,
      );
      if (day) draft.value.postingDate = day.business_date;
    }
  }
  function hydrate(saved: SaleFormRecord) {
    const products = new Map(
      draft.value.lines.map((line) => [line.key, line.product]),
    );
    record.value = saved;
    draft.value = saleDraftFromRecord(saved);
    draft.value.lines.forEach((line) => {
      line.product = products.get(line.key);
    });
    initial.value = snapshot();
  }
  async function load() {
    loadRequest?.abort();
    contextRequest?.abort();
    initial.value = "";
    error.value = "";
    saveError.value = "";
    record.value = null;
    context.value = null;
    quote.value = null;
    openPaymentOnLoad.value = Boolean(props.startWithPayment);
    if (props.open === false) return;
    const controller = new AbortController();
    loadRequest = controller;
    loading.value = true;
    draft.value = emptySaleDraft();
    try {
      const [choices, saved] = await Promise.all([
        api.options(controller.signal),
        props.saleId
          ? api.record(props.saleId, controller.signal)
          : Promise.resolve(null),
      ]);
      if (controller.signal.aborted) return;
      options.value = choices;
      if (saved) hydrate(saved);
      else
        Object.assign(draft.value, {
          branchId: store.preferredBranchId(choices.branches),
          customerId:
            choices.customers.find((customer) => customer.is_walk_in)?.id || "",
        });
      await loadContext(!saved);
      if (!controller.signal.aborted) initial.value = snapshot();
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("saleForm.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  function newSale() {
    const { branchId, profileId, documentSeriesId } = draft.value;
    record.value = null;
    draft.value = {
      ...emptySaleDraft(),
      branchId,
      profileId,
      documentSeriesId:
        documentSeriesId ||
        context.value?.config.sale_series_id ||
        options.value.document_series?.[0]?.id ||
        "",
      customerId:
        context.value?.config.default_customer_id ||
        options.value.customers.find((customer) => customer.is_walk_in)?.id ||
        "",
      postingDate: context.value?.business_date || "",
      saleType: context.value?.config.default_sale_type || "dine_in",
      ...saleTaxDefaults(context.value?.taxes),
    };
    saveError.value = "";
    lastSave = { body: "", key: "" };
    itemEditor.closeItemEditor();
    layout.detailsOpen.value = false;
    initial.value = snapshot();
  }
  function cloneSale() {
    if (disabled.value) return;
    const copy = cloneSaleDraft(
      draft.value,
      context.value?.business_date || draft.value.postingDate,
    );
    newSale();
    draft.value = copy;
  }
  async function save(mode: "stay" | "new" | "close" = "stay") {
    if (!canSave.value) return false;
    const recording = recordingPayment.value;
    const body = JSON.stringify({
      ...payload.value,
      expected_total_minor: quote.value!.totals.total_minor,
    });
    if (body !== lastSave.body) lastSave = { body, key: crypto.randomUUID() };
    saving.value = true;
    saveError.value = "";
    try {
      const saved = await api.save(
        record.value?.id,
        JSON.parse(body),
        lastSave.key,
      );
      hydrate(saved);
      const closed = recording && saved.status === "paid";
      const message = closed ? "saleForm.saleClosed" : "saleForm.paymentRecorded";
      toast.success(t(recording ? message : "saleForm.saved"));
      emit("saved", saved.id);
      if (mode === "new") newSale();
      if (mode === "close" && closed) emit("close");
      return true;
    } catch (cause) {
      saveError.value =
        cause instanceof Error ? cause.message : t("saleForm.saveFailed");
      return false;
    } finally {
      saving.value = false;
    }
  }
  function saveAndNew() {
    return save("new");
  }
  function submit() {
    if (props.startWithPayment && !recordingPayment.value) return;
    return save(closesSale.value ? "close" : "stay");
  }
  function requestClose() {
    if (
      !saving.value &&
      !printLoading.value &&
      !activity.uploadingAttachments.value
    ) {
      if (dirty.value) discardOpen.value = true;
      else emit("close");
    }
  }
  function discard() {
    discardOpen.value = false;
    emit("close");
  }
  function selectProduct(
    line: SaleFormLine,
    product: Parameters<typeof items.selectProduct>[1],
  ) {
    items.selectProduct(line, product);
    if (
      product?.modifier_groups.some((group) => group.required) ||
      product?.is_open_product
      || product?.require_select_employee
    )
      void itemEditor.editItem(line);
  }
  const printing = useSaleFormPrint({
    save,
    canSave,
    record,
    requestDetail: api.detail,
    printLoading,
  });
  function openLinkedSale(id: string) {
    linkedSaleId.value = id;
  }
  function closeLinkedSale() {
    linkedSaleId.value = "";
  }
  const secondaryActions = computed(() => [
    {
      label: t("saleForm.clone"),
      icon: "lucide-copy",
      disabled: disabled.value || !selectedLines.value.length,
      onClick: cloneSale,
    },
  ]);
  const form = {
    t,
    locale,
    store,
    api,
    scope,
    draft,
    options,
    context,
    record,
    loading,
    contextLoading,
    error,
    saveError,
    saving,
    discardOpen,
    quote,
    editing,
    currency,
    reference,
    documentSeriesChoices,
    title,
    disabled,
    blocked,
    editable,
    linesValid,
    selectedLines,
    fieldsValid,
    canSave,
    paymentStatus,
    recordingPayment,
    closesSale,
    startWithPayment: computed(() => props.startWithPayment),
    money,
    paymentMoney,
    localized,
    lineQuote,
    load,
    changeBranch,
    changeProfile,
    changeWorkingDay,
    changeShift,
    newSale,
    cloneSale,
    save,
    submit,
    saveAndNew,
    requestClose,
    discard,
    ...choices,
    ...amounts,
    ...billDiscount,
    ...activity,
    ...items,
    selectProduct,
    ...itemEditor,
    ...payments,
    ...layout,
    ...quoteState,
    ...numbering,
    ...printing,
    secondaryActions,
    linkedSaleId,
    branchTaxEditorOpen,
    branchTaxError,
    canManageBranchTax,
    openBranchTaxSettings,
    refreshBranchTaxSettings,
    openLinkedSale,
    closeLinkedSale,
  };
  provide(formKey, form);
  watch(() => [props.saleId, props.open], load, { immediate: true });
  onScopeDispose(() => {
    loadRequest?.abort();
    contextRequest?.abort();
  });
  return form;
}

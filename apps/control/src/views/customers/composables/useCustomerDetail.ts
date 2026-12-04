import { computed, onBeforeUnmount, ref, shallowRef, watch } from "vue";
import { useI18n } from "vue-i18n";
import { ControlRequestError, useAdminStore } from "../../../stores/admin";
import {
  formatPosAmount,
  type SupportedCurrency,
} from "../../../utils/currency";
import {
  formatBusinessDate,
  formatSaleTimestamp,
} from "../../../utils/salesTable";
import { saleReferenceLabel } from "../../../utils/saleReference";
import {
  repaymentInput,
  repaymentMinor,
  type CreditInvoice,
  type CustomerAccountDetail,
  type CustomerRepayment,
} from "../customerCredit";

export function useCustomerDetail(
  props: Readonly<{ open: boolean; customerId: string }>,
  changed: () => void,
) {
  const store = useAdminStore(),
    { t, locale } = useI18n();
  const detail = shallowRef<CustomerAccountDetail | null>(null),
    loading = ref(false),
    error = ref("");
  const tab = ref("overview"),
    mode = ref<"detail" | "repayment" | "void">("detail");
  const invoices = shallowRef<CreditInvoice[]>([]),
    repayments = shallowRef<CustomerRepayment[]>([]);
  const invoicePage = ref(1),
    invoiceMore = ref(false),
    repaymentPage = ref(1),
    repaymentMore = ref(false);
  const listLoading = ref(false),
    listError = ref(""),
    busy = ref(false),
    actionError = ref("");
  const currency = ref<SupportedCurrency>("USD"),
    paymentType = ref(""),
    paymentDate = ref(""),
    reference = ref(""),
    note = ref("");
  const selected = ref<
    Record<string, { invoice: CreditInvoice; amount: string }>
  >({});
  const voidTarget = shallowRef<CustomerRepayment | null>(null),
    voidReason = ref("");
  const photo = ref("");
  let revision = 0,
    listRevision = 0,
    photoObjectUrl = "",
    retryBody = "",
    retryKey = "";
  const base = computed(
    () => "/api/admin/pos/customers/" + encodeURIComponent(props.customerId),
  );
  const money = (amount: number, code: SupportedCurrency) =>
    formatPosAmount(amount, code);
  const date = (value: string) => formatBusinessDate(value);
  const time = (value: string | null | undefined) =>
    value ? formatSaleTimestamp(value, store.business.timezone) : "—";
  const invoiceReference = (id: string, documentNumber: string | null) =>
    saleReferenceLabel({ id, document_number: documentNumber });
  function message(cause: unknown) {
    return cause instanceof ControlRequestError && cause.serverMessage
      ? cause.serverMessage
      : cause instanceof Error
        ? cause.message
        : t("customers.requestFailed");
  }
  const balances = computed(() =>
    (["USD", "KHR"] as const).map((code) => ({
      currency: code,
      amount:
        detail.value?.credit_balances.find((row) => row.currency === code)
          ?.balance_minor ?? 0,
    })),
  );
  const spends = computed(() =>
    (detail.value?.statistics ?? []).map((row) => ({
      currency: row.currency,
      amount: row.total_spend_minor,
    })),
  );
  const visitCount = computed(
    () =>
      detail.value?.statistics.reduce((sum, row) => sum + row.visit_count, 0) ??
      0,
  );
  const lastVisit = computed(() =>
    detail.value?.statistics
      .map((row) => row.last_visit)
      .filter((value): value is string => Boolean(value))
      .sort()
      .at(-1),
  );
  const hasCredit = computed(() =>
    balances.value.some((row) => row.amount > 0),
  );
  const paymentOptions = computed(() =>
    (detail.value?.repayment_payment_types ?? [])
      .filter((row) => !row.currency || row.currency === currency.value)
      .map((row) => ({ label: row.name, value: row.id })),
  );
  const selectedRows = computed(() => Object.values(selected.value));
  const repaymentTotal = computed(() =>
    selectedRows.value.reduce(
      (sum, row) => sum + (repaymentMinor(row.amount, currency.value) ?? 0),
      0,
    ),
  );
  const validAllocation = computed(
    () =>
      selectedRows.value.length > 0 &&
      selectedRows.value.length <= 100 &&
      selectedRows.value.every((row) => {
        const amount = repaymentMinor(row.amount, currency.value);
        return amount !== null && amount <= row.invoice.balance_minor;
      }),
  );
  const canSave = computed(
    () =>
      validAllocation.value &&
      repaymentTotal.value <= 100_000_000_000 &&
      paymentType.value &&
      paymentDate.value &&
      !busy.value &&
      !store.isReadOnly,
  );
  const allPageSelected = computed(
    () =>
      invoices.value.length > 0 &&
      invoices.value.every((row) => Boolean(selected.value[row.sale_id])),
  );
  const title = computed(() =>
    t(
      mode.value === "repayment"
        ? "customerCredit.recordRepayment"
        : mode.value === "void"
          ? "customerCredit.voidRepayment"
          : "customers.viewCustomer",
    ),
  );
  const tabs = computed(() => [
    { id: "overview", label: t("customerCredit.overview") },
    { id: "invoices", label: t("customerCredit.outstandingInvoices") },
    { id: "repayments", label: t("customerCredit.repayments") },
  ]);
  const infoRows = computed(() => {
    const row = detail.value?.customer;
    return row
      ? [
          { label: t("customers.phone"), value: row.phone_number },
          { label: t("customers.email"), value: row.email },
          { label: t("customers.code"), value: row.customer_code },
          { label: t("customers.group"), value: row.customer_group_name },
          { label: t("customers.dob"), value: row.dob ? date(row.dob) : "" },
          { label: t("customers.gender"), value: row.gender },
          { label: t("customers.address"), value: row.address },
          { label: t("customers.reference"), value: row.external_reference },
        ].filter((row) => row.value)
      : [];
  });

  function clearPhoto() {
    if (photoObjectUrl) URL.revokeObjectURL(photoObjectUrl);
    photoObjectUrl = "";
    photo.value = "";
  }
  async function load() {
    const version = ++revision;
    loading.value = true;
    error.value = "";
    try {
      const result: CustomerAccountDetail = await store.request(
        base.value + "/detail",
      );
      if (version !== revision || !props.open) return;
      detail.value = result;
      clearPhoto();
      photo.value = result.customer.photo ?? "";
      if (result.customer.has_uploaded_photo) {
        void store
          .request(base.value + "/photo", undefined, "blob")
          .then((blob: Blob) => {
            if (version === revision && props.open) {
              clearPhoto();
              photoObjectUrl = URL.createObjectURL(blob);
              photo.value = photoObjectUrl;
            }
          })
          .catch(() => {});
      }
    } catch (cause) {
      if (version === revision) error.value = message(cause);
    } finally {
      if (version === revision) loading.value = false;
    }
  }
  async function loadInvoices(page = 1) {
    const version = ++listRevision;
    listLoading.value = true;
    listError.value = "";
    try {
      const params = new URLSearchParams({
        page: String(page),
        page_size: "50",
      });
      if (mode.value === "repayment") params.set("currency", currency.value);
      const result = await store.request(
        base.value + "/credit-invoices?" + params,
      );
      if (version !== listRevision || !props.open) return;
      invoices.value = result.invoices;
      invoicePage.value = result.page;
      invoiceMore.value = result.has_more;
    } catch (cause) {
      if (version === listRevision) listError.value = message(cause);
    } finally {
      if (version === listRevision) listLoading.value = false;
    }
  }
  async function loadRepayments(page = 1) {
    const version = ++listRevision;
    listLoading.value = true;
    listError.value = "";
    try {
      const result = await store.request(
        base.value + "/repayments?page_size=20&page=" + page,
      );
      if (version !== listRevision || !props.open) return;
      repayments.value = result.repayments;
      repaymentPage.value = result.page;
      repaymentMore.value = result.has_more;
    } catch (cause) {
      if (version === listRevision) listError.value = message(cause);
    } finally {
      if (version === listRevision) listLoading.value = false;
    }
  }
  async function refresh() {
    await Promise.all([
      load(),
      ...(tab.value === "invoices"
        ? [loadInvoices(invoicePage.value)]
        : tab.value === "repayments"
          ? [loadRepayments(repaymentPage.value)]
          : []),
    ]);
    changed();
  }
  function toggle(invoice: CreditInvoice, value: boolean) {
    if (value)
      selected.value[invoice.sale_id] = {
        invoice,
        amount: repaymentInput(invoice.balance_minor, currency.value),
      };
    else delete selected.value[invoice.sale_id];
  }
  function togglePage() {
    const value = !allPageSelected.value;
    for (const invoice of invoices.value) toggle(invoice, value);
  }
  function startRepayment() {
    actionError.value = "";
    selected.value = {};
    reference.value = "";
    note.value = "";
    retryBody = "";
    retryKey = "";
    currency.value =
      balances.value.find((row) => row.amount > 0)?.currency ?? "USD";
    paymentDate.value =
      detail.value?.business_date ?? new Date().toISOString().slice(0, 10);
    paymentType.value = paymentOptions.value[0]?.value ?? "";
    mode.value = "repayment";
    void loadInvoices();
  }
  function back() {
    if (busy.value) return;
    actionError.value = "";
    mode.value = "detail";
    if (tab.value === "invoices") void loadInvoices();
    if (tab.value === "repayments") void loadRepayments();
  }
  async function saveRepayment() {
    if (!canSave.value) return;
    const body = JSON.stringify({
      currency: currency.value,
      payment_type_id: paymentType.value,
      payment_date: paymentDate.value,
      reference: reference.value,
      note: note.value,
      amount_minor: repaymentTotal.value,
      allocations: selectedRows.value.map((row) => ({
        sale_id: row.invoice.sale_id,
        amount_minor: repaymentMinor(row.amount, currency.value),
      })),
    });
    if (body !== retryBody) {
      retryBody = body;
      retryKey = crypto.randomUUID();
    }
    busy.value = true;
    actionError.value = "";
    try {
      await store.request(base.value + "/repayments", {
        method: "POST",
        body,
        headers: { "idempotency-key": retryKey },
      });
      selected.value = {};
      tab.value = "repayments";
      mode.value = "detail";
      await Promise.all([load(), loadRepayments()]);
      changed();
    } catch (cause) {
      actionError.value = message(cause);
    } finally {
      busy.value = false;
    }
  }
  function startVoid(row: CustomerRepayment) {
    voidTarget.value = row;
    voidReason.value = "";
    actionError.value = "";
    mode.value = "void";
  }
  async function voidRepayment() {
    if (
      !voidTarget.value ||
      !voidReason.value.trim() ||
      busy.value ||
      store.isReadOnly
    )
      return;
    busy.value = true;
    actionError.value = "";
    try {
      await store.request(
        base.value +
          "/repayments/" +
          encodeURIComponent(voidTarget.value.id) +
          "/void",
        {
          method: "POST",
          body: JSON.stringify({ reason: voidReason.value.trim() }),
        },
      );
      tab.value = "repayments";
      mode.value = "detail";
      await Promise.all([load(), loadRepayments()]);
      changed();
    } catch (cause) {
      actionError.value = message(cause);
    } finally {
      busy.value = false;
    }
  }
  watch(
    currency,
    () => {
      selected.value = {};
      actionError.value = "";
      paymentType.value = paymentOptions.value[0]?.value ?? "";
      if (mode.value === "repayment") void loadInvoices();
    },
    { flush: "sync" },
  );
  watch(
    tab,
    (value) => {
      if (mode.value !== "detail") return;
      if (value === "invoices") void loadInvoices();
      if (value === "repayments") void loadRepayments();
    },
    { flush: "sync" },
  );
  watch(
    () => [props.open, props.customerId, store.business.id],
    () => {
      revision++;
      listRevision++;
      clearPhoto();
      detail.value = null;
      invoices.value = [];
      repayments.value = [];
      selected.value = {};
      tab.value = "overview";
      mode.value = "detail";
      actionError.value = "";
      listError.value = "";
      if (props.open && props.customerId) void load();
    },
    { immediate: true },
  );
  onBeforeUnmount(() => {
    revision++;
    listRevision++;
    clearPhoto();
  });
  return {
    t,
    locale,
    store,
    detail,
    loading,
    error,
    tab,
    mode,
    tabs,
    title,
    photo,
    infoRows,
    balances,
    spends,
    lastVisit,
    visitCount,
    hasCredit,
    money,
    date,
    time,
    invoiceReference,
    load,
    refresh,
    invoices,
    repayments,
    invoicePage,
    invoiceMore,
    repaymentPage,
    repaymentMore,
    listLoading,
    listError,
    loadInvoices,
    loadRepayments,
    startRepayment,
    startVoid,
    back,
    busy,
    actionError,
    currency,
    paymentType,
    paymentDate,
    paymentOptions,
    reference,
    note,
    selected,
    selectedRows,
    repaymentTotal,
    canSave,
    allPageSelected,
    toggle,
    togglePage,
    saveRepayment,
    voidTarget,
    voidReason,
    voidRepayment,
  };
}

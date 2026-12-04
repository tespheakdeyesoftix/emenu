import {
  computed,
  onBeforeUnmount,
  onMounted,
  ref,
  shallowRef,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import { ControlRequestError, useAdminStore } from "../../stores/admin";
import {
  exchangeRateLabel,
  rateInputText,
  storedExchangeRate,
} from "../../../exchangeRate";
import { formatSaleTimestamp } from "../../utils/salesTable";

type Currency = "USD" | "KHR";
export type ExchangeRow = {
  id: string;
  from_currency: Currency;
  to_currency: Currency;
  exchange_rate: number;
  exchange_rate_decimal?: string | null;
  created_at: string;
  created_by: string;
  created_by_name: string;
};
type CurrentRate = {
  from_currency: Currency;
  to_currency: Currency;
  exchange_rate: number;
  exchange_rate_decimal?: string | null;
  inverse_rate_decimal?: string | null;
  source: "history" | "business";
  record_id: string | null;
  created_at: string | null;
};
const opposite = (currency: Currency): Currency =>
  currency === "USD" ? "KHR" : "USD";
export function useCurrencyExchange() {
  const store = useAdminStore(),
    { t } = useI18n();
  const rows = shallowRef<ExchangeRow[]>([]),
    current = shallowRef<CurrentRate | null>(null);
  const page = ref(1),
    hasMore = ref(false),
    loading = ref(true),
    error = ref("");
  const open = ref(false),
    canChange = ref(false),
    saving = ref(false),
    saveError = ref("");
  const from = ref<Currency>("USD"),
    rate = ref("");
  let requestVersion = 0,
    lastBody = "",
    requestKey = "";
  const initialQuote = shallowRef<ReturnType<typeof storedExchangeRate>>(null);
  const rateField = computed({
    get: () => rate.value,
    set(value: string) {
      initialQuote.value = null;
      rate.value = value;
    },
  });
  function fillQuote(quote: ReturnType<typeof storedExchangeRate>) {
    initialQuote.value = quote;
    rate.value = rateInputText(quote?.direct);
  }
  const time = (value: string | null) =>
    value ? formatSaleTimestamp(value, store.business.timezone) : "—";
  const label = (
    row: Pick<
      ExchangeRow,
      "from_currency" | "exchange_rate" | "exchange_rate_decimal"
    >,
  ) =>
    exchangeRateLabel(
      row.exchange_rate_decimal ?? row.exchange_rate,
      row.from_currency,
    );
  function failure(cause: unknown) {
    return cause instanceof ControlRequestError && cause.serverMessage
      ? cause.serverMessage
      : cause instanceof Error
        ? cause.message
        : t("currencyExchange.failed");
  }
  const entered = computed(
    () => initialQuote.value ?? storedExchangeRate(rate.value),
  );
  const valid = computed(() => entered.value !== null && !entered.value.direct.startsWith("0."));
  const to = computed(() => opposite(from.value));
  const preview = computed(() =>
    valid.value ? exchangeRateLabel(entered.value?.direct, "USD") : "—",
  );
  const columns = computed(() => [
    {
      key: "exchange_rate",
      label: t("currencyExchange.rate"),
      width: "minmax(150px,1fr)",
    },
    { key: "created_at", label: t("currencyExchange.created"), width: "190px" },
    {
      key: "created_by_name",
      label: t("currencyExchange.createdBy"),
      width: "minmax(130px,1fr)",
    },
  ]);
  async function load(nextPage = 1) {
    const version = ++requestVersion,
      business = store.business.id;
    loading.value = true;
    error.value = "";
    try {
      const result = await store.request(
        "/api/admin/pos/currency-exchanges?page_size=50&page=" + nextPage,
      );
      if (version !== requestVersion || business !== store.business.id) return;
      rows.value = result.currency_exchanges;
      current.value = result.current_rate;
      canChange.value = result.can_change_exchange_rate === true;
      page.value = result.page;
      hasMore.value = result.has_more;
    } catch (cause) {
      if (version === requestVersion) error.value = failure(cause);
    } finally {
      if (version === requestVersion) loading.value = false;
    }
  }
  function add() {
    if (store.isReadOnly || !canChange.value) return;
    from.value = current.value?.from_currency ?? store.business.currency;
    const quote = storedExchangeRate(
      current.value?.exchange_rate_decimal ??
        current.value?.exchange_rate ??
        store.business.secondaryExchangeRateDecimal ??
        store.business.secondaryExchangeRate,
    );
    if (quote && current.value?.inverse_rate_decimal)
      quote.inverse = current.value.inverse_rate_decimal;
    const inputQuote = quote && from.value === "KHR"
      ? { direct: quote.inverse, inverse: quote.direct }
      : quote;
    fillQuote(inputQuote && !inputQuote.direct.startsWith("0.") ? inputQuote : null);
    saveError.value = "";
    lastBody = "";
    requestKey = "";
    open.value = true;
  }
  function close() {
    if (!saving.value) open.value = false;
  }
  async function save() {
    if (!valid.value || !entered.value || saving.value || store.isReadOnly || !canChange.value) return;
    const business = store.business.id;
    const body = JSON.stringify({
      base_currency: from.value,
      khr_per_usd: entered.value.direct,
    });
    if (body !== lastBody) {
      lastBody = body;
      requestKey = crypto.randomUUID();
    }
    saving.value = true;
    saveError.value = "";
    try {
      await store.request("/api/admin/pos/currency-exchanges", {
        method: "POST",
        body,
        headers: { "idempotency-key": requestKey },
      });
      if (business !== store.business.id) return;
      open.value = false;
      await load(1);
    } catch (cause) {
      if (business === store.business.id) saveError.value = failure(cause);
    } finally {
      saving.value = false;
    }
  }
  watch(
    () => store.business.id,
    () => {
      rows.value = [];
      current.value = null;
      canChange.value = false;
      open.value = false;
      void load();
    },
  );
  onMounted(() => load());
  onBeforeUnmount(() => {
    requestVersion++;
  });
  return {
    t,
    store,
    rows,
    current,
    page,
    hasMore,
    loading,
    error,
    open,
    canChange,
    saving,
    saveError,
    from,
    to,
    rate: rateField,
    preview,
    valid,
    columns,
    time,
    label,
    load,
    add,
    close,
    save,
  };
}

<template>
  <ModalPanel
    :open="true"
    :title="title"
    size="medium"
    :close-on-backdrop="!selectedSaleId"
    @close="close"
  >
    <SettingsTabs
      :model-value="activeCode"
      :tabs="tabs"
      :label="title"
      @update:model-value="selectCode"
    >
      <TabPanel v-for="tab in tabs" :key="tab.id" :value="tab.id">
        <div v-if="tab.id === activeCode" :aria-busy="loading">
          <Alert
            v-if="error"
            theme="red"
            :title="error"
            :primary-action="{ label: t('common.tryAgain'), onClick: load }"
          />
          <LoadingText
            v-else-if="loading"
            :text="t('common.loading')"
            role="status"
          />
          <template v-else-if="data">
            <dl
              class="m-0 flex items-center justify-between gap-3 rounded-lg bg-surface-gray-1 px-3 py-2"
            >
              <dt class="text-sm font-medium">
                {{ t("payroll.commissionTotal") }}
              </dt>
              <dd class="m-0 font-semibold tabular-nums">
                {{ formatPosAmount(data.amountMinor, data.currency) }}
              </dd>
            </dl>
            <Alert
              v-if="data.changed"
              theme="amber"
              class="mt-3"
              :title="
                t(
                  data.total
                    ? 'payroll.commissionSalesChanged'
                    : 'payroll.noMatchingCommissionSales',
                )
              "
            />
            <ul
              v-if="data.sales.length"
              class="m-0 mt-2 max-h-[min(46dvh,30rem)] list-none divide-y divide-outline-gray-1 overflow-y-auto overscroll-contain px-1"
            >
              <PayrollPayslipLine
                v-for="line in data.sales"
                :key="line.id"
                :line="line"
                :label="tab.label"
                :currency="data.currency"
                show-sale-as-label
              >
                <template #label="{ label }">
                  <Button
                    v-if="canViewSales && line.saleId"
                    variant="ghost"
                    size="sm"
                    class="-ms-1 max-w-full !h-auto !px-1 !font-medium !text-blue-700 underline underline-offset-2"
                    :label="label"
                    aria-haspopup="dialog"
                    @click="selectedSaleId = line.saleId"
                  />
                  <template v-else>{{ label }}</template>
                </template>
              </PayrollPayslipLine>
            </ul>
            <p
              v-else-if="!data.changed || data.total"
              class="mb-0 mt-3 text-sm text-ink-gray-6"
            >
              {{ t("payroll.noMatchingCommissionSales") }}
            </p>
            <div
              v-if="data.total > data.pageSize || data.page > 1"
              class="mt-3 flex flex-wrap items-center justify-between gap-2 border-t border-outline-gray-1 pt-3"
            >
              <span
                v-if="data.sales.length"
                class="text-xs text-ink-gray-6"
                aria-live="polite"
                >{{
                  t("sales.showing", {
                    from: (data.page - 1) * data.pageSize + 1,
                    to: (data.page - 1) * data.pageSize + data.sales.length,
                    total: data.total,
                  })
                }}</span
              >
              <div class="ms-auto flex items-center gap-2">
                <Button
                  variant="subtle"
                  :disabled="data.page <= 1"
                  @click="page = data.page - 1"
                >
                  {{ t("pages.orders.previous") }}
                </Button>
                <Button
                  variant="subtle"
                  :disabled="data.page * data.pageSize >= data.total"
                  @click="page = data.page + 1"
                >
                  {{ t("pages.orders.next") }}
                </Button>
              </div>
            </div>
          </template>
        </div>
      </TabPanel>
    </SettingsTabs>
    <template #footer>
      <Button :label="t('common.close')" @click="close" />
    </template>
  </ModalPanel>
  <ComSaleDetail
    v-if="selectedSaleId"
    :sale-id="selectedSaleId"
    @select="selectedSaleId = $event"
    @close="selectedSaleId = null"
  />
</template>

<script setup lang="ts">
import { Alert, Button, LoadingText, TabPanel } from "frappe-ui";
import { computed, defineAsyncComponent, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  isPayrollCommission,
  payrollCommissionCodes,
  payrollEndpoint,
  type PayrollCommissionCode,
  type PayrollCommissionSalesPage,
} from "../../../../../../shared/employeePayroll";
import ModalPanel from "../../../components/ModalPanel.vue";
import SettingsTabs from "../../../components/SettingsTabs.vue";
import { useAdminStore } from "../../../stores/admin";
import { formatPosAmount } from "../../../utils/currency";
import { useAttendanceQuery } from "../composables/useAttendance";
import PayrollPayslipLine from "./PayrollPayslipLine.vue";

const props = defineProps<{
  code: PayrollCommissionCode;
  runId: string;
  payslipId: string;
}>();
const emit = defineEmits<{ close: [] }>();
const { t } = useI18n();
const store = useAdminStore();
const ComSaleDetail = defineAsyncComponent(
  () => import("../../sales/component/ComSaleDetail.vue"),
);
const selectedSaleId = ref<string | null>(null);
const canViewSales = computed(() => store.canAccessPage("salesList"));
const activeCode = ref(props.code);
const page = ref(1);
const title = computed(() => t("payroll.commissionSales"));
const tabs = computed(() =>
  payrollCommissionCodes.map((id) => ({ id, label: t(`payroll.codes.${id}`) })),
);
const { data, loading, error, load } =
  useAttendanceQuery<PayrollCommissionSalesPage>(() => {
    const query = new URLSearchParams({
      code: activeCode.value,
      page: String(page.value),
      page_size: "20",
    });
    return `${payrollEndpoint}/${encodeURIComponent(props.runId)}/payslips/${encodeURIComponent(props.payslipId)}/commissions?${query}`;
  });

function selectCode(code: string) {
  if (!isPayrollCommission(code) || code === activeCode.value) return;
  page.value = 1;
  activeCode.value = code;
}

function close() {
  if (!selectedSaleId.value) emit("close");
}
</script>

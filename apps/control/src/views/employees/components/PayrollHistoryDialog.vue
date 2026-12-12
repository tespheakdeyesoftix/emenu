<template>
  <ModalPanel
    :open="true"
    :title="t('payroll.history')"
    size="large"
    @close="$emit('close')"
  >
    <LoadingText v-if="loading" :text="t('common.loading')" />
    <Alert v-else-if="error" theme="red" :title="error" />
    <p v-else-if="!history.length" class="text-sm text-ink-gray-6">
      {{ t("payroll.noHistory") }}
    </p>
    <ol v-else class="m-0 list-none divide-y divide-outline-gray-1 p-0">
      <li
        v-for="event in history"
        :key="event.revision + '/' + event.action + '/' + event.at"
        class="py-3"
      >
        <div class="flex flex-wrap items-baseline justify-between gap-x-3">
          <p class="m-0 font-medium">
            {{ t(`payroll.historyActions.${event.action}`) }}
          </p>
          <time :datetime="event.at" class="text-xs text-ink-gray-6">{{
            timestamp.format(new Date(event.at))
          }}</time>
        </div>
        <p class="mb-0 mt-1 text-sm text-ink-gray-6">
          {{ event.actorName || t("payroll.unknownActor") }}
          <template v-if="event.revision !== null">
            ·
            {{ t("payroll.revision", { revision: event.revision }) }}</template
          >
        </p>
        <p
          v-if="event.note"
          class="mb-0 mt-2 whitespace-pre-wrap break-words text-sm"
        >
          {{ event.note }}
        </p>
        <DisclosureSection
          v-if="event.changes.length"
          :title="
            t(
              'payroll.historyChanges',
              { count: event.changes.length },
              event.changes.length,
            )
          "
          class="mt-2 text-sm"
        >
          <ul class="mt-2 space-y-1">
            <li
              v-for="change in event.changes"
              :key="
                change.employeeId + '/' + change.currency + '/' + change.code
              "
            >
              {{ describeChange(change) }}
            </li>
          </ul>
        </DisclosureSection>
        <DisclosureSection
          v-if="event.payments?.length"
          :title="
            t('payroll.cancelledPayments', { count: event.payments.length })
          "
          class="mt-2 text-sm"
        >
          <ul class="m-0 mt-2 list-none divide-y divide-outline-gray-1 p-0">
            <li
              v-for="payment in event.payments"
              :key="payment.payslipId"
              class="py-2"
            >
              <p class="m-0 flex justify-between gap-3">
                <span>{{ payment.employeeName }}</span
                ><strong>{{
                  formatPosAmount(payment.amountMinor, payment.currency)
                }}</strong>
              </p>
              <p class="m-0 mt-1 text-ink-gray-6">
                {{ formatBusinessDate(payment.paidOn) }} ·
                {{ t(`payroll.methods.${payment.method}`)
                }}<span v-if="payment.reference" class="break-all">
                  · {{ payment.reference }}</span
                >
              </p>
            </li>
          </ul>
        </DisclosureSection>
      </li>
    </ol>
    <template #footer
      ><Button :label="t('common.close')" @click="$emit('close')"
    /></template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, LoadingText } from "frappe-ui";
import { onMounted, onScopeDispose, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  payrollEndpoint,
  type PayrollComponent,
  type PayrollHistoryChange,
  type PayrollHistoryEvent,
  type PayrollRun,
} from "../../../../../../shared/employeePayroll";
import ModalPanel from "../../../components/ModalPanel.vue";
import DisclosureSection from "../../../components/DisclosureSection.vue";
import { useAdminStore } from "../../../stores/admin";
import { formatPosAmount } from "../../../utils/currency";
import { formatBusinessDate } from "../../../utils/salesTable";
import { employeeError } from "../composables/employeeClient";
import { usePayrollComponentLabel } from "../composables/useEmployeePayroll";

const props = defineProps<{
  run: PayrollRun;
  components: PayrollComponent[];
}>();
defineEmits<{ close: [] }>();
const store = useAdminStore();
const { t, locale } = useI18n();
const componentLabel = usePayrollComponentLabel();
const timestamp = new Intl.DateTimeFormat("en-GB", {
  timeZone: props.run.timezone,
  day: "2-digit",
  month: "2-digit",
  year: "numeric",
  hour: "2-digit",
  minute: "2-digit",
});
const controller = new AbortController();
const history = ref<PayrollHistoryEvent[]>([]);
const error = ref("");
const loading = ref(true);
onScopeDispose(() => controller.abort());

onMounted(async () => {
  try {
    const result = (await store.request(
      `${payrollEndpoint}/${encodeURIComponent(props.run.id)}/history`,
      {
        signal: controller.signal,
      },
    )) as { history: PayrollHistoryEvent[] };
    history.value = result.history.reverse();
  } catch (cause) {
    if (!controller.signal.aborted)
      error.value = employeeError(
        cause,
        t("payroll.requestFailed"),
        locale.value,
      );
  } finally {
    loading.value = false;
  }
});

function describeChange(change: PayrollHistoryChange) {
  const component = props.components.find(({ code }) => code === change.code);
  const amount = (value: number | null) =>
    value === null ? "—" : formatPosAmount(value, change.currency);
  const label = component
    ? componentLabel(component)
    : (change.code ?? t("payroll.branch"));
  const before = change.code
    ? amount(change.beforeMinor)
    : (change.beforeBranchName ?? "—");
  const after = change.code
    ? amount(change.afterMinor)
    : (change.afterBranchName ?? "—");
  return `${change.employeeName} · ${label} · ${before} → ${after}`;
}
</script>

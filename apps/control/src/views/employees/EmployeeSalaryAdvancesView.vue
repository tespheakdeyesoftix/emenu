<template>
  <PageHeader :title="t('nav.employeeSalaryAdvances')">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('pages.orders.refresh')"
      :loading="loading"
      @click="load()"
    />
    <PageCreateActions
      v-if="!store.isReadOnly"
      :actions="[
        { label: t('advance.new'), onClick: create, disabled: !canCreate },
      ]"
    />
  </PageHeader>

  <section
    class="card mb-4 grid grid-cols-2 items-end gap-3 p-4 sm:grid-cols-3 xl:grid-cols-5"
    :aria-label="t('employee.filters')"
  >
    <TextInput
      v-model="filters.q"
      class="col-span-2 sm:col-span-1"
      type="search"
      size="lg"
      :placeholder="t('employee.search')"
      :label="t('common.search')"
      maxlength="120"
    />
    <Select
      v-if="branchOptions.length > 1"
      v-model="filters.branchId"
      size="lg"
      :label="t('employee.branch')"
      :options="[{ label: t('advance.all'), value: '' }, ...branchOptions]"
    />
    <Select
      v-model="filters.status"
      size="lg"
      :label="t('advance.status')"
      :options="statusOptions"
    />
    <DateFilter v-model="filters.from" :label="t('advance.from')" />
    <DateFilter v-model="filters.to" :label="t('advance.to')" />
    <Alert
      v-if="optionsError"
      :title="optionsError"
      theme="red"
      class="col-span-full"
      ><Button :label="t('common.tryAgain')" @click="loadOptions"
    /></Alert>
  </section>

  <section class="card overflow-hidden" :aria-busy="loading">
    <Alert v-if="error" theme="red" :title="error" class="m-4" />
    <LoadingText v-if="loading" :text="t('common.loading')" class="p-4" />
    <p
      v-else-if="!data?.advances.length && !error"
      class="m-0 p-4 text-sm text-ink-gray-6"
    >
      {{ t("advance.empty") }}
    </p>
    <table v-if="data?.advances.length" class="block w-full text-sm lg:table">
      <thead
        class="hidden border-b border-outline-gray-1 bg-surface-gray-1 lg:table-header-group"
      >
        <tr>
          <th
            v-for="label in [
              'employee.name',
              'advance.date',
              'employee.branch',
              'advance.amount',
              'advance.balance',
              'advance.status',
            ]"
            :key="label"
            scope="col"
            class="px-4 py-3 text-start font-medium"
          >
            {{ t(label) }}
          </th>
        </tr>
      </thead>
      <tbody class="block divide-y divide-outline-gray-1 lg:table-row-group">
        <tr
          v-for="row in data.advances"
          :key="row.id"
          class="grid cursor-pointer grid-cols-2 items-center gap-2 p-4 hover:bg-surface-gray-1 focus-within:bg-surface-gray-1 lg:table-row"
          @click="open(row.id)"
        >
          <th scope="row" class="col-span-2 text-start font-normal lg:p-3">
            <Button
              variant="ghost"
              class="!h-auto !px-1 text-start"
              @click.stop="open(row.id)"
            >
              <span class="block min-w-0">
                <span
                  class="block whitespace-normal font-medium text-blue-700"
                  >{{ row.employeeName }}</span
                >
                <span class="block text-xs text-ink-gray-6">{{
                  row.employeeCode
                }}</span>
              </span>
            </Button>
          </th>
          <td class="lg:px-4 lg:py-3">
            <span class="block text-xs text-ink-gray-6 lg:hidden">{{
              t("advance.date")
            }}</span
            >{{ attendanceDate(row.advancedOn) }}
          </td>
          <td class="lg:px-4 lg:py-3">
            <span class="block text-xs text-ink-gray-6 lg:hidden">{{
              t("employee.branch")
            }}</span
            >{{ row.branchName }}
          </td>
          <td class="tabular-nums lg:px-4 lg:py-3">
            <span class="block text-xs text-ink-gray-6 lg:hidden">{{
              t("advance.amount")
            }}</span
            >{{ formatPosAmount(row.amountMinor, row.currency) }}
          </td>
          <td class="font-semibold tabular-nums lg:px-4 lg:py-3">
            <span class="block text-xs font-normal text-ink-gray-6 lg:hidden">{{
              t("advance.balance")
            }}</span
            >{{
              formatPosAmount(row.amountMinor - row.paidMinor, row.currency)
            }}
          </td>
          <td class="col-span-2 lg:px-4 lg:py-3">
            <Badge
              :theme="row.paidMinor === row.amountMinor ? 'green' : 'amber'"
              :label="
                t(
                  row.paidMinor === row.amountMinor
                    ? 'advance.paid'
                    : 'advance.open',
                )
              "
            />
          </td>
        </tr>
      </tbody>
    </table>
    <div
      v-if="pageCount > 1"
      class="flex items-center justify-end gap-2 border-t border-outline-gray-1 p-3"
    >
      <Button
        icon="lucide-chevron-left"
        :aria-label="t('advance.previous')"
        :disabled="page === 1 || loading"
        @click="load(page - 1)"
      />
      <span class="text-sm tabular-nums">{{ page }} / {{ pageCount }}</span>
      <Button
        icon="lucide-chevron-right"
        :aria-label="t('advance.next')"
        :disabled="page >= pageCount || loading"
        @click="load(page + 1)"
      />
    </div>
  </section>

  <SalaryAdvanceDialog v-if="workflow.mode.value" :workflow="workflow" />
</template>

<script setup lang="ts">
import {
  Alert,
  Badge,
  Button,
  LoadingText,
  Select,
  TextInput,
} from "frappe-ui";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import DateFilter from "../../components/DateFilter.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import PageHeader from "../../components/PageHeader.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import { formatPosAmount } from "../../utils/currency";
import SalaryAdvanceDialog from "./components/SalaryAdvanceDialog.vue";
import { attendanceDate } from "./composables/useAttendance";
import { useSalaryAdvances } from "./composables/useSalaryAdvances";

const { t } = useI18n();
const workflow = useSalaryAdvances();
const {
  store,
  filters,
  page,
  pageCount,
  data,
  error,
  optionsError,
  loading,
  branchOptions,
  canCreate,
  load,
  loadOptions,
  open,
  create,
} = workflow;
const statusOptions = computed(() =>
  ["all", "open", "paid"].map((value) => ({
    label: t(`advance.${value}`),
    value,
  })),
);
</script>

<template>
  <PageHeader :title="t('nav.employeeOverview')" />
  <section class="space-y-4" :aria-busy="loading">
    <Select
      v-if="options && options.branches.length > 1"
      v-model="branchId"
      :label="t('employee.branch')"
      :options="branchChoices"
      class="max-w-xs"
      variant="outline"
      size="lg"
    />
    <Alert
      v-if="error"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: initialize }"
    />
    <LoadingText v-else-if="loading" :text="t('common.loading')" class="p-4" />
    <template v-else-if="summary">
      <div class="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <article v-for="key in countKeys" :key="key" class="card p-4 sm:p-5">
          <p class="m-0 text-sm text-ink-gray-6">
            {{ t(`employee.counts.${key}`) }}
          </p>
          <p
            class="mb-0 mt-2 text-3xl font-semibold tabular-nums text-ink-gray-9"
          >
            {{ summary.counts[key] }}
          </p>
        </article>
      </div>
      <div class="grid gap-4 lg:grid-cols-2">
        <section
          v-for="section in breakdown"
          :key="section.title"
          class="card p-4 sm:p-5"
        >
          <h2 class="m-0 text-base font-semibold">{{ t(section.title) }}</h2>
          <p
            v-if="!section.rows.length"
            class="mb-0 mt-3 text-sm text-ink-gray-5"
          >
            {{ t("employee.empty") }}
          </p>
          <dl v-else class="mb-0 mt-2 divide-y divide-outline-gray-2">
            <div
              v-for="row in section.rows"
              :key="row.id ?? ''"
              class="flex items-baseline justify-between gap-3 py-2.5 text-sm"
            >
              <dt>{{ row.name }}</dt>
              <dd class="m-0 font-semibold tabular-nums">{{ row.count }}</dd>
            </div>
          </dl>
        </section>
      </div>
    </template>
  </section>
</template>

<script setup lang="ts">
import { Alert, LoadingText, Select } from "frappe-ui";
import { computed, onMounted, onScopeDispose, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import {
  employeeStatuses,
  type EmployeeOptions,
  type EmployeeOverview,
} from "../../../../../shared/employees";
import PageHeader from "../../components/PageHeader.vue";
import { employeeError, useEmployeeClient } from "./employeeClient";

const { t, locale } = useI18n();
const client = useEmployeeClient();
const countKeys = ["total", ...employeeStatuses] as const;
const options = ref<EmployeeOptions>();
const summary = ref<EmployeeOverview>();
const branchId = ref("");
const loading = ref(true);
const error = ref("");
let request: AbortController | undefined;
const branchChoices = computed(() => [
  { value: "", label: t("employee.allBranches") },
  ...(options.value?.branches ?? []).map((branch) => ({
    value: branch.id,
    label: branch.name,
  })),
]);
const breakdown = computed(() => {
  const possibleBranches = options.value?.branches ?? [];
  const branches = branchId.value
    ? possibleBranches.filter((branch) => branch.id === branchId.value)
    : possibleBranches;
  const names = new Map(
    options.value?.settings.departments.map((item) => [item.id, item.name]),
  );
  return [
    {
      title: "employee.byBranch",
      rows: branches.map((branch) => ({
        id: branch.id,
        name: branch.name,
        count:
          summary.value?.byBranch.find((row) => row.id === branch.id)?.count ??
          0,
      })),
    },
    {
      title: "employee.byDepartment",
      rows: (summary.value?.byDepartment ?? []).map((row) => ({
        ...row,
        name: (row.id && names.get(row.id)) || t("employee.unassigned"),
      })),
    },
  ];
});

async function refresh() {
  request?.abort();
  const controller = new AbortController();
  request = controller;
  loading.value = true;
  error.value = "";
  try {
    const result = await client.overview(branchId.value, controller.signal);
    if (!controller.signal.aborted) summary.value = result;
  } catch (cause) {
    if (!controller.signal.aborted)
      error.value = employeeError(
        cause,
        t("employee.loadFailed"),
        locale.value,
      );
  } finally {
    if (!controller.signal.aborted) loading.value = false;
  }
}

async function initialize() {
  loading.value = true;
  error.value = "";
  try {
    options.value = await client.options(true);
    if (!options.value.branches.some((branch) => branch.id === branchId.value))
      branchId.value = "";
    await refresh();
  } catch (cause) {
    error.value = employeeError(cause, t("employee.loadFailed"), locale.value);
    loading.value = false;
  }
}
watch(branchId, refresh);
onMounted(initialize);
onScopeDispose(() => request?.abort());
</script>

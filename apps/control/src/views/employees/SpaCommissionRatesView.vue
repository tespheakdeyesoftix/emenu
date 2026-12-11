<template>
  <PageHeader :title="t('nav.employeeSpaCommissionRates')" />
  <SettingsTabs
    v-if="branchTabs.length > 1"
    :model-value="branchId"
    :tabs="branchTabs"
    :label="t('employee.branch')"
    @update:model-value="selectBranch"
  >
    <TabPanel v-for="branch in branchTabs" :key="branch.id" :value="branch.id">
      <SpaCommissionRatesPanel
        v-if="branchId === branch.id"
        ref="branchPanels"
        :branch-id="branch.id"
      />
    </TabPanel>
  </SettingsTabs>
  <SpaCommissionRatesPanel
    v-else-if="branchId"
    :key="branchId"
    :branch-id="branchId"
  />
  <p v-else class="card p-4 text-sm text-ink-gray-6">
    {{ t("attendance.noBranches") }}
  </p>
</template>

<script setup lang="ts">
import { TabPanel } from "frappe-ui";
import { computed, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import PageHeader from "../../components/PageHeader.vue";
import SettingsTabs from "../../components/SettingsTabs.vue";
import { useAdminStore } from "../../stores/admin";
import SpaCommissionRatesPanel from "./components/SpaCommissionRatesPanel.vue";

const { t } = useI18n();
const store = useAdminStore();
const branchId = ref("");
const branchPanels = ref<InstanceType<typeof SpaCommissionRatesPanel>[]>([]);
const branchTabs = computed(() =>
  store.workspaceBranches.map(({ id, name }) => ({ id, label: name })),
);
async function selectBranch(id: string) {
  if (id === branchId.value) return;
  if ((await branchPanels.value[0]?.confirmDiscard()) === false) return;
  if (branchTabs.value.some((branch) => branch.id === id)) branchId.value = id;
}
watch(
  () => store.workspaceBranches,
  (items) => {
    if (!items.some((branch) => branch.id === branchId.value))
      branchId.value = store.preferredBranchId(items);
  },
  { immediate: true },
);
</script>

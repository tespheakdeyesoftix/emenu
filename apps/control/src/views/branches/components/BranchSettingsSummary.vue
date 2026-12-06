<template>
  <div class="space-y-3">
    <p class="m-0 text-sm text-ink-gray-6">
      {{ t("branches.managedInSuperControl") }}
    </p>
    <dl
      class="m-0 divide-y divide-outline-gray-1 rounded-xl border border-outline-gray-1 px-4"
    >
      <div
        v-for="item in fields"
        :key="item.label"
        class="grid gap-1 py-3 sm:grid-cols-[minmax(0,1fr)_minmax(0,1.5fr)] sm:gap-4"
      >
        <dt class="text-sm text-ink-gray-6">{{ item.label }}</dt>
        <dd class="m-0 break-words text-sm font-medium text-ink-gray-9">
          {{ item.value || "—" }}
        </dd>
      </div>
    </dl>
  </div>
</template>

<script setup lang="ts">
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { businessTypeGroupLabel } from "../../../../../../shared/businessTypes";
import { posFeatureKeys } from "../../../../../../shared/posFeatureSetting";
import type { BranchRecord } from "../branch";

const props = defineProps<{
  record: BranchRecord;
  kind: "classification" | "ordering" | "pos-features";
}>();
const { t } = useI18n();
const label = (key: string) => t(`branches.${key}`);
const fields = computed(() => {
  const { branch, pos_features } = props.record;
  if (props.kind === "classification")
    return [
      { label: label("businessType"), value: branch.businessType },
      {
        label: label("businessTypeGroup"),
        value: businessTypeGroupLabel(branch.businessTypeGroup),
      },
    ];
  if (props.kind === "pos-features")
    return pos_features
      ? posFeatureKeys.map((key) => ({
          label: label(`features.${key}`),
          value: label(pos_features[key] ? "enabled" : "disabled"),
        }))
      : [];
  const inherit = label("inheritBusiness");
  return [
    {
      label: label("orderSubmission"),
      value:
        branch.enableSubmitOrder == null
          ? inherit
          : label(branch.enableSubmitOrder ? "enabled" : "disabled"),
    },
    {
      label: label("orderRadius"),
      value:
        branch.orderRadiusMeters == null
          ? inherit
          : String(branch.orderRadiusMeters),
    },
    {
      label: label("orderLocation"),
      value:
        branch.latitude == null || branch.longitude == null
          ? inherit
          : `${branch.latitude}, ${branch.longitude}`,
    },
    { label: label("mapUrl"), value: branch.mapUrl },
  ];
});
</script>

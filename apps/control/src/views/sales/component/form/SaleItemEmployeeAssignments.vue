<template>
  <div class="rounded-xl border border-outline-gray-2 p-4">
    <DisclosureSection
      :key="line.key"
      :title="t('saleForm.assignEmployees')"
      :initially-open="
        Boolean(line.requireSelectEmployee && !line.commissions?.length)
      "
    >
      <div class="space-y-3 pt-3">
        <p
          v-if="line.requireSelectEmployee && !line.commissions?.length"
          class="m-0 text-sm text-ink-gray-6"
        >
          {{ t("saleForm.employeeRequired") }}
        </p>
        <SaleAssignedEmployeeRow
          v-for="(assignment, index) in line.commissions"
          :key="index"
          :assignment="assignment"
          @remove="remove(index)"
        />
        <Button
          type="button"
          icon-left="lucide-user-plus"
          variant="outline"
          :label="t('saleForm.addEmployee')"
          :disabled="!canAdd"
          @click="add"
        />
        <p
          v-if="line.commissions?.length && !valid"
          role="alert"
          class="m-0 text-sm text-ink-red-4"
        >
          {{ t("saleForm.completeEmployees") }}
        </p>
      </div>
    </DisclosureSection>
  </div>
</template>
<script setup lang="ts">
import { Button } from "frappe-ui";
import DisclosureSection from "../../../../components/DisclosureSection.vue";
import type { SaleFormLine } from "../../saleForm";
import { useSaleEmployeeAssignments } from "../../composables/useSaleEmployeeAssignments";
import { useSaleFormContext } from "../../composables/useSaleForm";
import SaleAssignedEmployeeRow from "./SaleAssignedEmployeeRow.vue";
const props = defineProps<{ line: SaleFormLine }>();
const { t } = useSaleFormContext();
const { valid, canAdd, add, remove } = useSaleEmployeeAssignments(props);
</script>

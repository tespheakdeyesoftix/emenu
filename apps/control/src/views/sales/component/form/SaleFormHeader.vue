<template>
  <header
    class="flex flex-wrap items-center justify-between gap-3 border-b border-outline-gray-1 px-4 py-3 sm:px-5"
  >
    <div class="flex min-w-0 items-start gap-3">
      <img
        v-if="store.business.logoUrl"
        :src="store.business.logoUrl"
        alt=""
        referrerpolicy="no-referrer"
        class="h-9 w-9 rounded-lg object-contain"
      />
      <div class="min-w-0">
        <h3 class="m-0 break-words text-sm font-medium text-ink-gray-7">
          {{ store.business.name }}
        </h3>
        <p class="mb-0 mt-0.5 text-xs text-ink-gray-5">
          {{ activeBranch?.name }}
        </p>
      </div>
    </div>
    <div class="flex flex-wrap items-center gap-3">
      <p class="m-0 font-mono text-sm text-ink-gray-7">{{ reference }}</p>
      <Badge
        v-if="!record || record.created_source"
        theme="gray"
        :label="t('saleForm.sources.' + (record?.created_source || 'admin'))"
      />
      <Badge
        :theme="
          paymentStatus === 'paid'
            ? 'green'
            : paymentStatus === 'partially_paid'
              ? 'amber'
              : 'gray'
        "
        :label="t('saleForm.paymentStatuses.' + paymentStatus)"
      />
    </div>
    <ComSaleDuplicateWarning
      :number="draft.documentNumber"
      :sales="duplicateSales"
      :total="duplicateCount"
      :disabled="disabled"
      @select="openLinkedSale"
    />
    <Alert
      v-if="duplicateError"
      theme="amber"
      :title="t('saleForm.duplicateCheckFailed')"
    />
  </header>
</template>
<script setup lang="ts">
import { Alert, Badge } from "frappe-ui";
import { useSaleFormContext } from "../../composables/useSaleForm";
import ComSaleDuplicateWarning from "../ComSaleDuplicateWarning.vue";
const {
  t,
  store,
  activeBranch,
  reference,
  record,
  paymentStatus,
  draft,
  duplicateSales,
  duplicateCount,
  duplicateError,
  disabled,
  openLinkedSale,
} = useSaleFormContext();
</script>

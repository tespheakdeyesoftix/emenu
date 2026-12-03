<template>
  <div class="flex items-center justify-between gap-3 text-ink-gray-6">
    <dt>{{ t("saleDetail.billDiscount") }}</dt>
    <dd class="m-0 tabular-nums">
      <Popover
        :open="billDiscountPopoverOpen"
        align="end"
        :offset="6"
        @update:open="setBillDiscountPopoverOpen"
      >
        <template #trigger>
          <Button
            type="button"
            variant="ghost"
            size="sm"
            class="!h-auto !px-1 !py-0.5 underline decoration-dotted underline-offset-4"
            :disabled="disabled"
            :aria-label="
              t(
                billDiscountMinor
                  ? 'saleForm.editBillDiscount'
                  : 'saleForm.addBillDiscount',
              )
            "
          >
            {{ billDiscountMinor ? money(-billDiscountMinor) : "..." }}
          </Button>
        </template>
        <template #default="{ close }">
          <div class="w-72 max-w-[calc(100vw-2rem)] space-y-3 p-4 text-left">
            <h4 class="m-0 text-sm font-semibold text-ink-gray-9">
              {{ t("saleDetail.billDiscount") }}
            </h4>
            <dl
              class="m-0 flex items-center justify-between gap-3 rounded-md bg-surface-gray-1 p-2 text-sm text-ink-gray-7"
              aria-live="polite"
              :aria-busy="quoteLoading"
            >
              <dt>{{ t("saleForm.billDiscountEligibleSubtotal") }}</dt>
              <dd class="m-0 font-medium tabular-nums">
                {{
                  billDiscountEligibleSubtotalMinor !== null
                    ? money(billDiscountEligibleSubtotalMinor)
                    : "—"
                }}
              </dd>
            </dl>
            <p
              v-if="noBillDiscountEligibleItems"
              class="m-0 text-xs text-ink-amber-7"
              role="status"
            >
              {{ t("saleForm.noBillDiscountEligibleItems") }}
            </p>
            <div class="grid grid-cols-2 items-start gap-3">
              <Select
                :model-value="draft.billDiscountMode"
                :options="[
                  { value: 'amount', label: t('saleForm.discountAmount') },
                  { value: 'percent', label: t('saleForm.discountPercent') },
                ]"
                :label="t('saleForm.discountType')"
                variant="outline"
                size="md"
                :disabled="disabled"
                @update:model-value="setBillDiscountMode(String($event))"
              />
              <TextInput
                v-model="draft.billDiscountValue"
                type="number"
                min="0"
                :max="draft.billDiscountMode === 'percent' ? 100 : undefined"
                :step="
                  draft.billDiscountMode === 'percent' || currency === 'USD'
                    ? '0.01'
                    : '1'
                "
                :label="t('saleForm.discountValue')"
                variant="outline"
                size="md"
                :disabled="disabled"
              />
            </div>
            <TextInput
              v-model="draft.billDiscountNote"
              :label="t('saleForm.discountNote')"
              :placeholder="t('saleForm.optional')"
              variant="outline"
              size="md"
              :maxlength="500"
              :disabled="disabled"
            />
            <p
              v-if="!noBillDiscountEligibleItems"
              class="m-0 text-xs text-ink-gray-5"
            >
              {{ t("saleForm.billDiscountEligibility") }}
            </p>
            <p
              v-if="!billDiscountValid"
              class="m-0 text-xs text-ink-red-4"
              role="alert"
            >
              {{ t("saleForm.invalidBillDiscount") }}
            </p>
            <div class="flex items-center justify-between gap-2 pt-1">
              <Button
                type="button"
                variant="ghost"
                theme="red"
                :disabled="disabled"
                @click="setBillDiscountMode('none')"
                >{{ t("saleForm.removeBillDiscount") }}</Button
              >
              <Button
                type="button"
                variant="solid"
                :disabled="disabled || !billDiscountValid"
                @click="close"
                >{{ t("saleForm.discountDone") }}</Button
              >
            </div>
          </div>
        </template>
      </Popover>
    </dd>
  </div>
</template>
<script setup lang="ts">
import { Button, Popover, Select, TextInput } from "frappe-ui";
import { useSaleFormContext } from "../../composables/useSaleForm";
const {
  t,
  draft,
  currency,
  disabled,
  money,
  billDiscountMinor,
  billDiscountEligibleSubtotalMinor,
  noBillDiscountEligibleItems,
  quoteLoading,
  billDiscountValid,
  setBillDiscountMode,
  billDiscountPopoverOpen,
  setBillDiscountPopoverOpen,
} = useSaleFormContext();
</script>

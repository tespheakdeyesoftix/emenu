<template>
  <div class="flex items-center justify-between gap-3 text-ink-gray-6">
    <dt>{{ t("sales.columns.tax") }}</dt>
    <dd class="m-0 tabular-nums">
      <Popover
        :open="taxPopoverOpen"
        align="end"
        :offset="6"
        @update:open="setTaxPopoverOpen"
      >
        <template #trigger>
          <Button
            type="button"
            variant="ghost"
            size="sm"
            class="!h-auto !px-1 !py-0.5 underline decoration-dotted underline-offset-4"
            :disabled="disabled"
            :aria-label="
              t(draft.applyTax ? 'saleForm.editTax' : 'saleForm.selectTax')
            "
          >
            {{
              quote?.totals.tax_minor ? money(quote.totals.tax_minor) : "..."
            }}
          </Button>
        </template>
        <template #default="{ close }">
          <div class="w-72 max-w-[calc(100vw-2rem)] space-y-3 p-4 text-left">
            <h4 class="m-0 text-sm font-semibold text-ink-gray-9">
              {{ t("sales.columns.tax") }}
            </h4>
            <Select
              :model-value="taxSelection"
              :options="taxPopoverChoices"
              :label="t('saleForm.taxRule')"
              variant="outline"
              size="md"
              :disabled="disabled"
              @update:model-value="selectTax(String($event))"
            />
            <p
              v-if="draft.applyTax && taxInclusive"
              class="m-0 text-xs text-ink-gray-5"
            >
              {{ t("saleForm.taxIncluded") }}
            </p>
            <p
              v-if="!taxAvailable && !branchTaxRulesNeedingSetup.length"
              class="m-0 text-xs text-ink-gray-5"
            >
              {{
                t(
                  taxRulesDisabled
                    ? "saleForm.taxRulesDisabled"
                    : draft.profileId
                      ? "saleForm.noTaxRules"
                      : "saleForm.noBranchTaxRules",
                )
              }}
            </p>
            <p
              v-if="branchTaxRulesNeedingSetup.length"
              class="m-0 text-xs text-ink-amber-7"
              role="status"
            >
              {{
                t("saleForm.branchTaxSetupRequired", {
                  names: branchTaxRulesNeedingSetup
                    .map((rule) => rule.tax_name)
                    .join(", "),
                })
              }}
            </p>
            <Button
              v-if="canManageBranchTax"
              type="button"
              variant="subtle"
              :disabled="disabled"
              @click="openBranchTaxSettings"
            >
              {{ t("saleForm.configureBranchTax") }}
            </Button>
            <p
              v-if="branchTaxError"
              class="m-0 text-xs text-ink-red-4"
              role="alert"
            >
              {{ branchTaxError }}
            </p>
            <div class="flex justify-end pt-1">
              <Button type="button" variant="solid" @click="close">{{
                t("saleForm.taxDone")
              }}</Button>
            </div>
          </div>
        </template>
      </Popover>
    </dd>
  </div>
</template>
<script setup lang="ts">
import { Button, Popover, Select } from "frappe-ui";
import { useSaleFormContext } from "../../composables/useSaleForm";
const {
  t,
  draft,
  quote,
  money,
  disabled,
  taxAvailable,
  taxRulesDisabled,
  branchTaxRulesNeedingSetup,
  canManageBranchTax,
  openBranchTaxSettings,
  branchTaxError,
  taxInclusive,
  taxPopoverOpen,
  taxPopoverChoices,
  taxSelection,
  setTaxPopoverOpen,
  selectTax,
} = useSaleFormContext();
</script>

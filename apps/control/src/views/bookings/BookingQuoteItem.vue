<script setup lang="ts">
import { computed, useId } from "vue";
import { Badge, Button } from "frappe-ui";
import type { QuoteLine } from "../../../../../shared/bookingHost";
import {
  formatQuoteMoney,
  quoteAmounts,
} from "../../../../../shared/bookingQuote";
import { useBookingText } from "./bookingLabels";
const props = defineProps<{
  line: QuoteLine;
  disabled: boolean;
  expanded: boolean;
}>();
const detailsId = useId();
defineEmits<{ edit: []; remove: []; toggle: [] }>();
const { t } = useBookingText();
const money = (value: number) => formatQuoteMoney(value, props.line.currency);
const amounts = computed(() => quoteAmounts(props.line));
</script>
<template>
  <article class="min-w-0">
    <div class="flex min-w-0 items-center gap-1 px-2 py-1.5 sm:gap-2 sm:px-3">
      <Button
        type="button"
        variant="ghost"
        :icon="expanded ? 'lucide-chevron-down' : 'lucide-chevron-right'"
        :aria-expanded="expanded"
        :aria-controls="expanded ? detailsId : undefined"
        :aria-label="
          t('Item details', 'ព័ត៌មានលម្អិតមុខទំនិញ') + ' · ' + line.productName
        "
        :tooltip="t('Item details', 'ព័ត៌មានលម្អិតមុខទំនិញ')"
        @click="$emit('toggle')"
      />
      <div class="min-w-0 flex-1">
        <div class="flex min-w-0 items-center gap-1.5">
          <h4 class="m-0 truncate text-base-semibold" :title="line.productName">
            {{ line.productName }}
          </h4>
          <Badge
            v-if="line.isFree"
            theme="green"
            :label="t('Free item', 'ឥតគិតថ្លៃ')"
          />
        </div>
        <p
          class="m-0 flex min-w-0 items-baseline gap-1 overflow-hidden whitespace-nowrap text-sm text-ink-gray-6"
        >
          <span class="truncate"
            >{{ line.quantity }} {{ line.unit }} ×
            {{ money(line.unitPrice) }}</span
          >
          <span
            v-if="amounts && (line.discountBps || line.discountMinor)"
            class="shrink-0 text-ink-green-6"
          >
            · −{{
              line.discountBps
                ? line.discountBps / 100 + "%"
                : money(amounts.discount)
            }}
          </span>
          <span v-if="line.portionName" class="truncate"
            >· {{ line.portionName }}</span
          >
        </p>
      </div>
      <strong
        class="shrink-0 whitespace-nowrap text-base-semibold tabular-nums"
      >
        <span class="sr-only">{{ t("Item total", "សរុបមុខទំនិញ") }} </span>{{
          amounts ? money(amounts.total) : "—"
        }}
      </strong>
      <div v-if="!disabled" class="flex shrink-0">
        <Button
          type="button"
          theme="blue"
          variant="ghost"
          icon="lucide-pencil"
          :aria-label="t('Edit item', 'កែប្រែមុខទំនិញ') + ' · ' + line.productName"
          :tooltip="t('Edit item', 'កែប្រែមុខទំនិញ')"
          @click="$emit('edit')"
        />
        <Button
          type="button"
          theme="red"
          variant="ghost"
          icon="lucide-trash-2"
          :aria-label="t('Remove item', 'ដកចេញ') + ' · ' + line.productName"
          :tooltip="t('Remove item', 'ដកចេញ')"
          @click="$emit('remove')"
        />
      </div>
    </div>
    <div
      v-if="expanded"
      :id="detailsId"
      class="grid gap-2 border-t border-outline-gray-1 bg-surface-gray-1 px-3 py-2"
    >
      <div class="min-w-0 break-words text-sm">
        <strong>{{ line.productName }}</strong>
        <p class="m-0 text-ink-gray-6">
          {{
            [
              line.productCode,
              line.menuName,
              line.portionName || t("Standard", "ធម្មតា"),
            ]
              .filter(Boolean)
              .join(" · ")
          }}
        </p>
      </div>
      <dl class="grid grid-cols-2 gap-x-4 gap-y-1 text-sm">
        <dt>{{ t("Quantity", "ចំនួន") }}</dt>
        <dd>{{ line.quantity }} {{ line.unit }}</dd>
        <dt>{{ t("Base unit price", "តម្លៃឯកតាដើម") }}</dt>
        <dd>
          {{ money(line.priceOverride ?? line.basePrice ?? line.unitPrice) }}
        </dd>
        <template v-if="line.priceOverride != null && line.basePrice != null">
          <dt>{{ t("Menu price", "តម្លៃម៉ឺនុយ") }}</dt>
          <dd>{{ money(line.basePrice) }}</dd>
        </template>
        <template v-for="m in line.modifiers" :key="m.groupId + '/' + m.id"
          ><dt class="break-words">{{ m.name }}</dt>
          <dd>+{{ money(m.price) }}</dd></template
        >
        <dt>{{ t("Unit price", "តម្លៃឯកតា") }}</dt>
        <dd>{{ money(line.unitPrice) }}</dd>
        <template v-if="amounts && (line.discountBps || line.discountMinor)">
          <dt>{{ t("Subtotal", "សរុបរង") }}</dt>
          <dd>{{ money(amounts.gross) }}</dd>
          <dt>
            {{ t("Discount", "បញ្ចុះតម្លៃ") }}
            <span v-if="line.discountBps">({{ line.discountBps / 100 }}%)</span>
          </dt>
          <dd>−{{ money(amounts.discount) }}</dd>
        </template>
      </dl>
      <p v-if="line.note" class="m-0 whitespace-pre-wrap break-words text-sm">
        <span class="text-ink-gray-6"
          >{{ t("Item note", "កំណត់សម្គាល់មុខម្ហូប") }} · </span
        >{{ line.note }}
      </p>
    </div>
  </article>
</template>
<style scoped>
dt {
  @apply text-ink-gray-6;
}
dd {
  @apply m-0 text-right tabular-nums;
}
</style>

<template>
  <Teleport
    defer
    :to="mobile ? '#control-mobile-selection-actions' : 'body'"
    :disabled="!mobile"
  >
    <div
      class="bg-surface-base"
      :class="
        mobile
          ? 'grid gap-1 border-t border-outline-gray-2 px-4 pb-3 pt-1'
          : 'sticky bottom-4 z-20 mx-auto mt-4 flex w-full max-w-2xl flex-wrap items-center gap-2 rounded-xl border border-outline-gray-2 px-4 py-3 shadow-2xl'
      "
      role="region"
      :aria-label="t('payroll.selectionActions')"
    >
      <div
        :class="
          mobile ? 'flex min-w-0 items-center justify-between gap-2' : 'me-auto'
        "
      >
        <span
          class="min-w-0 break-words text-sm font-medium"
          aria-live="polite"
        >
          {{
            t("payroll.selectedForPayment", { count: unpaidCount + paidCount })
          }}
        </span>
        <Button
          v-if="mobile"
          variant="ghost"
          :aria-label="t('payroll.clearSelection')"
          class="!min-h-11 shrink-0"
          :disabled="saving"
          @click="emit('clear')"
          >{{ t("common.clear") }}</Button
        >
      </div>
      <div class="flex items-center gap-2" :class="{ 'flex-wrap': !mobile }">
        <Button
          v-if="unpaidCount"
          variant="solid"
          icon-left="lucide-check"
          :class="mobile && mobileActionClass"
          :disabled="busy"
          aria-haspopup="dialog"
          @click="emit('record')"
          >{{ recordLabel }}</Button
        >
        <Dropdown
          v-if="paidCount && mobile && unpaidCount"
          :options="moreActions"
          side="top"
          align="end"
          :offset="8"
        >
          <template #trigger>
            <Button
              variant="outline"
              icon="lucide-ellipsis"
              class="!size-11 shrink-0"
              :aria-label="t('common.moreActions')"
              :title="t('common.moreActions')"
              :disabled="busy"
            />
          </template>
          <template #item-label="{ item }">
            <span
              class="block max-w-[calc(100vw-5rem)] whitespace-normal py-1.5 leading-5"
              >{{ item.label }}</span
            >
          </template>
        </Dropdown>
        <Button
          v-else-if="paidCount"
          :variant="mobile ? 'outline' : undefined"
          theme="red"
          :class="mobile && mobileActionClass"
          :disabled="busy"
          aria-haspopup="dialog"
          @click="emit('cancel-payment')"
          >{{ cancelLabel }}</Button
        >
        <Button
          v-if="!mobile"
          variant="ghost"
          icon="lucide-x"
          :aria-label="t('payroll.clearSelection')"
          :title="t('payroll.clearSelection')"
          :disabled="saving"
          @click="emit('clear')"
        />
      </div>
    </div>
  </Teleport>
</template>

<script setup lang="ts">
import { Button, Dropdown } from "frappe-ui";
import { computed, inject } from "vue";
import { useI18n } from "vue-i18n";
import { workspaceShellKey } from "../../../composables/workspaceShellContext";

const props = defineProps<{
  unpaidCount: number;
  paidCount: number;
  loading: boolean;
  saving: boolean;
}>();
const emit = defineEmits<{ record: []; "cancel-payment": []; clear: [] }>();
const { t } = useI18n();
const mobile = inject(workspaceShellKey, null)?.isMobile;
const mobileActionClass =
  "!h-auto !min-h-11 min-w-0 flex-1 py-2 [&>span]:!whitespace-normal [&>span]:!leading-5";
const busy = computed(() => props.loading || props.saving);
function paymentLabel(action: string, count: number) {
  return props.unpaidCount && props.paidCount
    ? t("payroll.paymentActionCount", { action: t(action), count })
    : t(action);
}
const recordLabel = computed(() =>
  paymentLabel("payroll.recordPayment", props.unpaidCount),
);
const cancelLabel = computed(() =>
  paymentLabel("payroll.cancelPayment", props.paidCount),
);
const moreActions = computed(() => [
  {
    label: cancelLabel.value,
    icon: "lucide-undo-2",
    theme: "red" as const,
    disabled: busy.value,
    onClick: () => emit("cancel-payment"),
  },
]);
</script>

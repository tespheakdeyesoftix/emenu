<template>
  <Alert
    v-if="error"
    theme="red"
    :title="error"
    :primary-action="{ label: t('common.tryAgain'), onClick: load }"
  />
  <LoadingText v-else-if="loading" :text="t('common.loading')" role="status" />
  <form v-else-if="settings" class="space-y-4" @submit.prevent="submit">
    <section
      v-for="section in spaCommissionSections"
      :key="section"
      class="card overflow-hidden"
    >
      <h3 class="m-0 px-4 py-3 text-base-semibold">
        {{ t(`spaCommission.${section}`) }}
      </h3>
      <div class="overflow-x-auto">
        <table
          class="w-full border-collapse text-sm"
          :aria-label="t(`spaCommission.${section}`)"
        >
          <thead
            class="border-y border-outline-gray-1 bg-surface-gray-2 text-ink-gray-7"
          >
            <tr>
              <th v-if="!store.isReadOnly" scope="col" class="w-10">
                <span class="sr-only">{{ t("menus.sort") }}</span>
              </th>
              <th scope="col" class="px-2 py-2 text-start sm:px-4">
                {{ t("spaCommission.label") }}
              </th>
              <th
                scope="col"
                class="w-28 px-1.5 py-2 text-start sm:w-40 sm:px-3"
              >
                {{ t("spaCommission.duration") }}
              </th>
              <th
                scope="col"
                class="w-24 px-1.5 py-2 text-start sm:w-40 sm:px-3"
              >
                {{ t("spaCommission.rate", { currency: settings.currency }) }}
              </th>
              <th v-if="!store.isReadOnly" scope="col" class="w-10">
                <span class="sr-only">{{ t("common.moreActions") }}</span>
              </th>
            </tr>
          </thead>
          <tbody v-if="!drafts[section].length">
            <tr>
              <td
                :colspan="store.isReadOnly ? 3 : 5"
                class="px-4 py-3 text-ink-gray-6"
              >
                {{ t("spaCommission.empty") }}
              </td>
            </tr>
          </tbody>
          <draggable
            v-else
            v-model="drafts[section]"
            tag="tbody"
            item-key="id"
            handle="[data-sort-handle]"
            ghost-class="opacity-30"
            :animation="150"
            :disabled="locked"
          >
            <template #item="{ element: row, index }">
              <tr class="border-b border-outline-gray-1 last:border-b-0">
                <td v-if="!store.isReadOnly" class="ps-1 sm:ps-2">
                  <Button
                    type="button"
                    size="sm"
                    variant="ghost"
                    icon="lucide-grip-vertical"
                    class="touch-none cursor-grab active:cursor-grabbing"
                    data-sort-handle
                    :title="t('menus.dragToReorder')"
                    :aria-label="
                      t('menus.reorderNamed', {
                        name: row.label || t('spaCommission.label'),
                      })
                    "
                    aria-keyshortcuts="ArrowUp ArrowDown"
                    :disabled="saving || drafts[section].length < 2"
                    @keydown.up.prevent="moveRow(section, index, -1)"
                    @keydown.down.prevent="moveRow(section, index, 1)"
                  />
                </td>
                <td class="px-2 py-2 sm:px-4">
                  <TextInput
                    :id="labelInputId(row.id)"
                    v-model="row.label"
                    class="min-w-20"
                    :aria-label="t('spaCommission.label')"
                    maxlength="120"
                    required
                    :disabled="locked"
                  />
                </td>
                <td class="px-1.5 py-2 sm:px-3">
                  <TextInput
                    v-model="row.duration"
                    type="number"
                    min="1"
                    step="1"
                    class="min-w-12"
                    :aria-label="t('spaCommission.duration')"
                    required
                    :disabled="locked"
                  />
                </td>
                <td class="px-1.5 py-2 sm:px-3">
                  <TextInput
                    v-model="row.rate"
                    type="number"
                    min="0"
                    :step="settings.currency === 'USD' ? '0.01' : '1'"
                    class="min-w-14"
                    :aria-label="
                      t('spaCommission.rate', { currency: settings.currency })
                    "
                    required
                    :disabled="locked"
                  />
                </td>
                <td v-if="!store.isReadOnly" class="pe-1 sm:pe-2">
                  <Button
                    type="button"
                    variant="ghost"
                    size="sm"
                    theme="red"
                    icon="lucide-trash-2"
                    :aria-label="t('spaCommission.remove')"
                    :title="t('spaCommission.remove')"
                    :disabled="saving"
                    @click="drafts[section].splice(index, 1)"
                  />
                </td>
              </tr>
            </template>
          </draggable>
        </table>
      </div>
      <div
        v-if="!store.isReadOnly"
        class="border-t border-outline-gray-1 px-4 py-2.5"
      >
        <Button
          type="button"
          variant="subtle"
          icon-left="lucide-plus"
          :label="t('spaCommission.add')"
          :disabled="saving"
          @click="addRow(section)"
        />
      </div>
    </section>
    <Alert
      v-if="saveError"
      theme="red"
      :title="saveError"
      :primary-action="{ label: t('pages.orders.refresh'), onClick: refresh }"
    />
    <div v-if="!store.isReadOnly" class="flex justify-end">
      <Button
        type="submit"
        variant="solid"
        :label="t('common.save')"
        :disabled="!dirty || !pendingRates"
        :loading="saving"
      />
    </div>
  </form>

  <ModalPanel
    :open="discardOpen"
    :title="t('saleForm.discardTitle')"
    @close="settleDiscard(false)"
  >
    <p class="m-0">{{ t("saleForm.discardHelp") }}</p>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button
          :label="t('saleForm.keepEditing')"
          @click="settleDiscard(false)"
        />
        <Button
          variant="solid"
          theme="red"
          :label="t('saleForm.discard')"
          @click="settleDiscard(true)"
        />
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, LoadingText, TextInput, toast } from "frappe-ui";
import { computed, nextTick, onScopeDispose, ref, useId, watch } from "vue";
import { useI18n } from "vue-i18n";
import { onBeforeRouteLeave } from "vue-router";
import draggable from "vuedraggable";
import {
  bookingMoneyFactor,
  hasPrecision,
} from "../../../../../../shared/bookingQuote";
import {
  spaCommissionPath,
  spaCommissionSections,
  type SpaCommissionRate,
  type SpaCommissionRates,
  type SpaCommissionSection,
  type SpaCommissionSettings,
} from "../../../../../../shared/spaCommission";
import ModalPanel from "../../../components/ModalPanel.vue";
import {
  attendancePath,
  useAttendanceQuery,
  useAttendanceSave,
} from "../composables/useAttendance";

const props = defineProps<{ branchId: string }>();
const { t } = useI18n();
const { store, saving, saveError, save } = useAttendanceSave();
const path = computed(() =>
  attendancePath(spaCommissionPath, { branchId: props.branchId }),
);
const {
  data: settings,
  loading,
  error,
  load,
} = useAttendanceQuery<SpaCommissionSettings>(() => path.value);
const locked = computed(() => store.isReadOnly || saving.value);

type DraftRate = { id: number; label: string; duration: string; rate: string };
const drafts = ref<Record<SpaCommissionSection, DraftRate[]>>({
  standard_rates: [],
  overtime_rates: [],
});
const panelId = useId();
const labelInputId = (rowId: number) => `spa-rate-${panelId}-${rowId}`;
let nextRowId = 0;
watch(settings, (current) => {
  if (!current) return;
  const factor = bookingMoneyFactor(current.currency);
  for (const section of spaCommissionSections)
    drafts.value[section] = current[section].map((row) => ({
      id: nextRowId++,
      label: row.label,
      duration: String(row.duration_min),
      rate: (row.rate_minor / factor).toFixed(factor === 100 ? 2 : 0),
    }));
});

function parseRates(
  rows: DraftRate[],
  factor: number,
): SpaCommissionRate[] | null {
  const rates: SpaCommissionRate[] = [];
  for (const row of rows) {
    const label = row.label.trim();
    const duration = Number(row.duration);
    const rate = Number(row.rate);
    if (
      !label ||
      !row.rate.trim() ||
      !Number.isSafeInteger(duration) ||
      duration < 1 ||
      rate < 0 ||
      !hasPrecision(rate, factor)
    )
      return null;
    rates.push({
      label,
      duration_min: duration,
      rate_minor: Math.round(rate * factor),
    });
  }
  return rates;
}

const pendingRates = computed<SpaCommissionRates | null>(() => {
  if (!settings.value) return null;
  const factor = bookingMoneyFactor(settings.value.currency);
  const standard_rates = parseRates(drafts.value.standard_rates, factor);
  const overtime_rates = parseRates(drafts.value.overtime_rates, factor);
  return standard_rates && overtime_rates
    ? { standard_rates, overtime_rates }
    : null;
});
const dirty = computed(() => {
  const current = settings.value;
  if (!current) return false;
  const pending = pendingRates.value;
  return (
    !pending ||
    spaCommissionSections.some(
      (section) =>
        JSON.stringify(pending[section]) !== JSON.stringify(current[section]),
    )
  );
});

function addRow(section: SpaCommissionSection) {
  const id = nextRowId++;
  drafts.value[section].push({ id, label: "", duration: "", rate: "" });
  void nextTick(() => document.getElementById(labelInputId(id))?.focus());
}
function moveRow(section: SpaCommissionSection, index: number, offset: number) {
  const rows = drafts.value[section];
  const target = index + offset;
  if (locked.value || target < 0 || target >= rows.length) return;
  const [row] = rows.splice(index, 1);
  rows.splice(target, 0, row);
}
async function submit() {
  const current = settings.value;
  const rates = pendingRates.value;
  if (!current || !rates || !dirty.value || locked.value) return;
  const result = await save<SpaCommissionSettings>(path.value, "PUT", {
    revision: current.revision,
    currency: current.currency,
    ...rates,
  });
  if (result) {
    settings.value = result;
    toast.success(t("spaCommission.saved"));
  }
}

const discardOpen = ref(false);
let discardDecision: Promise<boolean> | undefined;
let resolveDiscard: ((confirmed: boolean) => void) | undefined;

function confirmDiscard() {
  if (saving.value) return false;
  if (!dirty.value) return true;
  discardOpen.value = true;
  discardDecision ??= new Promise<boolean>((resolve) => {
    resolveDiscard = resolve;
  });
  return discardDecision;
}
function settleDiscard(confirmed: boolean) {
  discardOpen.value = false;
  resolveDiscard?.(confirmed);
  resolveDiscard = undefined;
  discardDecision = undefined;
}
async function refresh() {
  if (!(await confirmDiscard())) return;
  saveError.value = "";
  await load();
}
onScopeDispose(() => settleDiscard(false));
onBeforeRouteLeave(confirmDiscard);
defineExpose({ confirmDiscard, dirty, saving });
</script>

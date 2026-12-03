<template>
  <div class="space-y-3">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <h3 class="font-semibold">{{ t("selling.taxRules.title") }}</h3>
      <Button type="button" variant="subtle" @click="addRule">
        <template #prefix><Plus :size="16" aria-hidden="true" /></template>
        {{ t("selling.taxRules.add") }}
      </Button>
    </div>

    <p v-if="!rules.length" class="text-sm text-black/60">
      {{ t("selling.taxRules.empty") }}
    </p>
    <label class="block sm:max-w-md">
      <span class="label">{{ t("selling.taxRules.defaultRule") }}</span>
      <Select
        size="lg"
        variant="outline"
        :model-value="defaultRuleId ?? ''"
        :options="defaultRuleOptions"
        :disabled="defaultRuleOptions.length === 1"
        @update:model-value="defaultRuleId = $event ? String($event) : null"
      />
    </label>
    <details
      v-for="(rule, index) in rules"
      :key="rule.id"
      class="group min-w-0 rounded-xl border border-black/10"
      :open="expandedRuleIds.has(rule.id)"
      :data-tax-rule-id="rule.id"
      @toggle="toggleRule(rule.id, $event)"
    >
      <summary
        class="flex cursor-pointer list-none items-center gap-3 p-3 [&::-webkit-details-marker]:hidden"
      >
        <ChevronRight
          :size="16"
          class="shrink-0 transition-transform group-open:rotate-90"
          aria-hidden="true"
        />
        <span class="shrink-0 text-sm text-black/50">{{ index + 1 }}.</span>
        <span class="min-w-0 flex-1">
          <span class="block truncate text-sm font-semibold">{{
            ruleLabel(rule, index)
          }}</span>
          <span class="text-xs text-black/60">{{
            taxModes.includes(rule.tax_mode)
              ? t("selling.modes." + rule.tax_mode)
              : modePlaceholder || t("selling.taxMode")
          }}</span>
        </span>
        <span
          v-if="defaultRuleId === rule.id"
          class="rounded-md bg-green-50 px-2 py-1 text-xs font-medium text-green-700"
        >
          {{ t("selling.taxRules.defaultBadge") }}
        </span>
        <span class="flex shrink-0 items-center gap-1">
          <Button
            type="button"
            variant="ghost"
            class="size-8 disabled:opacity-30"
            :aria-label="t('menus.moveUp', { name: ruleLabel(rule, index) })"
            :title="t('common.moveUp')"
            :disabled="index === 0"
            @click.stop="moveRule(index, -1)"
          >
            <template #icon><ArrowUp :size="16" aria-hidden="true" /></template>
          </Button>
          <Button
            type="button"
            variant="ghost"
            class="size-8 disabled:opacity-30"
            :aria-label="t('menus.moveDown', { name: ruleLabel(rule, index) })"
            :title="t('common.moveDown')"
            :disabled="index === rules.length - 1"
            @click.stop="moveRule(index, 1)"
          >
            <template #icon
              ><ArrowDown :size="16" aria-hidden="true"
            /></template>
          </Button>
        </span>
      </summary>
      <div class="space-y-3 border-t border-black/10 p-3">
        <div class="flex flex-wrap items-end gap-3">
          <label class="min-w-0 basis-full sm:basis-0 sm:flex-1">
            <span class="label">{{ t("selling.taxRules.name") }}</span>
            <TextInput v-model.trim="rule.tax_name" required maxlength="120" />
          </label>
          <label>
            <span class="label">{{ t("selling.taxMode") }}</span>
            <Select
              :model-value="
                taxModes.includes(rule.tax_mode) ? rule.tax_mode : undefined
              "
              :options="modeOptions"
              :placeholder="modePlaceholder || t('selling.taxMode')"
              @update:model-value="changeTaxMode(rule, $event)"
            />
          </label>
          <Button type="button" variant="ghost" @click="removeRule(rule.id)">
            {{ t("selling.taxRules.remove") }}
          </Button>
        </div>

        <div class="grid gap-3 md:grid-cols-3">
          <fieldset
            v-for="(level, index) in levels"
            :key="level.name"
            class="min-w-0 space-y-2 rounded-lg border border-black/10 p-3"
          >
            <legend class="px-1 text-sm font-semibold">
              {{ t("selling.taxRules.level", { number: index + 1 }) }}
            </legend>
            <label class="block">
              <span class="label">{{ t("selling.taxRules.levelName") }}</span>
              <TextInput v-model.trim="rule[level.name]" maxlength="120" />
            </label>
            <label class="block">
              <span class="label">{{ t("selling.taxRate") }}</span>
              <TextInput
                v-model.number="rule[level.rate]"
                type="number"
                min="0"
                max="100"
                step="any"
                required
              />
            </label>
            <Checkbox
              v-model="rule[level.afterDiscount]"
              :label="t('selling.taxRules.afterDiscount')"
            />
            <Checkbox
              v-for="{ field, number } in level.includes"
              :key="field"
              v-model="rule[field]"
              :label="t('selling.taxRules.includeTax', { number })"
            />
          </fieldset>
        </div>
      </div>
    </details>
  </div>
</template>

<script setup lang="ts">
import { Button, Checkbox, Select, TextInput } from "frappe-ui";
import { ArrowDown, ArrowUp, ChevronRight, Plus } from "lucide-vue-next";
import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  posTaxModes,
  type PosTaxMode,
  type PosTaxRule,
} from "../../../../shared/posProfile";

const props = withDefaults(
  defineProps<{
    taxModes?: readonly PosTaxMode[];
    modePlaceholder?: string;
  }>(),
  { taxModes: () => posTaxModes },
);

const rules = defineModel<PosTaxRule[]>({ required: true });
const defaultRuleId = defineModel<string | null>("defaultRuleId", {
  required: true,
});
const { t } = useI18n();
const expandedRuleIds = ref(new Set<string>());
const ruleLabel = (rule: PosTaxRule, index: number) =>
  rule.tax_name || t("selling.taxRules.rule", { number: index + 1 });
const modeOptions = computed(() =>
  props.taxModes.map((mode) => ({
    label: t("selling.modes." + mode),
    value: mode,
  })),
);
const defaultRuleOptions = computed(() => [
  { label: t("selling.taxRules.noDefaultRule"), value: "" },
  ...rules.value
    .filter(({ tax_name }) => tax_name)
    .map(({ id, tax_name }) => ({
      label: tax_name,
      value: id,
    })),
]);
const levels = [
  {
    name: "tax_1_name",
    rate: "tax_1_rate",
    afterDiscount: "calculate_tax_1_after_discount",
    includes: [],
  },
  {
    name: "tax_2_name",
    rate: "tax_2_rate",
    afterDiscount: "calculate_tax_2_after_discount",
    includes: [{ field: "calculate_tax_2_after_adding_tax_1", number: 1 }],
  },
  {
    name: "tax_3_name",
    rate: "tax_3_rate",
    afterDiscount: "calculate_tax_3_after_discount",
    includes: [
      { field: "calculate_tax_3_after_adding_tax_1", number: 1 },
      { field: "calculate_tax_3_after_adding_tax_2", number: 2 },
    ],
  },
] as const;

function changeTaxMode(rule: PosTaxRule, value: unknown) {
  if (typeof value === "string" && props.taxModes.includes(value as PosTaxMode))
    rule.tax_mode = value as PosTaxMode;
}

function addRule() {
  const id = "tax_" + crypto.randomUUID().replaceAll("-", "");
  rules.value = [
    ...rules.value,
    {
      id,
      tax_name: "",
      tax_mode: "exclusive",
      tax_1_name: "",
      tax_1_rate: 0,
      calculate_tax_1_after_discount: true,
      tax_2_name: "",
      tax_2_rate: 0,
      calculate_tax_2_after_adding_tax_1: false,
      calculate_tax_2_after_discount: true,
      tax_3_name: "",
      tax_3_rate: 0,
      calculate_tax_3_after_adding_tax_1: false,
      calculate_tax_3_after_adding_tax_2: false,
      calculate_tax_3_after_discount: true,
    },
  ];
  expandedRuleIds.value.add(id);
}

function toggleRule(id: string, event: Event) {
  if ((event.currentTarget as HTMLDetailsElement).open)
    expandedRuleIds.value.add(id);
  else expandedRuleIds.value.delete(id);
}

function moveRule(index: number, offset: -1 | 1) {
  const target = index + offset;
  if (target < 0 || target >= rules.value.length) return;
  const reordered = [...rules.value];
  [reordered[index], reordered[target]] = [reordered[target], reordered[index]];
  rules.value = reordered;
}

function removeRule(id: string) {
  rules.value = rules.value.filter((rule) => rule.id !== id);
  expandedRuleIds.value.delete(id);
  if (defaultRuleId.value === id) defaultRuleId.value = null;
}
</script>

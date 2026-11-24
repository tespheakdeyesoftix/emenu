<template>
  <details class="rounded-md border border-outline-gray-2 p-3 text-sm">
    <summary class="cursor-pointer font-semibold">
      {{ t("receiptDesign.formats") }}
    </summary>
    <div class="mt-3 grid gap-3 sm:grid-cols-2">
      <div v-for="field in fields" :key="field.key">
        <label class="block">
          <span class="label">{{ t(field.label) }}</span>
          <select
            v-model="choices[field.key]"
            class="w-full rounded-md border border-outline-gray-2 px-2 py-1"
          >
            <option value="">{{ t("receiptDesign.originalFormat") }}</option>
            <option
              v-for="preset in field.presets"
              :key="preset"
              :value="preset"
            >
              {{ preset }}
            </option>
            <option value="custom">
              {{ t("receiptDesign.customFormat") }}
            </option>
          </select>
        </label>
        <input
          v-if="choices[field.key] === 'custom'"
          v-model="custom[field.key]"
          maxlength="80"
          class="mt-2 w-full rounded-md border border-outline-gray-2 px-2 py-1 font-mono"
          :aria-label="t(field.label)"
          :placeholder="field.presets[0]"
        />
      </div>
    </div>
    <p class="my-2 text-ink-gray-6">{{ t("receiptDesign.formatHint") }}</p>
    <p v-if="error" role="alert" class="my-2 text-red-700">{{ error }}</p>
    <Button type="button" @click="apply">{{
      t("receiptDesign.applyFormats")
    }}</Button>
  </details>
</template>
<script setup lang="ts">
import { computed, reactive, ref, watch } from "vue";
import { Button } from "frappe-ui";
import { useI18n } from "vue-i18n";
import { isMap, isScalar, parseDocument } from "yaml";
import {
  datePresets,
  currencyPresets,
  validateReceiptFormat,
  type FormatKey,
} from "../../receiptFormats";
const source = defineModel<string>({ required: true });
const { t } = useI18n();
const fields: { key: FormatKey; label: string; presets: string[] }[] = [
  {
    key: "date_format",
    label: "receiptDesign.dateFormat",
    presets: datePresets,
  },
  {
    key: "currency_format",
    label: "receiptDesign.currencyFormat",
    presets: currencyPresets,
  },
];
const choices = reactive({ date_format: "", currency_format: "" });
const custom = reactive({ date_format: "", currency_format: "" });
const error = ref("");
const document = computed(() => parseDocument(source.value));
for (const { key, presets } of fields) {
  watch(
    () => document.value.get(key),
    (value) => {
      const pattern = typeof value === "string" ? value : "";
      choices[key] = pattern && !presets.includes(pattern) ? "custom" : pattern;
      custom[key] = pattern;
    },
    { immediate: true },
  );
}
function apply() {
  error.value = "";
  try {
    const doc = document.value.clone();
    const root = doc.contents;
    if (doc.errors.length || !isMap(root) || !root.items.length)
      throw new Error(t("receiptDesign.fixYaml"));
    const changes: { start: number; end: number; text: string }[] = [];
    const additions: string[] = [];
    let changed = false;
    let rewrite = !!root.flow;
    for (const { key } of fields) {
      const selected = choices[key];
      const value = selected
        ? validateReceiptFormat(
            key,
            selected === "custom" ? custom[key] : selected,
          )
        : null;
      if ((doc.get(key) ?? null) === value) continue;
      changed = true;
      const node = doc.get(key, true);
      const quoted = JSON.stringify(value);
      if (!doc.has(key)) additions.push(key + ": " + quoted);
      else if (
        isScalar(node) &&
        node.range &&
        node.range[1] > node.range[0] &&
        !source.value.slice(node.range[0], node.range[1]).includes("\n")
      )
        changes.push({
          start: node.range[0],
          end: node.range[1],
          text: quoted,
        });
      else rewrite = true;
      doc.set(key, value);
    }
    if (!changed) return;
    if (rewrite) {
      source.value = doc.toString({ lineWidth: 0 });
      return;
    }
    if (additions.length && root.range) {
      const start = root.range[0];
      const indent = source.value.slice(
        source.value.lastIndexOf("\n", start - 1) + 1,
        start,
      );
      changes.push({
        start,
        end: start,
        text: additions.join("\n" + indent) + "\n" + indent,
      });
    }
    let yaml = source.value;
    for (const change of changes.sort((a, b) => b.start - a.start))
      yaml = yaml.slice(0, change.start) + change.text + yaml.slice(change.end);
    source.value = yaml;
  } catch (cause) {
    error.value = cause instanceof Error ? cause.message : String(cause);
  }
}
</script>

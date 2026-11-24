<template>
  <details
    v-if="tables.length"
    class="rounded-md border border-outline-gray-2 p-3 text-sm"
  >
    <summary class="cursor-pointer font-semibold">
      {{ t("receiptDesign.tableHeaders") }}
    </summary>
    <fieldset
      v-for="(table, index) in tables"
      :key="index"
      class="mt-3 space-y-2"
    >
      <legend class="font-medium">{{ table.label }}</legend>
      <div class="flex flex-wrap items-center gap-4">
        <label class="flex items-center gap-1">
          <input
            type="checkbox"
            :checked="table.underline"
            @change="change(index, 'underline', checked($event))"
          />
          {{ t("receiptDesign.headerUnderline") }}
        </label>
        <label
          v-for="field in colors"
          :key="field.key"
          class="flex items-center gap-1"
        >
          <input
            type="checkbox"
            :checked="!!table[field.key]"
            @change="
              change(
                index,
                field.key,
                checked($event) ? field.initial : undefined,
              )
            "
          />
          {{ t(field.label) }}
          <input
            v-if="table[field.key]"
            type="color"
            :value="table[field.key]"
            :aria-label="t(field.label)"
            @change="
              change(
                index,
                field.key,
                ($event.target as HTMLInputElement).value,
              )
            "
          />
        </label>
      </div>
    </fieldset>
  </details>
</template>
<script setup lang="ts">
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { isMap, isSeq, parseDocument, visit, type YAMLMap } from "yaml";

const source = defineModel<string>({ required: true });
const { t } = useI18n();
const colors = [
  {
    key: "background",
    label: "receiptDesign.headerBackground",
    initial: "#eeeeee",
  },
  { key: "color", label: "receiptDesign.headerText", initial: "#000000" },
] as const;
const doc = computed(() => parseDocument(source.value));
function tableMaps(document: ReturnType<typeof parseDocument>) {
  const maps: YAMLMap[] = [];
  if (!document.errors.length)
    visit(document, {
      Map(_, map) {
        if (isSeq(map.get("items")) || isSeq(map.get("payments")))
          maps.push(map);
      },
    });
  return maps;
}
const tables = computed(() =>
  tableMaps(doc.value).map((map) => {
    const columns = map.get("items") ?? map.get("payments");
    const header = map.get("header");
    const read = (key: string) => (isMap(header) ? header.get(key) : undefined);
    return {
      label: isSeq(columns)
        ? columns.items
            .filter(isMap)
            .map((col) => col.get("label") || col.get("field"))
            .join(" · ")
        : "",
      underline: read("underline") === true,
      background: String(read("background") ?? ""),
      color: String(read("color") ?? ""),
    };
  }),
);
function checked(event: Event) {
  return (event.target as HTMLInputElement).checked;
}
function change(
  index: number,
  key: "underline" | "color" | "background",
  value: string | boolean | undefined,
) {
  const document = doc.value.clone();
  const map = tableMaps(document)[index];
  if (!map) return;
  let header = map.get("header");
  if (!isMap(header)) {
    header = document.createNode({});
    map.set("header", header);
  }
  if (!isMap(header)) return;
  if (value === undefined) header.delete(key);
  else header.set(key, value);
  header.flow = true;
  source.value = document.toString({ lineWidth: 0 });
}
</script>

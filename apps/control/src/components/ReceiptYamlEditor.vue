<template>
  <div class="flex flex-wrap items-center justify-between gap-2">
    <h4 class="text-sm font-semibold">YAML</h4>
    <div class="flex flex-wrap gap-2">
      <Button type="button" @click="fileInput?.click()">{{ t("receiptDesign.openYaml") }}</Button>
      <Button type="button" @click="download">{{ t("receiptDesign.downloadYaml") }}</Button>
      <input ref="fileInput" type="file" accept=".yaml,.yml" hidden @change="openFile" />
    </div>
  </div>
  <p v-if="fileError" role="alert" class="text-sm text-red-700">{{ fileError }}</p>
  <div ref="host" class="yaml-editor rounded-md border border-outline-gray-2" />
</template>

<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref, watch } from "vue";
import { Button } from "frappe-ui";
import { useI18n } from "vue-i18n";
import { maxReceiptYamlLength } from "../../receiptDesign";
import { downloadBlob } from "../utils/downloadBlob";
import {
  defaultKeymap,
  history,
  historyKeymap,
  indentWithTab,
} from "@codemirror/commands";
import {
  defaultHighlightStyle,
  indentOnInput,
  syntaxHighlighting,
} from "@codemirror/language";
import { yaml } from "@codemirror/lang-yaml";
import {
  EditorView,
  highlightActiveLine,
  keymap,
  lineNumbers,
} from "@codemirror/view";

const source = defineModel<string>({ required: true });
const props = defineProps<{ filename: string }>();
const { t } = useI18n();
const fileInput = ref<HTMLInputElement>();
const fileError = ref("");
const openedFilename = ref("");
const host = ref<HTMLElement>();
let editor: EditorView | undefined;
let readId = 0;

async function openFile(event: Event) {
  const input = event.currentTarget as HTMLInputElement;
  const file = input.files?.[0];
  input.value = "";
  if (!file) return;
  const current = ++readId;
  fileError.value = "";
  try {
    // One UTF-16 code unit needs at most three UTF-8 bytes, plus an optional BOM.
    if (file.size > maxReceiptYamlLength * 3 + 3) {
      fileError.value = t("receiptDesign.fileTooLarge", { limit: maxReceiptYamlLength });
      return;
    }
    const text = await file.text();
    if (current !== readId || !editor) return;
    if (text.length > maxReceiptYamlLength) {
      fileError.value = t("receiptDesign.fileTooLarge", { limit: maxReceiptYamlLength });
      return;
    }
    editor.dispatch({
      changes: { from: 0, to: editor.state.doc.length, insert: text },
      selection: { anchor: 0 },
      scrollIntoView: true,
      userEvent: "input.replace",
    });
    openedFilename.value = file.name;
    editor.focus();
  } catch {
    if (current === readId) fileError.value = t("receiptDesign.fileReadError");
  }
}

function download() {
  downloadBlob(new Blob([source.value], { type: "application/yaml;charset=utf-8" }), openedFilename.value || props.filename);
}

onMounted(() => {
  editor = new EditorView({
    doc: source.value,
    parent: host.value,
    extensions: [
      yaml(),
      lineNumbers(),
      highlightActiveLine(),
      history(),
      indentOnInput(),
      syntaxHighlighting(defaultHighlightStyle),
      keymap.of([...defaultKeymap, ...historyKeymap, indentWithTab]),
      EditorView.contentAttributes.of({
        "aria-label": "Template YAML",
        spellcheck: "false",
      }),
      EditorView.updateListener.of((update) => {
        if (update.docChanged) source.value = update.state.doc.toString();
      }),
    ],
  });
});
watch(source, (value) => {
  if (editor && value !== editor.state.doc.toString())
    editor.dispatch({
      changes: { from: 0, to: editor.state.doc.length, insert: value },
    });
});
onBeforeUnmount(() => {
  readId++;
  editor?.destroy();
});
</script>
<style scoped>
.yaml-editor {
  overflow: hidden;
}
.yaml-editor :deep(.cm-editor) {
  height: var(--yaml-height, min(49dvh, 32rem));
  font-size: 13px;
}
.yaml-editor :deep(.cm-scroller) {
  overflow: auto;
}
</style>

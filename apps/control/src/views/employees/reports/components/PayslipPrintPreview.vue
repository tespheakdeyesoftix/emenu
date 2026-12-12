<template>
  <iframe
    ref="frame"
    :title="title"
    :srcdoc="html"
    sandbox="allow-same-origin"
    class="block h-[62vh] min-h-72 w-full rounded-lg border border-outline-gray-1 bg-white"
    @load="prepare"
  />
</template>

<script setup lang="ts">
import { onBeforeUnmount, onMounted, useTemplateRef } from "vue";
import { paginatePayslipDocument } from "./payslipPrintDocument";

defineProps<{ html: string; title: string }>();
const frame = useTemplateRef<HTMLIFrameElement>("frame");

function fit() {
  const doc = frame.value?.contentDocument;
  const source = doc?.querySelector<HTMLElement>("[data-payslip-document]");
  const sheet = source?.querySelector<HTMLElement>(".employee-slip-sheet");
  if (!doc || !source || !sheet) return;
  source.style.setProperty(
    "--employee-slip-preview-zoom",
    String(Math.min(1, doc.documentElement.clientWidth / sheet.offsetWidth)),
  );
}

async function prepare() {
  const doc = frame.value?.contentDocument;
  if (!doc) return;
  await doc.fonts.ready;
  if (frame.value?.contentDocument !== doc) return;
  paginatePayslipDocument(doc);
  fit();
}

const observer = new ResizeObserver(fit);
onMounted(() => {
  if (frame.value) observer.observe(frame.value);
});
onBeforeUnmount(() => observer.disconnect());
</script>

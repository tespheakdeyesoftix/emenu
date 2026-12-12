<template>
  <div>
    <div hidden>
      <div
        ref="source"
        class="employee-slip-document"
        data-payslip-document
        :data-layout="settings.layout"
        :data-per-page="settings.perPage"
        :data-cut-lines="settings.cutLines"
        :data-component-columns="settings.componentColumns"
      >
        <PayslipPrintCard
          v-for="payslip in payslips"
          :key="payslip.id"
          :payslip="payslip"
          :business-name="data.businessName"
          :period="period"
          :run-reference="runReference"
          :status="status"
          :components="visibleComponents"
          :columns-per-table="columnsPerTable"
          :hide-zero-amounts="settings.hideZeroAmounts"
          :show-branch="settings.showBranch"
          :totals-display="settings.totalsDisplay"
          :label="reportComponentLabel"
          :translate="translate"
        />
      </div>
    </div>
    <PayslipPrintPreview
      v-if="preview"
      :html="preview"
      :title="translate('payroll.payslipReport.title')"
    />
    <p v-else-if="!payslips.length" class="m-0 text-sm text-ink-gray-6">
      {{ t("payroll.noPayslips") }}
    </p>
    <PayslipPrintSettings
      v-if="settingsOpen"
      :settings="settings"
      :employees="employeeOptions"
      :components="componentOptions"
      @save="saveSettings"
      @close="settingsOpen = false"
    />
  </div>
</template>

<script setup lang="ts">
import { computed, ref, useTemplateRef, watch } from "vue";
import { useI18n } from "vue-i18n";
import type { PayrollPrintData } from "../../../../../../shared/employeePayroll";
import type { ControlLocale } from "../../../i18n";
import { printFontFaces } from "../../reports/sale_reports/services/printSaleSummaryDocument";
import { usePayrollComponentLabel } from "../composables/useEmployeePayroll";
import { usePayslipPrintSettings } from "../composables/usePayslipPrintSettings";
import {
  payrollPeriod,
  payrollRunReference,
  payrollStatusLabels,
} from "../payrollPresentation";
import PayslipPrintCard from "./components/PayslipPrintCard.vue";
import PayslipPrintPreview from "./components/PayslipPrintPreview.vue";
import PayslipPrintSettings from "./components/PayslipPrintSettings.vue";
import { payslipPrintDocument } from "./components/payslipPrintDocument";

const props = defineProps<{
  data: PayrollPrintData;
  locale: ControlLocale;
  translate: (key: string) => string;
}>();
const { t } = useI18n();
const reportComponentLabel = usePayrollComponentLabel((key) =>
  props.translate(key),
);
const {
  settings,
  saveSettings,
  employeeOptions,
  components,
  visibleComponents,
  payslips,
  componentLabel,
} = usePayslipPrintSettings(props);
const columnsPerTable = computed(() => {
  const { componentColumns, layout, perPage } = settings.value;
  if (!componentColumns) return 0;
  return layout === "cards" && perPage > 1 ? 4 : 8;
});
const componentOptions = computed(() =>
  components.value.map((component) => ({
    code: component.code,
    label: componentLabel(component),
  })),
);
const period = computed(() => payrollPeriod(props.data.run));
const runReference = computed(() => payrollRunReference(props.data.run.id));
const status = computed(() =>
  props.translate(payrollStatusLabels[props.data.run.status]),
);
const source = useTemplateRef<HTMLElement>("source");
const preview = ref("");
const settingsOpen = ref(false);

function openSettings() {
  settingsOpen.value = true;
}

function printDocument() {
  return source.value && payslips.value.length
    ? payslipPrintDocument(source.value.outerHTML, props.locale)
    : "";
}

watch(
  [
    source,
    settings,
    payslips,
    visibleComponents,
    () => props.locale,
    () => props.data,
  ],
  () => {
    preview.value = printDocument().replace("/*FONT_FACES*/", () =>
      printFontFaces(),
    );
  },
  { flush: "post" },
);

defineExpose({ openSettings, printDocument });
</script>

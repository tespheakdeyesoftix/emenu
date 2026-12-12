<template>
  <article class="employee-slip-card">
    <header class="employee-slip-header">
      <div>
        <p v-if="showBranch" class="employee-slip-business">
          {{ businessName }}
        </p>
        <h2>{{ payslip.employeeName }}</h2>
        <p>
          {{
            [payslip.employeeCode, showBranch ? payslip.branchName : null]
              .filter(Boolean)
              .join(" · ")
          }}
        </p>
      </div>
      <div class="employee-slip-info">
        <strong>{{ translate("payroll.payslip") }}</strong> · {{ runReference }}
        <p>{{ period }}</p>
        <p v-if="payslip.paidOn">
          {{ translate("payroll.paid") }} ·
          {{ formatBusinessDate(payslip.paidOn) }}
        </p>
        <p v-else>{{ status }}</p>
      </div>
    </header>
    <PayslipBreakdown
      :payslip="payslip"
      :components="components"
      :columns-per-table="columnsPerTable"
      :hide-zero-amounts="hideZeroAmounts"
      :label="label"
      :net-pay-label="
        totalsDisplay === 'net' ? translate('payroll.net') : undefined
      "
    />
    <dl
      v-if="totalsDisplay !== 'net'"
      class="employee-slip-totals"
      :class="`employee-slip-totals--${totalsDisplay}`"
    >
      <div>
        <dt>{{ translate("payroll.gross") }}</dt>
        <dd>{{ formatPosAmount(payslip.grossMinor, payslip.currency) }}</dd>
      </div>
      <div class="employee-slip-deduction">
        <dt>{{ translate("payroll.deductions") }}</dt>
        <dd>{{ formatPosAmount(payslip.deductionMinor, payslip.currency) }}</dd>
      </div>
      <div class="employee-slip-net">
        <dt>{{ translate("payroll.net") }}</dt>
        <dd>{{ formatPosAmount(payslip.netMinor, payslip.currency) }}</dd>
      </div>
    </dl>
  </article>
</template>

<script setup lang="ts">
import type {
  PayrollComponent,
  PayrollPayslip,
} from "../../../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../../../utils/currency";
import { formatBusinessDate } from "../../../../utils/salesTable";
import type { PayslipPrintPreferences } from "../../composables/usePayslipPrintSettings";
import PayslipBreakdown from "./PayslipBreakdown.vue";

defineProps<{
  payslip: PayrollPayslip;
  businessName: string;
  period: string;
  runReference: string;
  status: string;
  components: PayrollComponent[];
  columnsPerTable: number;
  hideZeroAmounts: boolean;
  showBranch: boolean;
  totalsDisplay: PayslipPrintPreferences["totalsDisplay"];
  label: (component: PayrollComponent) => string;
  translate: (key: string) => string;
}>();
</script>

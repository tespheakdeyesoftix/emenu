<template>
  <div v-if="columnsPerTable && tables.length" class="employee-slip-tables">
    <table
      v-for="columns in tables"
      :key="columns[0].key"
      class="employee-slip-component-table"
    >
      <thead>
        <tr>
          <th
            v-for="column in columns"
            :key="column.key"
            scope="col"
            :class="{
              'employee-slip-deduction': column.deduct,
              'employee-slip-net': column.net,
            }"
          >
            {{ column.label }}
          </th>
        </tr>
      </thead>
      <tbody>
        <tr>
          <td
            v-for="column in columns"
            :key="column.key"
            :class="{
              'employee-slip-deduction': column.deduct,
              'employee-slip-net': column.net,
            }"
          >
            {{
              column.amount === undefined
                ? "—"
                : formatPosAmount(column.amount, payslip.currency)
            }}
          </td>
        </tr>
      </tbody>
    </table>
  </div>
  <dl v-else-if="rows.length" class="employee-slip-breakdown">
    <div
      v-for="row in rows"
      :key="row.key"
      :class="{
        'employee-slip-deduction': row.deduct,
        'employee-slip-net': row.net,
      }"
    >
      <dt>{{ row.label }}</dt>
      <dd>{{ formatPosAmount(row.amount, payslip.currency) }}</dd>
    </div>
  </dl>
</template>

<script setup lang="ts">
import { computed } from "vue";
import type {
  PayrollComponent,
  PayrollPayslip,
} from "../../../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../../../utils/currency";

const props = defineProps<{
  payslip: PayrollPayslip;
  components: PayrollComponent[];
  columnsPerTable: number;
  hideZeroAmounts: boolean;
  label: (component: PayrollComponent) => string;
  netPayLabel?: string;
}>();
const entries = computed(() =>
  props.components.flatMap((component) => {
    const amount = props.payslip.componentAmounts[component.code];
    if (props.hideZeroAmounts && amount === 0) return [];
    const deduct = component.direction === "deduction";
    return [
      {
        key: `component:${component.code}`,
        label: props.label(component),
        amount: deduct && amount ? -amount : amount,
        deduct,
        net: false,
      },
    ];
  }),
);
const netPay = computed(() =>
  props.netPayLabel === undefined
    ? undefined
    : {
        key: "net-pay",
        label: props.netPayLabel,
        amount: props.payslip.netMinor,
        deduct: false,
        net: true,
      },
);
const rows = computed(() => {
  const components = entries.value.filter(
    (entry): entry is typeof entry & { amount: number } =>
      entry.amount !== undefined,
  );
  if (netPay.value) components.push(netPay.value);
  return components;
});
const tables = computed(() => {
  const width = props.columnsPerTable;
  if (!width) return [];
  const columns = entries.value;
  const groups = Array.from(
    { length: Math.ceil(columns.length / width) },
    (_, index) => columns.slice(index * width, (index + 1) * width),
  );
  const net = netPay.value;
  if (!net) return groups;
  const last = groups.at(-1);
  if (!last) return [[net]];
  last.push(net);
  return groups;
});
</script>

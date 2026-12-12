import type { PayrollPrintData } from "../../../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../../../utils/currency";
import { formatBusinessDate } from "../../../../utils/salesTable";
import type { PaymentAcknowledgmentPrintSettings } from "../../composables/usePaymentAcknowledgmentPrintSettings";

type Payslip = PayrollPrintData["payslips"][number];

export function paymentAcknowledgmentContent(
  payslips: Payslip[],
  settings: PaymentAcknowledgmentPrintSettings,
  {
    header,
    signature,
    text,
    label,
  }: {
    header: (branch?: string | null) => string;
    signature: (label: string) => string;
    text: (value: string) => string;
    label: (key: string) => string;
  },
) {
  const ids = new Set(settings.payslipIds);
  const rows = ids.size ? payslips.filter(({ id }) => ids.has(id)) : payslips;
  if (!rows.length) return "";

  const money = (row: Payslip) =>
    text(formatPosAmount(row.netMinor, row.currency));
  const date = (row: Payslip) =>
    row.payment ? text(formatBusinessDate(row.payment.paidOn)) : "";
  const method = (row: Payslip) =>
    row.payment ? label(`payroll.methods.${row.payment.method}`) : "";
  const reference = (row: Payslip) => text(row.payment?.reference ?? "");

  if (settings.layout === "table") {
    const headings = [
      "employee.name",
      ...(settings.showBranch ? ["payroll.branch"] : []),
      "payroll.net",
      "payroll.paymentDate",
      "payroll.paymentMethod",
      "payroll.paymentReference",
      "payroll.acknowledgmentReport.employeeSignature",
    ];
    return `<section class="acknowledgment-table">${header()}
      <p>${label("payroll.acknowledgmentReport.tableStatement")}</p>
      <table><thead><tr>${headings.map((key) => `<th scope="col">${label(key)}</th>`).join("")}</tr></thead>
      <tbody>${rows
        .map(
          (row) => `<tr>
        <th scope="row">${text(row.employeeName)}<small>${text(row.employeeCode)}</small></th>
        ${settings.showBranch ? `<td>${text(row.branchName)}</td>` : ""}
        <td class="numeric">${money(row)}</td>
        <td class="payment-date">${date(row) || "—"}</td>
        <td>${method(row) || "—"}</td>
        <td>${reference(row) || "—"}</td>
        <td class="employee-signature"><span class="line"></span></td>
      </tr>`,
        )
        .join("")}</tbody></table>
      <footer class="signatures">${signature("payroll.paidBy")}</footer>
    </section>`;
  }

  const field = (
    key: string,
    value: string,
  ) => `<div class="field"><dt>${label(key)}</dt>
    <dd>${value || '<span class="blank"></span>'}</dd></div>`;
  return rows
    .map(
      (row) => `<section class="acknowledgment-form">${header(row.branchName)}
    <dl>${field("employee.name", text(`${row.employeeName} · ${row.employeeCode}`))}
    ${field("payroll.net", money(row))}
    ${field("payroll.paymentDate", date(row))}
    ${field("payroll.paymentMethod", method(row))}
    ${field("payroll.paymentReference", reference(row))}</dl>
    <p>${label("payroll.acknowledgmentText")}</p>
    <div class="signatures">${signature("payroll.receivedBy")}${signature("payroll.paidBy")}</div>
  </section>`,
    )
    .join("");
}

export const paymentAcknowledgmentStyles = `
  .acknowledgment-table table{margin-bottom:4mm}
  .acknowledgment-table td,.acknowledgment-table th{vertical-align:middle;padding:2mm}
  .acknowledgment-table .payment-date{white-space:nowrap}
  .acknowledgment-table .employee-signature{width:44mm;height:13mm;padding:2mm 3mm}
  .employee-signature .line{display:block;margin:3mm 0 0}
  .acknowledgment-table tbody tr:last-child{break-after:avoid}
  .acknowledgment-table footer{max-width:85mm;margin:9mm 0 0 auto;break-before:avoid}
  .acknowledgment--compact h1{font-size:14pt}
  .acknowledgment--compact header{padding-bottom:2mm;margin-bottom:2mm}
  .acknowledgment--compact .acknowledgment-form{break-inside:avoid}
  .acknowledgment--compact .acknowledgment-form + .acknowledgment-form{break-before:auto;border-top:1px dashed #98a2b3;margin-top:5mm;padding-top:5mm}
  .acknowledgment--compact dl{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));column-gap:4mm;margin:2mm 0}
  .acknowledgment--compact .field{grid-template-columns:minmax(0,2fr) minmax(0,3fr);gap:2mm;padding:1.5mm 0;overflow-wrap:anywhere}
  .acknowledgment--compact .blank{width:min(100%,30mm)}
  .acknowledgment--compact .signatures{margin-top:8mm}
  .acknowledgment--compact .acknowledgment-table td,.acknowledgment--compact .acknowledgment-table th{padding:1mm 2mm}
  .acknowledgment--compact .acknowledgment-table .employee-signature{height:10mm}
`;

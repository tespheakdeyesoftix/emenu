import type {
  PayrollComponent,
  PayrollPrintData,
} from "../../../../../shared/employeePayroll";
import { formatPosAmount } from "../../utils/currency";
import type { PaymentAcknowledgmentPrintSettings } from "./composables/usePaymentAcknowledgmentPrintSettings";
import type { PayrollRegisterPrintSettings } from "./composables/usePayrollRegisterPrintSettings";
import {
  payrollPeriod,
  payrollPrintComponents,
  payrollRegisterSignatureKeys,
  payrollRunReference,
  payrollStatusLabels,
} from "./payrollPresentation";
import {
  paymentAcknowledgmentContent,
  paymentAcknowledgmentStyles,
} from "./reports/components/paymentAcknowledgmentContent";

type Translate = (
  key: string,
  values?: Record<string, string | number>,
) => string;
type PayrollPrintOptions =
  | { type: "register"; settings: PayrollRegisterPrintSettings }
  | { type: "acknowledgment"; settings: PaymentAcknowledgmentPrintSettings };
const escape = (value: string) =>
  value
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");

export function payrollPrintDocument(
  data: PayrollPrintData,
  options: PayrollPrintOptions,
  locale: string,
  t: Translate,
  componentLabel: (component: PayrollComponent) => string,
) {
  const { run, businessName, payslips } = data;
  const register = options.type === "register";
  const landscape = register || options.settings.layout === "table";
  const { showBranch } = options.settings;
  const businessLabel = businessName.trim().toLowerCase();
  const branchNames = [
    run.branchName,
    ...payslips.map(({ branchName }) => branchName),
  ];
  const showBusiness =
    showBranch ||
    !branchNames.some((name) => name?.trim().toLowerCase() === businessLabel);
  const title = t(
    register ? "payroll.approvalRegister" : "payroll.paymentAcknowledgment",
  );
  const forReview = ["draft", "pending", "changesRequested"].includes(
    run.status,
  );
  const status = t(
    forReview ? "payroll.forReview" : payrollStatusLabels[run.status],
  );
  const header = (heading: string, branch?: string | null) => `<header>
    ${showBusiness ? `<div class="business">${escape(businessName)}</div>` : ""}<h1>${escape(heading)}</h1>
    <div>${escape(payrollPeriod(run))}${showBranch ? ` · ${escape(branch ?? run.branchName ?? t("payroll.allBranches"))}` : ""}</div>
    <div class="meta">${escape(payrollRunReference(run.id))} · ${escape(t("payroll.revision", { revision: run.revision }))} ·
    ${escape(t(payrollStatusLabels[run.status]))}</div>
  </header>`;
  const signature = (
    label: string,
    name?: string | null,
  ) => `<div><div class="line"></div>
    <strong>${escape(t(label))}</strong>${name ? ` · ${escape(name)}` : ""}
    <div class="date">${escape(t("payroll.signatureDate"))} ____________________</div></div>`;
  const signerNames = {
    preparedBy: data.preparedBy,
    reviewedBy: null,
    approvedBy: data.approvedBy,
  };
  const registerSettings = register ? options.settings : undefined;
  const signatureLines = registerSettings?.showSignatures
    ? payrollRegisterSignatureKeys
        .filter((key) => registerSettings.signatures[key])
        .map((key) => signature(`payroll.${key}`, signerNames[key]))
        .join("")
    : "";
  const approvalSignatures = signatureLines
    ? `<div class="signatures">${signatureLines}</div>`
    : "";

  const hiddenCodes = new Set(registerSettings?.hiddenCodes);
  const usedComponents = payrollPrintComponents(data).filter(
    ({ code }) => !hiddenCodes.has(code),
  );
  const componentGroups = Array.from(
    { length: Math.max(1, Math.ceil(usedComponents.length / 6)) },
    (_, index) => usedComponents.slice(index * 6, (index + 1) * 6),
  );
  const currencies = [
    ...new Set(payslips.map(({ currency }) => currency)),
  ].sort();
  function tables(components: PayrollComponent[], includeTotals: boolean) {
    return currencies
      .map((currency) => {
        const money = (amount: number) =>
          escape(formatPosAmount(amount, currency));
        const rows = payslips.filter(
          (payslip) => payslip.currency === currency,
        );
        const columns = [
          ...components.map((component) => ({
            label: componentLabel(component),
            amount: (row: (typeof rows)[number]) =>
              row.componentAmounts[component.code],
          })),
          ...(includeTotals
            ? [
                {
                  label: t("payroll.gross"),
                  amount: (row: (typeof rows)[number]) => row.grossMinor,
                },
                {
                  label: t("payroll.deductions"),
                  amount: (row: (typeof rows)[number]) => row.deductionMinor,
                },
                {
                  label: t("payroll.net"),
                  amount: (row: (typeof rows)[number]) => row.netMinor,
                },
              ]
            : []),
        ];
        return `<table><thead><tr><th colspan="${columns.length + 1}">${currency} ·
        ${escape(t("payroll.employeeCount", { count: rows.length }))} · ${escape(status)} ·
        ${escape(t("payroll.revision", { revision: run.revision }))}</th></tr><tr>
        <th scope="col">${escape(t("employee.name"))}</th>
        ${columns.map(({ label }) => `<th scope="col" class="numeric">${escape(label)}</th>`).join("")}</tr></thead>
        <tbody>${rows
          .map(
            (row) => `<tr><th scope="row">${escape(row.employeeName)}
          <small>${escape(row.employeeCode)}${showBranch && !run.branchId ? ` · ${escape(row.branchName)}` : ""}</small></th>
          ${columns
            .map(({ amount }) => {
              const value = amount(row);
              return `<td class="numeric">${value === undefined ? "—" : money(value)}</td>`;
            })
            .join("")}</tr>`,
          )
          .join("")}
        <tr class="totals"><th scope="row">${escape(t("payroll.totalRow"))}</th>
        ${columns.map(({ amount }) => `<td class="numeric">${money(rows.reduce((sum, row) => sum + (amount(row) ?? 0), 0))}</td>`).join("")}</tr></tbody></table>`;
      })
      .join("");
  }

  const content = register
    ? `<section>${header(title)}
    ${forReview ? `<div class="notice">${escape(status)}</div>` : ""}
    ${payslips.length ? tables(componentGroups[0], true) : `<p>${escape(t("payroll.noPayslips"))}</p>`}
    ${componentGroups.length === 1 ? approvalSignatures : ""}</section>
    ${componentGroups
      .slice(1)
      .map(
        (components, index) =>
          `<section>${header(t("payroll.componentsAppendix"))}${tables(components, false)}
            ${index === componentGroups.length - 2 ? approvalSignatures : ""}</section>`,
      )
      .join("")}`
    : paymentAcknowledgmentContent(payslips, options.settings, {
        header: (branch) => header(title, branch),
        signature,
        text: escape,
        label: (key) => escape(t(key)),
      });

  if (!content) return "";

  return `<!doctype html><html lang="${escape(locale)}"><head><meta charset="utf-8"><title>${escape(title)}</title><style>
    /*FONT_FACES*/
    @page{size:A4 ${landscape ? "landscape" : "portrait"};margin:12mm;
      @bottom-right{content:counter(page) " / " counter(pages);font:8pt sans-serif;color:#475467}}
    *{box-sizing:border-box}body{font:10pt InterVar,"eMenu Khmer",sans-serif;color:#1d2939;margin:0;line-height:1.45}
    section+section{break-before:page}header{border-bottom:1px solid #667085;padding-bottom:4mm;margin-bottom:5mm;break-after:avoid}
    h1{font-size:18pt;margin:1mm 0 2mm}.business{font-weight:650}.meta,small{font-size:8pt;color:#475467}small{display:block}
    table{width:100%;border-collapse:collapse;margin:4mm 0 6mm}thead{display:table-header-group}
    th,td{text-align:left;padding:1mm 2mm;border-bottom:1px solid #d0d5dd;overflow-wrap:anywhere}
    thead th,.totals{background:#f2f4f7;font-weight:650}.numeric{text-align:right;font-variant-numeric:tabular-nums}
    tbody th{font-weight:500}td.numeric{white-space:nowrap}tr{break-inside:avoid}
    tbody tr:nth-last-child(2){break-after:avoid}
    .notice{display:inline-block;border:1px solid #667085;padding:1mm 3mm;font-weight:650}
    dl{margin:8mm 0}.field{display:grid;grid-template-columns:48mm 1fr;padding:4mm 0;border-bottom:1px solid #d0d5dd}
    dt{color:#475467}dd{margin:0;font-weight:600;overflow-wrap:anywhere}.blank{display:block;width:66mm;border-bottom:1px solid #98a2b3;height:4mm}
    .signatures{display:flex;gap:8mm;margin:14mm 0 4mm;break-inside:avoid}.signatures>div{flex:1}
    .line{border-top:1px solid #475467;padding-bottom:2mm}.date{margin-top:2mm}
    @media screen{body{padding:6mm;min-width:${landscape ? "260mm" : "148mm"}}section+section{border-top:2px solid #98a2b3;padding-top:5mm;margin-top:8mm}}
    @media print{*{-webkit-print-color-adjust:exact;print-color-adjust:exact}}
    ${register ? "" : paymentAcknowledgmentStyles}
  </style></head><body${!register && options.settings.compact ? ' class="acknowledgment--compact"' : ""}>${content}</body></html>`;
}

export const printerTypes = ["Receipt Printer", "KOT Printer"] as const;
export type PrinterType = (typeof printerTypes)[number];
export const printerGroupingOptions = ["None", "Order", "Line Item", "Quantity"] as const;
export function printerGroupingForType(type: PrinterType): readonly PrinterGrouping[] {
  return type === "KOT Printer" ? printerGroupingOptions.filter(value => value !== "None") : printerGroupingOptions;
}
export type PrinterGrouping = (typeof printerGroupingOptions)[number];
export type Printer = {
  id: string;
  business_id: string;
  printer_name: string;
  printer_type: PrinterType;
  group_item_by: PrinterGrouping;
};

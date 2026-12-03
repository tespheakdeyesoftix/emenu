import type { OperationCount, OperationDetail, OperationRecord } from './posOperations';

export type CashierShiftOverview = {
  generated_at: string;
  record: OperationRecord;
  working_day: OperationRecord | null;
  totals: { revenue: number | null; billed: number | null; refunds: number | null;
    discounts: number | null; tax: number | null; tips: number | null; rounding: number | null;
    paid_bills: number; average: number | null; incomplete: boolean };
  drawers: OperationCount[];
  payments: OperationDetail['summary']['payments'];
  movements: OperationDetail['summary']['movements'];
};

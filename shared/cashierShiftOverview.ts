import type { OperationCount, OperationDetail, OperationOptions, OperationRecord, OperationsPage } from './posOperations';

export type CashierShiftPicker = Omit<OperationsPage, 'records'> & {
  options: OperationOptions;
  records: Pick<OperationRecord, 'id' | 'document_number' | 'profile_name' | 'business_date'>[];
};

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

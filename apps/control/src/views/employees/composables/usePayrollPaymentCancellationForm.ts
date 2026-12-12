import { computed, ref } from "vue";
import type {
  PayrollPaymentCancellationInput,
  PayrollPayslip,
} from "../../../../../../shared/employeePayroll";

export type PayrollCancellationDialogProps = {
  revision: number;
  payslips: PayrollPayslip[];
  saving: boolean;
  error: string;
  save: (input: PayrollPaymentCancellationInput) => Promise<boolean>;
};

export function usePayrollPaymentCancellationForm(
  props: PayrollCancellationDialogProps,
  close: () => void,
) {
  const note = ref("");
  const submitting = ref(false);
  const revision = props.revision;
  let attempt: { note: string; requestId: string } | undefined;
  const canCancel = computed(() =>
    Boolean(
      note.value.trim() &&
      props.payslips.length &&
      props.payslips.length <= 1000 &&
      !props.saving &&
      !submitting.value,
    ),
  );
  async function submit() {
    if (!canCancel.value) return;
    const reason = note.value.trim();
    if (attempt?.note !== reason)
      attempt = { note: reason, requestId: crypto.randomUUID() };
    submitting.value = true;
    try {
      if (
        await props.save({
          revision,
          requestId: attempt!.requestId,
          note: reason,
        })
      )
        close();
    } finally {
      submitting.value = false;
    }
  }
  return { note, submitting, canCancel, submit };
}

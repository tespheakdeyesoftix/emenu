import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  salaryComponentPath,
  type PayrollComponent,
  type SalaryComponentSettings,
} from "../../../../../../shared/employeePayroll";
import { useAttendanceQuery, useAttendanceSave } from "./useAttendance";
import { employeeEndpoint } from "./employeeClient";
import { usePayrollComponentLabel } from "./useEmployeePayroll";

export function useSalaryComponentSettings() {
  const { t } = useI18n();
  const path = `${employeeEndpoint}${salaryComponentPath}`;
  const { data, error, loading, load } =
    useAttendanceQuery<SalaryComponentSettings>(() => path);
  const { store, save, saving, saveError } = useAttendanceSave();
  const label = usePayrollComponentLabel();
  const draft = ref<PayrollComponent[]>();
  const ordered = computed(() => draft.value ?? data.value?.components ?? []);
  const status = ref("");
  const form = ref<{
    existing?: PayrollComponent;
    name: string;
    direction: PayrollComponent["direction"];
  }>();
  const editable = computed(() =>
    Boolean(data.value && !store.isReadOnly && !loading.value && !saving.value),
  );
  const dirty = computed(() => {
    if (!draft.value || !data.value) return false;
    const saved = data.value.components;
    return (
      ordered.value.length !== saved.length ||
      ordered.value.some((component, index) => {
        const previous = saved[index];
        return (
          component.code !== previous.code ||
          component.label !== previous.label ||
          component.direction !== previous.direction ||
          component.visible !== previous.visible
        );
      })
    );
  });

  function replace(next: PayrollComponent[]) {
    if (!editable.value) return;
    draft.value = next;
    status.value = saveError.value = "";
  }

  function move(index: number, offset: number) {
    const next = [...ordered.value];
    const target = index + offset;
    if (target < 0 || target >= next.length) return;
    [next[index], next[target]] = [next[target], next[index]];
    replace(next);
  }

  function setVisible(code: string, visible: boolean) {
    replace(
      ordered.value.map((component) =>
        component.code === code ? { ...component, visible } : component,
      ),
    );
  }

  function openForm(component?: PayrollComponent) {
    if (!editable.value) return;
    form.value = {
      existing: component,
      name: component ? label(component) : "",
      direction: component?.direction ?? "earning",
    };
  }

  function applyForm() {
    const input = form.value;
    if (!input || !editable.value || !input.name.trim()) return;
    const name = input.name.trim();
    const existing = input.existing;
    if (existing) {
      replace(
        ordered.value.map((component) =>
          component.code === existing.code
            ? {
                ...component,
                label: name === label(existing) ? existing.label : name,
                direction: input.direction,
              }
            : component,
        ),
      );
    } else {
      replace([
        ...ordered.value,
        {
          code: `CUSTOM_${crypto.randomUUID().replaceAll("-", "")}`,
          label: name,
          direction: input.direction,
          position: ordered.value.length + 1,
          visible: true,
          directionEditable: true,
        },
      ]);
    }
    form.value = undefined;
  }

  async function restore() {
    form.value = undefined;
    draft.value = undefined;
    status.value = saveError.value = "";
    await load();
  }

  async function submit() {
    if (!data.value || !dirty.value || !editable.value) return;
    const updated = await save<SalaryComponentSettings>(path, "PUT", {
      revision: data.value.revision,
      components: ordered.value.map(({ code, label, direction, visible }) => ({
        code,
        label,
        direction,
        visible,
      })),
    });
    if (!updated) return;
    data.value = updated;
    draft.value = undefined;
    status.value = t("payroll.componentSettingsSaved");
  }

  return {
    store,
    editable,
    label,
    ordered,
    dirty,
    form,
    status,
    error,
    loading,
    saving,
    saveError,
    replace,
    move,
    setVisible,
    openForm,
    applyForm,
    restore,
    submit,
  };
}

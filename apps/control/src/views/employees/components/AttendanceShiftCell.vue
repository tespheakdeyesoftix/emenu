<template>
  <div class="inline-flex items-center gap-1.5 whitespace-nowrap">
    <template v-if="showQuickMarks">
      <Button
        v-for="mark in quickMarks"
        :key="mark"
        type="button"
        size="sm"
        variant="outline"
        :theme="statusTheme[mark]"
        :label="t(`attendance.${mark}`)"
        :aria-label="
          t('attendance.setShiftMark', {
            employee,
            shift,
            status: t(`attendance.${mark}`),
          })
        "
        :disabled="disabled"
        @click="emit('mark', mark)"
      />
    </template>
    <Badge
      v-else-if="!editable || !statusButton"
      size="sm"
      :theme="statusTheme[status]"
      :label="statusLabel"
    />
    <Dropdown v-if="editable" :options="options" align="start">
      <template #trigger>
        <Button
          type="button"
          size="sm"
          :variant="statusButton ? 'outline' : 'ghost'"
          :theme="statusButton ? statusTheme[status] : undefined"
          :label="statusButton ? statusLabel : undefined"
          :icon-right="statusButton ? 'lucide-chevron-down' : undefined"
          :icon="statusButton ? undefined : 'lucide-ellipsis'"
          :disabled="disabled"
          :loading="saving"
          :title="t('common.moreActions')"
          :aria-label="
            t('attendance.changeShiftMark', {
              employee,
              shift,
              status: statusLabel,
            })
          "
        />
      </template>
    </Dropdown>
  </div>
</template>

<script setup lang="ts">
import { Badge, Button, Dropdown } from "frappe-ui";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import {
  attendanceMarks,
  type AttendanceMark,
  type AttendanceStatus,
} from "../../../../../../shared/employeeAttendance";
import { statusTheme } from "../composables/useAttendance";

const props = defineProps<{
  employee: string;
  shift: string;
  status: AttendanceStatus;
  editable: boolean;
  disabled: boolean;
  saving: boolean;
  statusButton?: boolean;
}>();
const emit = defineEmits<{ mark: [status: AttendanceMark] }>();
const { t } = useI18n();
const quickMarks = ["present", "absent"] as const;
const showQuickMarks = computed(
  () => props.editable && !props.statusButton && props.status === "unmarked",
);
const statusLabel = computed(() => t(`attendance.${props.status}`));
const options = computed(() => {
  const marks = showQuickMarks.value ? (["day_off"] as const) : attendanceMarks;
  return marks.map((mark) => ({
    label: t(`attendance.${mark}`),
    selected: props.status === mark,
    onClick: () => emit("mark", mark),
  }));
});
</script>

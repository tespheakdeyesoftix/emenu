<template>
  <div class="inline-flex items-center gap-1.5 whitespace-nowrap">
    <Badge size="sm" :theme="statusTheme[status]" :label="statusLabel" />
    <Dropdown v-if="editable" :options="options" align="start">
      <template #trigger>
        <Button
          size="sm"
          variant="ghost"
          icon="lucide-ellipsis"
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
} from "../../../../../shared/employeeAttendance";
import { statusTheme } from "./useAttendance";

const props = defineProps<{
  employee: string;
  shift: string;
  status: AttendanceStatus;
  editable: boolean;
  disabled: boolean;
  saving: boolean;
}>();
const emit = defineEmits<{ mark: [status: AttendanceMark] }>();
const { t } = useI18n();
const statusLabel = computed(() => t(`attendance.${props.status}`));
const options = computed(() =>
  attendanceMarks.map((status) => ({
    label: t(`attendance.${status}`),
    selected: status === props.status,
    onClick: () => emit("mark", status),
  })),
);
</script>

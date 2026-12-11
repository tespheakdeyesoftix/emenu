<template>
  <ModalPanel
    :open="true"
    :title="day.employee.name"
    :close-on-backdrop="!saving"
    @close="!saving && emit('close')"
  >
    <form id="attendance-day-form" class="space-y-4" @submit.prevent="save">
      <div class="flex items-center justify-between gap-2">
        <span class="text-sm text-ink-gray-6"
          >{{ attendanceDate(workDate) }} · {{ day.employee.code }}</span
        >
        <Badge
          :theme="statusTheme[day.status]"
          :label="t(`attendance.${day.status}`)"
        />
      </div>
      <Checkbox
        v-if="day.canEdit"
        v-model="dayOff"
        :disabled="saving || !canMarkDayOff"
        :label="t('attendance.fullDayOff')"
      />
      <ul
        v-if="!dayOff && shifts.length"
        class="m-0 list-none divide-y divide-outline-gray-1 rounded-6 border border-outline-gray-2 p-0"
      >
        <li
          v-for="shift in shifts"
          :key="shift.shiftId"
          class="flex items-center justify-between gap-3 p-3"
        >
          <span class="text-sm font-medium">{{ shift.name }}</span>
          <Select
            v-if="day.canEdit && shift.editable && !day.onLeaveAllDay"
            v-model="shift.status"
            :options="markChoices"
            class="w-36"
            :aria-label="shift.name"
            :disabled="saving"
          />
          <Badge
            v-else-if="shift.onLeave || day.onLeaveAllDay"
            theme="blue"
            :label="t('attendance.on_leave')"
          />
          <Badge
            v-else
            :theme="statusTheme[shift.status || 'unmarked']"
            :label="t(`attendance.${shift.status || 'unmarked'}`)"
          />
        </li>
      </ul>
      <Textarea
        v-if="day.canEdit"
        v-model="note"
        :label="t('attendance.note')"
        :disabled="saving"
        maxlength="500"
      />
      <p v-else-if="note" class="whitespace-pre-wrap text-sm">{{ note }}</p>
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button
          :label="t('attendance.close')"
          :disabled="saving"
          @click="emit('close')"
        />
        <Button
          v-if="day.canEdit"
          type="submit"
          form="attendance-day-form"
          variant="solid"
          :label="t('common.save')"
          :loading="saving"
          :disabled="!canSave"
        />
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Badge, Button, Checkbox, Select, Textarea } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type {
  AttendanceDay,
  ShiftTemplate,
} from "../../../../../../shared/employeeAttendance";
import ModalPanel from "../../../components/ModalPanel.vue";
import { attendanceDate, statusTheme } from "../composables/useAttendance";
import { useAttendanceDay } from "../composables/useAttendanceDay";

const props = defineProps<{
  day: AttendanceDay;
  workDate: string;
  branchId: string;
  activeTemplates: ShiftTemplate[];
}>();
const emit = defineEmits<{ close: []; saved: [] }>();
const { t } = useI18n();
const {
  dayOff,
  note,
  shifts,
  markChoices,
  canMarkDayOff,
  canSave,
  saving,
  saveError,
  submit,
} = useAttendanceDay(props);
async function save() {
  if (canSave.value && (await submit())) emit("saved");
}
</script>

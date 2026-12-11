<template>
  <EmployeeDetailDialog
    :profile="profile.data.value ?? null"
    :options="options.data.value"
    :loading="profile.loading.value || options.loading.value"
    :error="profile.error.value || options.error.value"
    :can-previous="false"
    :can-next="false"
    :navigation-loading="false"
    navigation-error=""
    view-only
    :allow-salary-edit="!syncingSalary"
    @retry="reload"
    @close="$emit('close')"
    @salary-saved="$emit('salary-saved')"
  />
</template>

<script setup lang="ts">
import type {
  EmployeeOptions,
  EmployeeProfile,
} from "../../../../../../shared/employees";
import { employeeEndpoint } from "../composables/employeeClient";
import { useAttendanceQuery } from "../composables/useAttendance";
import EmployeeDetailDialog from "./EmployeeDetailDialog.vue";

const props = defineProps<{ id: string; syncingSalary: boolean }>();
defineEmits<{ close: []; "salary-saved": [] }>();
const profile = useAttendanceQuery<EmployeeProfile>(
  () => `${employeeEndpoint}/${encodeURIComponent(props.id)}`,
);
const options = useAttendanceQuery<EmployeeOptions>(
  () => `${employeeEndpoint}/options`,
);

function reload() {
  void profile.load();
  void options.load();
}
</script>

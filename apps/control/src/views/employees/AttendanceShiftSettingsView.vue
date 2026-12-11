<template>
  <PageHeader v-if="!fixedBranchId" :title="t('nav.employeeShiftSettings')">
    <PageCreateActions
      v-if="items && !store.isReadOnly"
      :actions="[
        { label: t('attendance.addShift'), size: 'md', onClick: () => edit() },
      ]"
    />
  </PageHeader>
  <div v-else-if="items && !store.isReadOnly" class="mb-3 flex justify-end">
    <Button
      icon-left="lucide-plus"
      :label="t('attendance.addShift')"
      @click="edit()"
    />
  </div>
  <Select
    v-if="!fixedBranchId && branches.length > 1"
    v-model="branchId"
    :options="branches"
    :label="t('employee.branch')"
    class="mb-4 max-w-xs"
  />
  <section class="card overflow-hidden" :aria-busy="loading || optionsLoading">
    <Alert
      v-if="optionsError || error"
      class="m-4"
      theme="red"
      :title="optionsError || error"
      :primary-action="{
        label: t('common.tryAgain'),
        onClick: optionsError ? loadOptions : load,
      }"
    />
    <LoadingText
      v-else-if="loading || optionsLoading"
      class="p-4"
      :text="t('common.loading')"
    />
    <p v-else-if="!items?.items.length" class="m-0 p-4 text-sm text-ink-gray-6">
      {{ t(branchId ? "attendance.noShifts" : "attendance.noBranches") }}
    </p>
    <ul v-else class="m-0 list-none divide-y divide-outline-gray-2 p-0">
      <li
        v-for="shift in items.items"
        :key="shift.id"
        class="flex flex-wrap items-center gap-3 p-4"
      >
        <div class="min-w-0 flex-1">
          <div class="font-medium">{{ shift.name }}</div>
          <div class="text-sm text-ink-gray-6">
            {{ shift.startTime }} – {{ shift.endTime }}
            <span v-if="shift.endsNextDay">{{ t("attendance.nextDay") }}</span>
          </div>
        </div>
        <Badge
          :theme="shift.isActive ? 'green' : 'gray'"
          :label="
            t(
              shift.isActive
                ? 'employee.counts.active'
                : 'employee.counts.inactive',
            )
          "
        />
        <Button
          v-if="!store.isReadOnly"
          icon-left="lucide-pencil"
          :label="t('common.edit')"
          @click="edit(shift)"
        />
      </li>
    </ul>
  </section>
  <ModalPanel
    :open="Boolean(draft)"
    :title="t(draft?.id ? 'attendance.editShift' : 'attendance.addShift')"
    :close-on-backdrop="!saving"
    @close="!saving && (draft = null)"
  >
    <form
      v-if="draft"
      id="shift-settings-form"
      class="space-y-4"
      @submit.prevent="submit"
    >
      <Select
        v-if="!fixedBranchId && !draft.id && branches.length > 1"
        v-model="draftBranchId"
        :options="branches"
        :label="t('employee.branch')"
        :disabled="saving"
      />
      <TextInput
        v-model.trim="draft.name"
        :label="t('employee.optionName')"
        maxlength="120"
        required
      />
      <div class="grid grid-cols-2 gap-3">
        <FormControl
          v-model="draft.startTime"
          type="time"
          :label="t('attendance.startTime')"
          required
        />
        <FormControl
          v-model="draft.endTime"
          type="time"
          :label="t('attendance.endTime')"
          required
        />
      </div>
      <Checkbox
        v-model="draft.endsNextDay"
        :label="t('attendance.endsNextDay')"
      />
      <Checkbox v-model="draft.isActive" :label="t('employee.counts.active')" />
      <Alert
        v-if="destinationError"
        theme="red"
        :title="destinationError"
        :primary-action="{
          label: t('common.tryAgain'),
          onClick: loadDestination,
        }"
      />
      <Alert v-else-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button
          :label="t('common.cancel')"
          :disabled="saving"
          @click="draft = null"
        />
        <Button
          form="shift-settings-form"
          type="submit"
          variant="solid"
          :label="t('common.save')"
          :loading="saving"
          :disabled="
            !draft?.name ||
            !draft?.startTime ||
            !draft?.endTime ||
            !draftRevision ||
            destinationLoading
          "
        />
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import {
  Alert,
  Badge,
  Button,
  Checkbox,
  FormControl,
  LoadingText,
  Select,
  TextInput,
} from "frappe-ui";
import { computed, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import type {
  AttendanceOptions,
  ShiftTemplate,
} from "../../../../../shared/employeeAttendance";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import {
  attendanceBranchChoices,
  attendancePath,
  useAttendanceQuery,
  useAttendanceSave,
} from "./composables/useAttendance";

const { t } = useI18n();
const route = useRoute();
const props = defineProps<{ fixedBranchId?: string }>();
const { store, saving, saveError, save } = useAttendanceSave();
const {
  data: options,
  error: optionsError,
  loading: optionsLoading,
  load: loadOptions,
} = useAttendanceQuery<AttendanceOptions>(() =>
  props.fixedBranchId ? "" : attendancePath("/settings/shift-branches"),
);
const branches = computed(() => attendanceBranchChoices(options.value));
const branchId = ref(props.fixedBranchId ?? "");
const params = computed(() => ({ branchId: branchId.value }));
const {
  data: items,
  loading,
  error,
  load,
} = useAttendanceQuery<{ items: ShiftTemplate[]; revision: string }>(() =>
  branchId.value ? attendancePath("/settings/shifts", params.value) : "",
);
const draft = ref<ShiftTemplate | null>(null);
const draftBranchId = ref("");
const {
  data: destination,
  loading: destinationLoading,
  error: destinationError,
  load: loadDestination,
} = useAttendanceQuery<{ revision: string }>(() =>
  draft.value && draftBranchId.value && draftBranchId.value !== branchId.value
    ? attendancePath("/settings/shifts", { branchId: draftBranchId.value })
    : "",
);
const draftRevision = computed(() =>
  draftBranchId.value === branchId.value
    ? items.value?.revision
    : destination.value?.revision,
);
watch(options, (value) => {
  if (props.fixedBranchId) return;
  if (!value?.branches.some((branch) => branch.id === branchId.value))
    branchId.value =
      value?.branches.find((branch) => branch.id === route.query.branchId)?.id ??
      store.preferredBranchId(value?.branches ?? []);
});
watch(branchId, () => {
  draft.value = null;
});
function edit(shift?: ShiftTemplate) {
  saveError.value = "";
  draftBranchId.value = branchId.value;
  draft.value = shift
    ? { ...shift }
    : {
        id: "",
        name: "",
        startTime: "",
        endTime: "",
        endsNextDay: false,
        isActive: true,
      };
}
async function submit() {
  if (!draft.value || !draftRevision.value || destinationLoading.value) return;
  const { id, ...input } = draft.value;
  const branch = draftBranchId.value;
  if (
    await save(
      attendancePath(`/settings/shifts${id ? `/${id}` : ""}`, {
        branchId: branch,
      }),
      id ? "PATCH" : "POST",
      { ...input, revision: draftRevision.value },
    )
  ) {
    draft.value = null;
    if (branch === branchId.value) await load();
    else branchId.value = branch;
  }
}
</script>

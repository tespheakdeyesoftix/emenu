<template>
  <ModalPanel
    :open="true"
    :title="title"
    size="large"
    mobile-fullscreen
    :close-on-backdrop="!saving"
    @close="requestAction('close')"
  >
    <template #header-actions>
      <DetailNavigationButtons
        v-if="id"
        :previous-label="t('employee.previousEmployee')"
        :next-label="t('employee.nextEmployee')"
        :can-previous="canPrevious"
        :can-next="canNext"
        :disabled="saving || navigationLoading"
        @previous="requestAction('previous')"
        @next="requestAction('next')"
      />
    </template>
    <form
      id="employee-profile-form"
      class="space-y-4"
      :aria-busy="navigationLoading"
      novalidate
      @submit.prevent="submit"
    >
      <Alert
        v-if="navigationError"
        theme="amber"
        :title="navigationError"
        role="alert"
      />
      <Alert
        v-if="profile && !profile.canEdit && !client.store.isReadOnly"
        theme="amber"
        :title="t('employee.sharedReadOnly')"
      />
      <SettingsTabs
        v-model="activeTab"
        :tabs="tabs"
        :label="t('employee.formSections')"
      >
        <TabPanel
          as="section"
          value="personal"
          :force-mount="true"
          data-employee-tab="personal"
          class="space-y-3 data-[state=inactive]:hidden"
        >
          <div
            v-if="canEdit || previewURL"
            class="flex flex-wrap items-center gap-3"
          >
            <img
              v-if="previewURL"
              :src="previewURL"
              :alt="t('employee.photo')"
              class="size-16 rounded-lg object-cover"
            />
            <ImageUploadButton
              v-if="canEdit"
              type="button"
              :label="t('employee.uploadPhoto')"
              :disabled="disabled"
              @select="selectPhoto"
            />
            <Button
              v-if="canEdit && (previewURL || (hasPhoto && !removePhoto))"
              type="button"
              :label="t('employee.removePhoto')"
              :disabled="disabled"
              @click="markPhotoForRemoval"
            />
          </div>
          <div class="grid gap-3 sm:grid-cols-2">
            <TextInput
              v-model.trim="draft.employeeCode"
              :label="t('employee.code')"
              required
              maxlength="80"
              :disabled="disabled"
            />
            <TextInput
              v-model.trim="draft.employeeName"
              :label="t('employee.name')"
              required
              maxlength="160"
              :disabled="disabled"
            />
            <DateFilter
              v-model="draft.dateOfBirth"
              :label="t('employee.birthDate')"
              :disabled="disabled"
            />
            <Select
              :model-value="selectedGender"
              :label="t('employee.gender')"
              :placeholder="draft.gender || t('employee.chooseGender')"
              :options="genderChoices"
              :disabled="disabled"
              @update:model-value="draft.gender = String($event ?? '')"
            >
              <template v-if="draft.gender" #footer="{ clear, close }">
                <Button
                  type="button"
                  variant="ghost"
                  :label="t('common.clear')"
                  @click="
                    clear();
                    close();
                  "
                />
              </template>
            </Select>
            <TextInput
              v-model.trim="draft.phoneNumber1"
              type="tel"
              :label="t('employee.phone')"
              maxlength="48"
              :disabled="disabled"
            />
            <TextInput
              v-model.trim="draft.phoneNumber2"
              type="tel"
              :label="t('employee.alternatePhone')"
              maxlength="48"
              :disabled="disabled"
            />
            <TextInput
              v-model.trim="draft.emailAddress"
              type="email"
              :label="t('employee.email')"
              maxlength="254"
              :disabled="disabled"
            />
          </div>
          <Textarea
            v-model.trim="draft.address"
            :label="t('employee.address')"
            maxlength="1000"
            :disabled="disabled"
          />
          <Textarea
            v-model.trim="draft.note"
            :label="t('employee.note')"
            maxlength="2000"
            :disabled="disabled"
          />
        </TabPanel>

        <TabPanel
          as="section"
          value="employment"
          :force-mount="true"
          data-employee-tab="employment"
          class="space-y-3 data-[state=inactive]:hidden"
        >
          <div v-if="canEdit && branchChoices.length > 1" class="space-y-3">
            <fieldset
              class="rounded-md border border-outline-gray-2 px-3 pb-3 pt-1"
            >
              <legend class="px-1 text-sm">
                {{ t("employee.assignedBranches") }}
              </legend>
              <div class="grid gap-2 sm:grid-cols-2">
                <Checkbox
                  v-for="branch in branchChoices"
                  :key="branch.id"
                  :model-value="draft.branchIds.includes(branch.id)"
                  :label="branchLabel(branch)"
                  :disabled="disabled"
                  @update:model-value="setBranch(branch.id, Boolean($event))"
                />
              </div>
            </fieldset>
            <Select
              v-if="draft.branchIds.length > 1"
              v-model="draft.primaryBranchId"
              :label="t('employee.primaryBranch')"
              :options="[
                { label: t('employee.chooseBranch'), value: '' },
                ...primaryBranchChoices,
              ]"
              :disabled="disabled"
            />
          </div>
          <dl
            v-else-if="!canEdit && draft.branchIds.length"
            class="m-0 flex flex-wrap items-center gap-2 text-sm"
          >
            <dt>{{ t("employee.assignedBranches") }}</dt>
            <dd v-for="branch in assignedBranches" :key="branch.id" class="m-0">
              <Badge
                :label="
                  branch.id === draft.primaryBranchId
                    ? t('employee.primaryBranchName', {
                        name: branchLabel(branch),
                      })
                    : branchLabel(branch)
                "
              />
            </dd>
          </dl>
          <div class="grid gap-3 sm:grid-cols-2">
            <Select
              v-model="draft.departmentId"
              :label="t('nav.employeeDepartments')"
              :options="choices('departments', draft.departmentId)"
              :disabled="disabled"
            />
            <Select
              v-model="draft.positionId"
              :label="t('nav.employeePositions')"
              :options="choices('positions', draft.positionId)"
              :disabled="disabled"
            />
            <Select
              v-model="draft.employmentTypeId"
              :label="t('nav.employeeEmploymentTypes')"
              :options="choices('employmentTypes', draft.employmentTypeId)"
              :disabled="disabled"
            />
            <Combobox
              v-model:query="managerQuery"
              :model-value="selectedManager?.id ?? ''"
              :label="t('employee.reportsTo')"
              :options="managerOptions"
              :filter="false"
              :loading="managerLoading"
              :disabled="disabled"
              @update:model-value="setManager"
            />
            <DateFilter
              v-model="draft.joinDate"
              :label="t('employee.joinDate')"
              :disabled="disabled"
            />
            <TextInput
              v-if="!id && canEdit"
              :model-value="basicSalary"
              type="number"
              min="0"
              :step="basicSalaryCurrency === 'USD' ? '0.01' : '1'"
              inputmode="decimal"
              :label="
                t('employee.basicSalary', { currency: basicSalaryCurrency })
              "
              :disabled="disabled"
              @update:model-value="basicSalary = String($event ?? '')"
            />
            <Select
              v-model="draft.status"
              :label="t('employee.status')"
              :options="statusChoices"
              :disabled="disabled"
            />
            <template v-if="draft.status === 'separated'">
              <DateFilter
                v-model="draft.separationDate"
                :label="t('employee.separationDate')"
                :disabled="disabled"
              />
              <Select
                v-model="draft.separationReasonId"
                :label="t('nav.employeeSeparationReasons')"
                :options="
                  choices('separationReasons', draft.separationReasonId)
                "
                :disabled="disabled"
              />
              <Textarea
                v-model.trim="draft.separationNote"
                :label="t('employee.separationNote')"
                maxlength="2000"
                :disabled="disabled"
                class="sm:col-span-2"
              />
            </template>
          </div>
          <Checkbox
            :model-value="draft.allowPosAssignment"
            :label="t('employee.allowPosAssignment')"
            :disabled="disabled"
            @update:model-value="draft.allowPosAssignment = Boolean($event)"
          />
          <div>
            <Checkbox
              v-model="draft.allowPayrollGeneration"
              :label="t('employee.allowPayrollGeneration')"
              :disabled="disabled"
            />
            <p
              v-if="id && !draft.allowPayrollGeneration"
              class="mb-0 mt-1 text-sm text-ink-gray-6"
            >
              {{ t("employee.excludeFromPayrollHelp") }}
            </p>
          </div>
          <EmployeeSalaryPanel
            v-if="
              id && activeTab === 'employment' && client.store.role === 'owner'
            "
            :key="id"
            :employee-id="id"
            :disabled="disabled"
          />
        </TabPanel>

        <TabPanel
          as="section"
          value="contacts"
          :force-mount="true"
          data-employee-tab="contacts"
          class="space-y-3 data-[state=inactive]:hidden"
        >
          <div v-if="canEdit" class="flex justify-end">
            <Button
              type="button"
              icon-left="lucide-plus"
              :label="t('employee.addContact')"
              :disabled="disabled || draft.emergencyContacts.length >= 20"
              @click="addContact"
            />
          </div>
          <p
            v-if="!draft.emergencyContacts.length"
            class="m-0 text-sm text-ink-gray-5"
          >
            {{ t("employee.noContacts") }}
          </p>
          <fieldset
            v-for="(contact, index) in draft.emergencyContacts"
            :key="index"
            class="space-y-2 rounded-md border border-outline-gray-2 p-3"
          >
            <legend class="px-1 text-sm">
              {{ t("employee.contact", { number: index + 1 }) }}
            </legend>
            <div v-if="canEdit" class="flex justify-end">
              <Button
                type="button"
                variant="ghost"
                :label="t('employee.removeContact')"
                :disabled="disabled"
                @click="draft.emergencyContacts.splice(index, 1)"
              />
            </div>
            <div class="grid gap-3 sm:grid-cols-2">
              <TextInput
                v-model.trim="contact.name"
                :label="t('employee.contactName')"
                required
                maxlength="120"
                :disabled="disabled"
              />
              <TextInput
                v-model.trim="contact.relationship"
                :label="t('employee.relationship')"
                maxlength="80"
                :disabled="disabled"
              />
              <TextInput
                v-model.trim="contact.phone"
                type="tel"
                :label="t('employee.phone')"
                required
                maxlength="48"
                :disabled="disabled"
              />
              <TextInput
                v-model.trim="contact.alternatePhone"
                type="tel"
                :label="t('employee.alternatePhone')"
                maxlength="48"
                :disabled="disabled"
              />
              <TextInput
                v-model.trim="contact.email"
                type="email"
                :label="t('employee.email')"
                maxlength="254"
                :disabled="disabled"
              />
              <TextInput
                v-model.trim="contact.note"
                :label="t('employee.note')"
                maxlength="500"
                :disabled="disabled"
              />
            </div>
          </fieldset>
        </TabPanel>
      </SettingsTabs>
      <Alert v-if="photoError" theme="red" :title="photoError" role="alert" />
      <Alert
        v-if="validationError || formError"
        theme="red"
        :title="validationError || formError"
        role="alert"
      />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button
          :label="t('common.close')"
          :disabled="saving"
          @click="requestAction('close')"
        />
        <Button
          v-if="canEdit"
          type="submit"
          form="employee-profile-form"
          :label="t('common.save')"
          variant="solid"
          :loading="saving"
          :disabled="disabled"
        />
      </div>
    </template>
  </ModalPanel>
  <ModalPanel
    :open="Boolean(pendingAction)"
    :title="t('saleForm.discardTitle')"
    @close="pendingAction = null"
  >
    <p class="m-0">{{ t("saleForm.discardHelp") }}</p>
    <template #footer>
      <Button
        :label="t('saleForm.keepEditing')"
        @click="pendingAction = null"
      />
      <Button
        theme="red"
        variant="solid"
        :label="t('saleForm.discard')"
        @click="confirmDiscard"
      />
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import Combobox from "../../../components/DebouncedCombobox.vue";
import {
  Alert,
  Badge,
  Button,
  Checkbox,
  Select,
  TabPanel,
  Textarea,
  TextInput,
} from "frappe-ui";
import { computed, nextTick, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import {
  employeeGenders,
  employeeStatuses,
  type EmployeeBranch,
  type EmployeeOptions,
  type EmployeeProfile,
  type EmployeeSettingCategory,
} from "../../../../../../shared/employees";
import DateFilter from "../../../components/DateFilter.vue";
import DetailNavigationButtons from "../../../components/DetailNavigationButtons.vue";
import ImageUploadButton from "../../../components/ImageUploadButton.vue";
import ModalPanel from "../../../components/ModalPanel.vue";
import SettingsTabs from "../../../components/SettingsTabs.vue";
import { settingChoices } from "../composables/employeeClient";
import {
  employeeGender,
  useEmployeeProfileTabs,
} from "../composables/employeeProfileTabs";
import EmployeeSalaryPanel from "./EmployeeSalaryPanel.vue";
import { useEmployeeProfile } from "../composables/useEmployeeProfile";

const props = defineProps<{
  profile: EmployeeProfile | null;
  options: EmployeeOptions;
  canPrevious: boolean;
  canNext: boolean;
  navigationLoading: boolean;
  navigationError: string;
}>();
const emit = defineEmits<{
  close: [];
  previous: [];
  next: [];
  change: [id: string];
}>();
const { t } = useI18n();
const activeTab = ref("personal");
const validationError = ref("");
type EditorAction = "close" | "previous" | "next";
const pendingAction = ref<EditorAction | null>(null);
const tabs = useEmployeeProfileTabs();
const {
  client,
  draft,
  id,
  savedName,
  dirty,
  basicSalary,
  basicSalaryCurrency,
  branchChoices,
  canEdit,
  saving,
  formError,
  photoError,
  selectedManager,
  managerQuery,
  managerOptions,
  managerLoading,
  previewURL,
  hasPhoto,
  removePhoto,
  setBranch,
  setManager,
  selectPhoto,
  markPhotoForRemoval,
  save,
} = useEmployeeProfile(
  () => props.profile,
  () => props.options,
  (id) => emit("change", id),
);
watch(
  () => props.profile,
  () => {
    validationError.value = "";
  },
);
const title = computed(() => {
  if (!id.value) return t("employee.new");
  return canEdit.value
    ? t("employee.editTitle", { name: savedName.value })
    : savedName.value;
});
const disabled = computed(
  () => !canEdit.value || saving.value || props.navigationLoading,
);
const genderChoices = computed(() =>
  employeeGenders.map((value) => ({ value, label: t(`employee.${value}`) })),
);
const selectedGender = computed(() => employeeGender(draft.gender) ?? null);
const assignedBranches = computed(() =>
  props.options.branches.filter((branch) =>
    draft.branchIds.includes(branch.id),
  ),
);
const primaryBranchChoices = computed(() =>
  assignedBranches.value.map((branch) => ({
    label: branchLabel(branch),
    value: branch.id,
  })),
);
const statusChoices = computed(() =>
  employeeStatuses.map((status) => ({
    label: t(`employee.counts.${status}`),
    value: status,
  })),
);
const choices = (category: EmployeeSettingCategory, current: string) => [
  { label: t("employee.unassigned"), value: "" },
  ...settingChoices(props.options.settings[category], current),
];

function branchLabel(branch: EmployeeBranch) {
  return branch.isActive
    ? branch.name
    : t("employee.inactiveBranch", { name: branch.name });
}

function addContact() {
  draft.emergencyContacts.push({
    name: "",
    phone: "",
    relationship: "",
    alternatePhone: "",
    email: "",
    note: "",
  });
}

function performAction(action: EditorAction) {
  if (action === "close") emit("close");
  else if (action === "previous") emit("previous");
  else emit("next");
}

function requestAction(action: EditorAction) {
  if (saving.value || (props.navigationLoading && action !== "close")) return;
  if (dirty.value) pendingAction.value = action;
  else performAction(action);
}

function confirmDiscard() {
  const action = pendingAction.value;
  pendingAction.value = null;
  if (action) performAction(action);
}

async function submit(event: SubmitEvent) {
  if (disabled.value) return;
  validationError.value = "";
  const form = event.currentTarget as HTMLFormElement;
  if (!form.checkValidity()) {
    const control = form.querySelector<HTMLInputElement>(
      "input:invalid, textarea:invalid, select:invalid",
    );
    const tab = control?.closest<HTMLElement>("[data-employee-tab]")?.dataset
      .employeeTab;
    if (tab) activeTab.value = tab;
    await nextTick();
    control?.reportValidity();
    return;
  }
  if (
    !draft.primaryBranchId ||
    (draft.status === "separated" && !draft.separationDate)
  ) {
    activeTab.value = "employment";
    validationError.value = t(
      !draft.primaryBranchId
        ? "employee.chooseBranch"
        : "employee.separationDateRequired",
    );
    return;
  }
  await save();
}
</script>

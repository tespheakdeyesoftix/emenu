<template>
  <PageHeader :title="t('nav.employeeSalaryComponents')">
    <Button
      v-if="dirty"
      variant="ghost"
      :label="t('common.cancel')"
      :disabled="saving"
      @click="restore"
    />
    <Button
      v-if="!store.isReadOnly"
      :variant="dirty ? 'outline' : 'solid'"
      icon-left="lucide-plus"
      :label="t('payroll.addLine')"
      :disabled="!editable"
      @click="openForm()"
    />
    <Button
      v-if="dirty && !store.isReadOnly"
      variant="solid"
      :label="t('common.save')"
      :loading="saving"
      :disabled="!editable"
      @click="submit"
    />
  </PageHeader>

  <section
    class="card max-w-3xl overflow-hidden"
    :aria-busy="loading || saving"
  >
    <div class="border-b border-outline-gray-1 p-4">
      <h2 class="m-0 font-semibold text-ink-gray-9">
        {{ t("payroll.displayOrder") }}
      </h2>
      <p class="mb-0 mt-1 text-sm text-ink-gray-6">
        {{ t("payroll.componentVisibilityHelp") }}
      </p>
    </div>
    <Alert
      v-if="error || saveError"
      class="m-4"
      theme="red"
      :title="error || saveError"
      :primary-action="{ label: t('payroll.reloadSettings'), onClick: restore }"
    />
    <LoadingText v-if="loading" class="p-4" :text="t('common.loading')" />
    <Draggable
      v-else
      tag="ol"
      item-key="code"
      handle="[data-sort-handle]"
      :model-value="ordered"
      :disabled="!editable || Boolean(form)"
      :animation="150"
      :force-fallback="true"
      :fallback-on-body="true"
      :fallback-tolerance="4"
      ghost-class="bg-teal-50"
      class="m-0 list-none divide-y divide-outline-gray-1 p-0"
      @update:model-value="replace"
    >
      <template #item="{ element: component, index }">
        <li class="flex min-w-0 items-center gap-2 px-3 py-3 sm:gap-3 sm:px-4">
          <Button
            v-if="!store.isReadOnly"
            variant="ghost"
            size="sm"
            icon="lucide-grip-vertical"
            class="touch-none !cursor-grab active:!cursor-grabbing"
            data-sort-handle
            :title="t('menus.dragToReorder')"
            :aria-label="t('menus.reorderNamed', { name: label(component) })"
            aria-keyshortcuts="ArrowUp ArrowDown"
            :disabled="!editable || ordered.length < 2"
            @keydown.up.prevent="moveWithKeyboard($event, index, -1)"
            @keydown.down.prevent="moveWithKeyboard($event, index, 1)"
          />
          <span
            class="hidden size-8 shrink-0 place-items-center rounded-lg bg-surface-gray-2 text-sm tabular-nums text-ink-gray-7 sm:grid"
            >{{ index + 1 }}</span
          >
          <div class="min-w-0 flex-1">
            <p class="m-0 break-words text-sm font-medium text-ink-gray-9">
              {{ label(component) }}
            </p>
            <p class="m-0 text-xs text-ink-gray-6">
              {{ t(`payroll.directions.${component.direction}`)
              }}<span v-if="!component.visible">
                · {{ t("payroll.hidden") }}</span
              >
            </p>
          </div>
          <span
            v-if="isPayrollComponentAlwaysVisible(component.code)"
            class="shrink-0 text-xs text-ink-gray-6"
          >
            {{ t("payroll.alwaysShown") }}
          </span>
          <Switch
            v-else
            :model-value="component.visible"
            :disabled="!editable"
            :aria-label="t('payroll.showComponent', { name: label(component) })"
            @update:model-value="setVisible(component.code, $event)"
          />
          <Button
            v-if="
              !store.isReadOnly &&
              !isPayrollComponentAlwaysVisible(component.code)
            "
            variant="ghost"
            size="sm"
            :disabled="!editable"
            :aria-label="
              t('payroll.editDefinition', { name: label(component) })
            "
            @click="openForm(component)"
            >{{ t("common.edit") }}</Button
          >
        </li>
      </template>
    </Draggable>
    <p
      v-if="status"
      role="status"
      class="m-0 border-t border-outline-gray-1 p-4 text-sm text-teal-800"
    >
      {{ status }}
    </p>
  </section>

  <ModalPanel
    :open="Boolean(form)"
    :title="
      t(form?.existing ? 'payroll.editSalaryComponent' : 'payroll.addLine')
    "
    @close="form = undefined"
  >
    <form
      v-if="form"
      id="salary-component-form"
      class="space-y-3"
      @submit.prevent="applyForm"
    >
      <TextInput
        v-model.trim="form.name"
        :label="t('payroll.componentName')"
        maxlength="120"
        required
      />
      <Select
        v-model="form.direction"
        :label="t('payroll.componentType')"
        :options="directionChoices"
        :disabled="Boolean(form.existing && !form.existing.directionEditable)"
      />
    </form>
    <template #footer>
      <Button :label="t('common.cancel')" @click="form = undefined" />
      <Button
        type="submit"
        form="salary-component-form"
        variant="solid"
        :disabled="!form?.name.trim()"
        :label="t(form?.existing ? 'payroll.apply' : 'payroll.add')"
      />
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import {
  Alert,
  Button,
  LoadingText,
  Select,
  Switch,
  TextInput,
} from "frappe-ui";
import { computed, nextTick } from "vue";
import Draggable from "vuedraggable";
import { useI18n } from "vue-i18n";
import { isPayrollComponentAlwaysVisible } from "../../../../../shared/employeePayroll";
import ModalPanel from "../../components/ModalPanel.vue";
import PageHeader from "../../components/PageHeader.vue";
import { useSalaryComponentSettings } from "./composables/useSalaryComponentSettings";

const { t } = useI18n();
const {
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
} = useSalaryComponentSettings();
const directionChoices = computed(() =>
  ["earning", "deduction"].map((value) => ({
    value,
    label: t(`payroll.directions.${value}`),
  })),
);

function moveWithKeyboard(event: KeyboardEvent, index: number, offset: number) {
  const handle = event.currentTarget as HTMLButtonElement;
  move(index, offset);
  void nextTick(() => handle.focus());
}
</script>

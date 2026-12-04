<template>
  <PageHeader :title="title">
    <ResponsiveActionButton
      v-if="!client.store.isReadOnly"
      icon="lucide-plus"
      :label="t('employee.addOption')"
      variant="solid"
      size="lg"
      :disabled="loading || Boolean(error)"
      @click="edit()"
    />
  </PageHeader>
  <section class="card overflow-hidden" :aria-busy="loading">
    <LoadingText v-if="loading" :text="t('common.loading')" class="p-5" />
    <Alert
      v-else-if="error"
      class="m-4"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <p v-else-if="!items.length" class="m-0 p-5 text-sm text-ink-gray-5">
      {{ t("employee.noOptions") }}
    </p>
    <ul v-else class="m-0 list-none divide-y divide-outline-gray-2 p-0">
      <li
        v-for="item in orderedItems"
        :key="item.id"
        class="flex flex-wrap items-center justify-between gap-3 p-4"
      >
        <div class="min-w-0 flex-1">
          <p class="m-0 break-words text-sm font-semibold">{{ item.name }}</p>
          <p
            v-if="item.description"
            class="mb-0 mt-1 break-words text-sm text-ink-gray-6"
          >
            {{ item.description }}
          </p>
        </div>
        <Badge
          :theme="item.isActive ? 'green' : 'gray'"
          :label="
            t(
              item.isActive
                ? 'employee.counts.active'
                : 'employee.counts.inactive',
            )
          "
        />
        <Button
          v-if="!client.store.isReadOnly"
          :label="t('common.edit')"
          icon-left="lucide-pencil"
          @click="edit(item)"
        />
      </li>
    </ul>
  </section>
  <ModalPanel
    :open="Boolean(draft)"
    :title="t(draft?.id ? 'employee.editOption' : 'employee.addOption')"
    :close-on-backdrop="!saving"
    @close="!saving && (draft = null)"
  >
    <form
      v-if="draft"
      id="employee-setting-form"
      class="space-y-4"
      @submit.prevent="save"
    >
      <TextInput
        v-model.trim="draft.name"
        :label="t('employee.optionName')"
        maxlength="120"
        required
        :disabled="saving"
      />
      <Textarea
        v-model.trim="draft.description"
        :label="t('employee.description')"
        maxlength="500"
        :disabled="saving"
      />
      <Checkbox
        v-model="draft.isActive"
        :label="t('employee.counts.active')"
        :disabled="saving"
      />
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button
          :label="t('common.cancel')"
          :disabled="saving"
          @click="draft = null"
        />
        <Button
          type="submit"
          form="employee-setting-form"
          :label="t('common.save')"
          variant="solid"
          :loading="saving"
          :disabled="saving || client.store.isReadOnly || !draft?.name"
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
  LoadingText,
  Textarea,
  TextInput,
} from "frappe-ui";
import { computed, onScopeDispose, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import {
  employeeSettingCategories,
  employeeSettingKeys,
  type EmployeeSetting,
} from "../../../../../shared/employees";
import PageHeader from "../../components/PageHeader.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import {
  employeeEndpoint,
  employeeError,
  jsonRequest,
  useEmployeeClient,
} from "./employeeClient";

const { t, locale } = useI18n();
const route = useRoute();
const client = useEmployeeClient();
const category = computed(
  () =>
    employeeSettingKeys.find(
      (key) => employeeSettingCategories[key] === route.name,
    ) ?? "positions",
);
const title = computed(() =>
  t(`nav.${employeeSettingCategories[category.value]}`),
);
const items = ref<EmployeeSetting[]>([]);
const orderedItems = computed(() =>
  [...items.value].sort(
    (a, b) =>
      Number(b.isActive) - Number(a.isActive) || a.name.localeCompare(b.name),
  ),
);
const revision = ref("");
const loading = ref(true);
const error = ref("");
const saving = ref(false);
const saveError = ref("");
const draft = ref<{
  id: string;
  name: string;
  description: string;
  isActive: boolean;
} | null>(null);
let request: AbortController | undefined;

async function load() {
  request?.abort();
  const controller = new AbortController();
  request = controller;
  loading.value = true;
  error.value = "";
  draft.value = null;
  try {
    const result = await client.settings(category.value, controller.signal);
    if (!controller.signal.aborted) {
      items.value = result.items;
      revision.value = result.revision;
    }
  } catch (cause) {
    if (!controller.signal.aborted)
      error.value = employeeError(
        cause,
        t("employee.loadFailed"),
        locale.value,
      );
  } finally {
    if (!controller.signal.aborted) loading.value = false;
  }
}

function edit(item?: EmployeeSetting) {
  saveError.value = "";
  draft.value = {
    id: item?.id ?? "",
    name: item?.name ?? "",
    description: item?.description ?? "",
    isActive: item?.isActive ?? true,
  };
}

async function save() {
  if (!draft.value || saving.value || client.store.isReadOnly) return;
  const { id, ...value } = draft.value;
  const target = category.value;
  saving.value = true;
  saveError.value = "";
  try {
    const result = await client.store.request(
      `${employeeEndpoint}/settings/${target}${id ? `/${id}` : ""}`,
      jsonRequest(id ? "PATCH" : "POST", {
        ...value,
        revision: revision.value,
      }),
    );
    if (target === category.value) {
      items.value = result.items;
      revision.value = result.revision;
      draft.value = null;
    }
  } catch (cause) {
    if (target === category.value)
      saveError.value = employeeError(
        cause,
        t("employee.saveFailed"),
        locale.value,
      );
  } finally {
    saving.value = false;
  }
}

watch(category, load, { immediate: true });
onScopeDispose(() => request?.abort());
</script>

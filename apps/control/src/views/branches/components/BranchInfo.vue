<template>
  <div class="space-y-5">
    <div class="flex items-center gap-2">
      <Badge
        :label="t(branch.isActive ? 'branches.active' : 'branches.inactive')"
        :theme="branch.isActive ? 'green' : 'gray'"
      />
      <Badge
        v-if="branch.isDefault"
        :label="t('branches.default')"
        theme="blue"
      />
    </div>
    <fieldset
      :disabled="disabled"
      class="m-0 grid min-w-0 gap-5 border-0 p-0 sm:grid-cols-2"
    >
      <label class="block sm:col-span-2">
        <span class="label">{{ t("branches.name") }}</span>
        <TextInput
          v-model="model.name"
          required
          maxlength="80"
          variant="outline"
          size="lg"
        />
      </label>
      <label class="block sm:col-span-2">
        <span class="label">{{ t("branches.phone") }}</span>
        <TextInput
          v-model="model.phone"
          type="tel"
          maxlength="80"
          variant="outline"
          size="lg"
        />
      </label>
      <label class="block sm:col-span-2">
        <span class="label">{{ t("branches.address") }}</span>
        <Textarea
          v-model="model.address"
          :rows="3"
          maxlength="500"
          variant="outline"
          size="lg"
        />
      </label>
    </fieldset>
    <p v-if="branch.isDefault" class="m-0 text-sm text-ink-gray-5">
      {{ t("branches.sharedContactHelp") }}
    </p>
    <dl class="m-0">
      <dt class="text-sm text-ink-gray-5">{{ t("branches.slug") }}</dt>
      <dd class="mx-0 mb-0 mt-1 text-base text-ink-gray-9">
        {{ branch.slug }}
      </dd>
    </dl>
  </div>
</template>
<script setup lang="ts">
import { Badge, TextInput, Textarea } from "frappe-ui";
import { useI18n } from "vue-i18n";
import type { BranchInfo, BranchInformationDraft } from "../branch";

defineProps<{ branch: BranchInfo; disabled: boolean }>();
const model = defineModel<BranchInformationDraft>({ required: true });
const { t } = useI18n();
</script>

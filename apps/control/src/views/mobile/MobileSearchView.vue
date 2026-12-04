<template>
  <MobileWorkspaceHeader :title="t('mobileWorkspace.search')" />
  <div class="mx-auto max-w-xl space-y-4">
    <form role="search" @submit.prevent="openFirstResult">
      <TextInput
        v-model="query"
        type="search"
        size="lg"
        :placeholder="text.placeholder"
        :aria-label="text.title"
        enterkeyhint="search"
        class="[&_input]:!h-12 [&_input]:!text-[16px]"
      >
        <template #prefix
          ><Search aria-hidden="true" class="size-5"
        /></template>
      </TextInput>
    </form>

    <p v-if="!groups.length" class="m-0 text-sm text-ink-gray-6" role="status">
      {{ commands.length ? text.empty : t("mobileWorkspace.noPages") }}
    </p>
    <section
      v-for="group in groups"
      :key="group.id"
      :aria-labelledby="`mobile-search-${group.id}`"
    >
      <h2
        :id="`mobile-search-${group.id}`"
        class="mb-2 mt-0 text-base-semibold text-ink-gray-8"
      >
        {{ group.label }}
      </h2>
      <div
        class="divide-y divide-outline-gray-1 rounded-6 border border-outline-gray-1 p-1"
      >
        <MobileWorkspaceRow
          v-for="command in group.commands"
          :key="command.id"
          :label="command.label"
          @click="select(command.id)"
        >
          <template #suffix>
            <span class="shrink-0 text-xs text-ink-gray-6">{{
              text[command.kind]
            }}</span>
            <ChevronRight
              aria-hidden="true"
              class="size-4 shrink-0 text-ink-gray-5"
            />
          </template>
        </MobileWorkspaceRow>
      </div>
    </section>
  </div>
</template>

<script setup lang="ts">
import { TextInput } from "frappe-ui";
import { ChevronRight, Search } from "lucide-vue-next";
import { useI18n } from "vue-i18n";
import MobileWorkspaceHeader from "../../components/MobileWorkspaceHeader.vue";
import MobileWorkspaceRow from "../../components/MobileWorkspaceRow.vue";
import { useWorkspaceShell } from "../../composables/workspaceShellContext";

const { t } = useI18n();
const {
  search: { query, text, groups, commands, select },
} = useWorkspaceShell();

function openFirstResult() {
  const command = groups.value[0]?.commands[0];
  if (command) void select(command.id);
}
</script>

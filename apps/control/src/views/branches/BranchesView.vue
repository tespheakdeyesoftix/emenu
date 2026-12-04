<template>
  <PageHeader :title="t('branches.title')" />
  <section class="card overflow-hidden" :aria-busy="loading">
    <div class="border-b border-outline-gray-1 p-4">
      <TextInput
        v-model="query"
        type="search"
        variant="outline"
        :placeholder="t('branches.search')"
        :aria-label="t('branches.search')"
        class="w-full sm:max-w-xs"
      />
    </div>
    <LoadingText
      v-if="loading"
      class="p-6"
      :text="t('common.loading')"
      role="status"
    />
    <Alert
      v-else-if="error"
      class="m-4"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <p v-else-if="!rows.length" class="p-6 text-sm text-ink-gray-5">
      {{ t("branches.empty") }}
    </p>
    <div v-else class="overflow-x-auto">
      <ResponsiveListView
        :rows="rows"
        :columns="columns"
        row-key="id"
        :options="{ selectable: false, rowHeight: 72, getRowRoute: () => null }"
        class="p-2"
      >
        <template #cell="{ column, row }">
          <div v-if="column.key === 'name'" class="min-w-0">
            <div class="flex min-w-0 items-center gap-2">
              <Button
                variant="ghost"
                class="min-w-0 !justify-start truncate !px-1"
                :title="row.name"
                @click="selectedId = row.id"
                >{{ row.name }}</Button
              >
              <Badge
                v-if="row.isDefault"
                size="sm"
                theme="blue"
                :label="t('branches.default')"
              />
            </div>
            <span class="mt-1 block truncate pl-1 text-xs text-ink-gray-5">{{
              row.slug
            }}</span>
          </div>
          <Badge
            v-else
            :theme="row.isActive ? 'green' : 'gray'"
            :label="t(row.isActive ? 'branches.active' : 'branches.inactive')"
          />
        </template>
      </ResponsiveListView>
    </div>
  </section>
  <BranchEditor
    v-if="selectedId"
    :key="selectedId"
    :branch-id="selectedId"
    @saved="updateBranch"
    @close="selectedId = ''"
  />
</template>
<script setup lang="ts">
import { Alert, Badge, Button, LoadingText, TextInput } from "frappe-ui";
import ResponsiveListView from "../../components/ResponsiveListView.vue";
import PageHeader from "../../components/PageHeader.vue";
import BranchEditor from "./components/BranchEditor.vue";
import { useBranches } from "./composables/useBranches";

const {
  t,
  loading,
  error,
  query,
  rows,
  columns,
  selectedId,
  load,
  updateBranch,
} = useBranches();
</script>

<template>
  <PageHeader :title="t('nav.currencyExchange')">
    <Button
      variant="subtle"
      size="lg"
      icon="lucide-refresh-cw"
      :aria-label="t('pages.orders.refresh')"
      :title="t('pages.orders.refresh')"
      :disabled="loading"
      @click="load(page)"
    />
    <ResponsiveActionButton
      icon="lucide-plus"
      :label="t('currencyExchange.add')"
      v-if="canChange && !store.isReadOnly"
      variant="solid"
      size="lg"
      @click="add"
    />
  </PageHeader>

  <div class="space-y-5" :aria-busy="loading">
    <Alert v-if="error" theme="red" :title="error"
      ><template #actions
        ><Button @click="load(page)">{{
          t("common.tryAgain")
        }}</Button></template
      ></Alert
    >
    <section
      v-if="current"
      class="card flex flex-wrap items-center justify-between gap-4 p-5"
    >
      <div class="min-w-0">
        <p class="mb-2 text-sm text-ink-gray-6">
          {{ t("currencyExchange.current") }}
        </p>
        <p
          class="break-words text-2xl font-semibold tabular-nums text-ink-gray-9"
        >
          {{ label(current) }}
        </p>
        <p v-if="current.created_at" class="mb-0 mt-2 text-sm text-ink-gray-5">
          {{ time(current.created_at) }}
        </p>
        <p v-else class="mb-0 mt-2 text-sm text-ink-gray-5">
          {{ t("currencyExchange.fallback") }}
        </p>
      </div>
      <div
        class="flex size-12 shrink-0 items-center justify-center rounded-xl bg-surface-gray-2 text-ink-gray-7"
      >
        <ArrowLeftRight :size="22" aria-hidden="true" />
      </div>
    </section>

    <section class="card overflow-hidden">
      <div class="border-b border-outline-gray-1 px-5 py-4">
        <h2 class="m-0 text-base font-semibold">
          {{ t("currencyExchange.history") }}
        </h2>
      </div>
      <LoadingText
        v-if="loading"
        :text="t('common.loading')"
        class="p-6"
        role="status"
      />
      <p v-else-if="!rows.length && !error" class="p-6 text-sm text-ink-gray-5">
        {{ t("currencyExchange.empty") }}
      </p>
      <template v-else-if="!error">
        <div class="hidden overflow-x-auto md:block">
          <ResponsiveListView
            :rows="rows"
            :columns="columns"
            row-key="id"
            :options="{
              selectable: false,
              rowHeight: 64,
              getRowRoute: () => null,
            }"
            class="!w-full min-w-[750px] p-2"
          >
            <template #cell="{ column, row, item }">
              <div
                v-if="column.key === 'exchange_rate'"
                class="flex flex-wrap items-center gap-2"
              >
                <span class="font-medium tabular-nums">{{
                  label(row)
                }}</span><Badge
                  v-if="row.id === current?.record_id"
                  theme="green"
                  >{{ t("currencyExchange.active") }}</Badge
                >
              </div>
              <span v-else-if="column.key === 'created_at'" class="text-sm">{{
                time(row.created_at)
              }}</span>
              <ListRowItem
                v-else
                :column="column"
                :row="row"
                :item="item || '—'"
              />
            </template>
          </ResponsiveListView>
        </div>
        <div class="divide-y divide-outline-gray-1 md:hidden">
          <article v-for="row in rows" :key="row.id" class="space-y-2 p-4">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <strong class="text-base tabular-nums">{{
                label(row)
              }}</strong><Badge
                v-if="row.id === current?.record_id"
                theme="green"
                >{{ t("currencyExchange.active") }}</Badge
              >
            </div>
            <p class="m-0 text-sm text-ink-gray-5">
              {{ time(row.created_at) }}
            </p>
            <p class="m-0 break-words text-sm text-ink-gray-6">
              {{ row.created_by_name }}
            </p>
          </article>
        </div>
      </template>
      <div
        v-if="page > 1 || hasMore"
        class="flex items-center justify-between gap-2 border-t border-outline-gray-1 p-4"
      >
        <Button :disabled="loading || page <= 1" @click="load(page - 1)">{{
          t("pages.orders.previous")
        }}</Button>
        <span class="text-sm text-ink-gray-5">{{
          t("pages.orders.page", { page })
        }}</span>
        <Button :disabled="loading || !hasMore" @click="load(page + 1)">{{
          t("pages.orders.next")
        }}</Button>
      </div>
    </section>
    <p class="text-sm text-ink-gray-5">{{ t("currencyExchange.permanent") }}</p>
  </div>

  <ModalPanel
    :open="open"
    :title="t('currencyExchange.add')"
    :close-on-backdrop="!saving"
    @close="close"
  >
    <form id="currency-exchange-form" class="space-y-4" @submit.prevent="save">
      <div class="grid grid-cols-2 items-end gap-4">
        <label>
          <span class="label">{{ t('currencyExchange.mainCurrency') }}</span>
          <TextInput :model-value="from" variant="outline" size="lg" readonly />
        </label>
        <label>
          <span class="label">{{ t('currencyExchange.secondaryCurrency') }}</span>
          <TextInput :model-value="to" variant="outline" size="lg" readonly />
        </label>
      </div>
      <label
        ><span class="label">{{ t("currencyExchange.inputRate") }}</span
        ><TextInput
          v-model="rate"
          type="text"
          inputmode="decimal"
          size="lg"
          variant="outline"
          required
          placeholder="4100"
          maxlength="80"
          :disabled="saving"
      /></label>
      <p v-if="rate && !valid" class="text-sm text-red-600" role="alert">
        {{ t("currencyExchange.invalidQuote") }}
      </p>
      <p class="text-sm text-ink-gray-6">{{ t('currencyExchange.inputHelp') }}</p>
      <div
        class="rounded-xl bg-surface-gray-1 p-4 text-lg font-semibold tabular-nums"
      >
        {{ preview }}
      </div>
      <p class="text-sm leading-relaxed text-ink-gray-6">
        {{ t("currencyExchange.applies") }}
      </p>
      <Alert v-if="saveError" theme="red" :title="saveError" />
    </form>
    <template #footer
      ><div class="flex justify-end gap-2">
        <Button variant="subtle" size="lg" :disabled="saving" @click="close">{{
          t("common.cancel")
        }}</Button><Button
          variant="solid"
          size="lg"
          type="submit"
          form="currency-exchange-form"
          :loading="saving"
          :disabled="saving || !valid || store.isReadOnly || !canChange"
          >{{ t("common.save") }}</Button
        >
      </div></template
    >
  </ModalPanel>
</template>

<script setup lang="ts">
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import { useWorkspacePageActions } from "../../composables/useWorkspacePageActions";
import {
  Alert,
  Badge,
  Button,
  LoadingText,
  TextInput,
} from "frappe-ui";
import { ListRowItem } from "frappe-ui/experimental";
import ResponsiveListView from "../../components/ResponsiveListView.vue";
import { ArrowLeftRight } from "lucide-vue-next";
import PageHeader from "../../components/PageHeader.vue";
import ModalPanel from "../../components/ModalPanel.vue";
import { useCurrencyExchange } from "./useCurrencyExchange";
const {
  t,
  store,
  rows,
  current,
  page,
  hasMore,
  loading,
  error,
  open,
  canChange,
  saving,
  saveError,
  from,
  to,
  rate,
  preview,
  valid,
  columns,
  time,
  label,
  load,
  add,
  close,
  save,
} = useCurrencyExchange();
useWorkspacePageActions("currencyExchange", { "new-exchange-rate": () => { if (!canChange.value) return false; add(); } }, () => !loading.value);
</script>

<template>
  <PageHeader :title="t('productOverview.title')">
    <ResponsiveActionButton
      icon="lucide-refresh-cw"
      :label="t('pages.orders.refresh')"
      variant="subtle"
      size="lg"
      :loading="loading"
      @click="load"
    />
    <PageCreateActions
      v-if="canList && !store.isReadOnly"
      :actions="[
        { label: t('pages.catalog.productForm.addTitle'), onClick: addProduct },
      ]"
    />
  </PageHeader>
  <div class="space-y-5" :aria-busy="loading">
    <div class="flex flex-wrap items-end justify-between gap-3">
      <div>
        <p
          class="m-0 text-xs font-medium uppercase tracking-wider text-ink-gray-5"
        >
          {{ store.business.name }}
        </p>
      </div>
      <span v-if="updated" class="text-xs text-ink-gray-5">{{
        t("productOverview.updated", { date: dateTime(updated) })
      }}</span>
    </div>
    <Alert
      v-if="error"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <LoadingText
      v-if="loading && !data"
      :text="t('common.loading')"
      class="card p-8"
    />
    <template v-else-if="data">
      <div class="grid grid-cols-2 gap-3 xl:grid-cols-4">
        <article
          v-for="stat in stats"
          :key="stat.key"
          class="card min-w-0 p-4 sm:p-5"
        >
          <div class="mb-4 flex items-center justify-between gap-2">
            <span class="rounded-xl p-2.5" :class="stat.color"
              ><component :is="stat.icon" :size="20" aria-hidden="true" /></span
            ><Button
              v-if="canList"
              variant="ghost"
              icon="lucide-arrow-up-right"
              :route="listRoute(stat.query)"
              :aria-label="
                t('productOverview.viewMetric', {
                  label: t('productOverview.' + stat.key),
                })
              "
            />
          </div>
          <p class="m-0 text-sm text-ink-gray-6">
            {{ t("productOverview." + stat.key) }}
          </p>
          <p
            class="mb-2 mt-2 text-3xl font-semibold tabular-nums tracking-tight"
          >
            {{ stat.value.toLocaleString() }}
          </p>
        </article>
      </div>
      <section
        v-if="!data.counts.total"
        class="card grid justify-items-center gap-4 p-8 text-center sm:p-12"
      >
        <PackageOpen :size="40" class="text-ink-gray-4" />
        <div>
          <h2 class="m-0 text-lg font-semibold">
            {{ t("productOverview.empty") }}
          </h2>
        </div>
        <Button
          v-if="canList && !store.isReadOnly"
          variant="solid"
          icon-left="lucide-plus"
          @click="addProduct"
          >{{ t("pages.catalog.productForm.addTitle") }}</Button
        >
      </section>
      <template v-else>
        <div class="grid gap-5 xl:grid-cols-[1.2fr_1fr]">
          <section class="card p-4 sm:p-5">
            <div class="mb-4">
              <h2 class="m-0 text-base font-semibold">
                {{ t("productOverview.checks") }}
              </h2>
            </div>
            <div class="grid gap-3 sm:grid-cols-2">
              <article
                v-for="check in checks"
                :key="check.key"
                class="rounded-xl border border-outline-gray-2 p-4"
              >
                <div class="flex items-center gap-3">
                  <component
                    :is="check.icon"
                    :size="18"
                    class="text-ink-gray-5"
                  />
                  <h3
                    class="m-0 flex-1 text-sm font-medium"
                    :title="t('productOverview.' + check.key + 'Help')"
                  >
                    {{ t("productOverview." + check.key) }}
                  </h3>
                  <Badge
                    :theme="check.value ? 'amber' : 'green'"
                    :label="check.value.toLocaleString()"
                  />
                  <Button
                    v-if="canList"
                    variant="ghost"
                    size="sm"
                    icon="lucide-arrow-up-right"
                    :aria-label="
                      t('productOverview.viewMetric', {
                        label: t('productOverview.' + check.key),
                      })
                    "
                    :disabled="!check.value"
                    :route="listRoute(check.query)"
                  />
                </div>
              </article>
            </div>
          </section>
          <section class="card p-4 sm:p-5">
            <h2 class="mb-5 mt-0 text-base font-semibold">
              {{ t("productOverview.coverage") }}
            </h2>
            <div class="space-y-5">
              <div v-for="item in coverage" :key="item.key">
                <div class="mb-2 flex items-center justify-between gap-3">
                  <span class="text-sm">{{
                    t("productOverview." + item.key)
                  }}</span><span class="text-sm font-medium tabular-nums"
                    >{{ percent(item.value) }}%
                    <span class="ml-1 text-xs font-normal text-ink-gray-5"
                      >{{ item.value }} / {{ data.counts.total }}</span
                    ></span
                  >
                </div>
                <Progress
                  :value="percent(item.value)"
                  size="sm"
                  :aria-label="t('productOverview.' + item.key)"
                />
              </div>
            </div>
            <div
              class="mt-6 grid grid-cols-3 gap-2 border-t border-outline-gray-2 pt-4"
            >
              <div v-for="item in signals" :key="item.key" class="min-w-0">
                <component
                  :is="item.icon"
                  :size="16"
                  class="mb-2 text-ink-gray-5"
                />
                <p class="m-0 text-lg font-semibold tabular-nums">
                  {{ item.value }}
                </p>
                <Button
                  v-if="canList"
                  class="mt-1 !h-auto max-w-full !justify-start !p-0 text-start [&>span]:whitespace-normal"
                  variant="ghost"
                  :route="listRoute(item.query)"
                  >{{ t("productOverview." + item.key) }}</Button
                >
                <p v-else class="mb-0 mt-1 text-xs text-ink-gray-5">
                  {{ t("productOverview." + item.key) }}
                </p>
              </div>
            </div>
            <div class="mt-4 flex flex-wrap gap-2">
              <Badge
                theme="blue"
                :label="
                  t('productOverview.taggedCount', {
                    count: data.counts.tagged,
                  })
                "
              />
              <Badge
                theme="violet"
                :label="
                  t('productOverview.employeeCount', {
                    count: data.counts.requireEmployee,
                  })
                "
              />
            </div>
          </section>
        </div>
        <div class="grid gap-5 lg:grid-cols-2">
          <section
            v-for="kind in ['categories', 'revenueGroups'] as const"
            :key="kind"
            class="card p-4 sm:p-5"
          >
            <div class="mb-5 flex items-start justify-between gap-3">
              <div>
                <h2 class="m-0 text-base font-semibold">
                  {{ t("productOverview.by" + kind) }}
                </h2>
              </div>
              <Badge :label="t('productOverview.topSix')" />
            </div>
            <p v-if="!data[kind].length" class="text-sm text-ink-gray-5">
              {{ t("productOverview.noBreakdown") }}
            </p>
            <div v-else class="space-y-4">
              <div v-for="item in data[kind]" :key="item.id">
                <Button
                  v-if="canList && item.id"
                  variant="ghost"
                  class="mb-2 !h-auto w-full !justify-start !p-0 text-start hover:underline [&>span]:w-full"
                  :route="breakdownRoute(kind, item.id)"
                >
                  <span
                    class="flex w-full min-w-0 items-center justify-between gap-3"
                  >
                    <span class="truncate text-sm" :title="item.name">{{
                      item.name
                    }}</span>
                    <span
                      class="flex shrink-0 items-center gap-2 text-sm font-medium tabular-nums"
                    >
                      {{ item.count }}
                      <span class="text-xs font-normal text-ink-gray-5"
                        >{{ percent(item.count) }}%</span
                      >
                      <ArrowUpRight
                        :size="14"
                        class="text-ink-gray-5"
                        aria-hidden="true"
                      />
                    </span>
                  </span>
                </Button>
                <div v-else class="mb-2 flex min-w-0 justify-between gap-3">
                  <span class="truncate text-sm" :title="item.name">{{
                    item.name || t("productOverview.unassigned")
                  }}</span><span class="text-sm font-medium tabular-nums"
                    >{{ item.count }}
                    <span class="ml-1 text-xs font-normal text-ink-gray-5"
                      >{{ percent(item.count) }}%</span
                    ></span
                  >
                </div>
                <Progress
                  :value="percent(item.count)"
                  size="sm"
                  :aria-label="item.name"
                />
              </div>
            </div>
          </section>
        </div>
        <section class="card overflow-hidden">
          <div
            class="flex items-center justify-between gap-3 border-b border-outline-gray-2 p-4 sm:p-5"
          >
            <div>
              <h2 class="m-0 text-base font-semibold">
                {{ t("productOverview.recent") }}
              </h2>
            </div>
            <Button
              v-if="canList"
              variant="ghost"
              :route="listRoute({ sort: 'updated', direction: 'desc' })"
              icon-right="lucide-arrow-right"
              >{{ t("productOverview.viewAll") }}</Button
            >
          </div>
          <div class="divide-y divide-outline-gray-2">
            <article
              v-for="product in data.recent"
              :key="product.id"
              class="flex min-w-0 items-center gap-3 p-4 sm:px-5"
            >
              <Avatar
                :image="product.imageUrl || undefined"
                :label="product.name"
                size="2xl"
                shape="square"
              />
              <div class="min-w-0 flex-1">
                <Button
                  v-if="canList"
                  variant="ghost"
                  class="!h-auto max-w-full !justify-start !p-0 text-start"
                  :route="listRoute({ q: product.code || product.name })"
                  ><span class="truncate">{{ product.name }}</span></Button
                >
                <p v-else class="m-0 truncate text-sm font-medium">
                  {{ product.name }}
                </p>
                <p class="mb-0 mt-1 truncate text-xs text-ink-gray-5">
                  {{ product.code || "—" }} ·
                  {{ product.categoryName || t("productOverview.unassigned") }}
                </p>
                <p
                  class="mb-0 mt-1 text-xs text-ink-gray-5 sm:hidden"
                  :title="dateTime(product.updatedAt)"
                >
                  {{ timeAgo(product.updatedAt) }}
                </p>
              </div>
              <div class="shrink-0 text-right">
                <p class="m-0 text-sm font-semibold tabular-nums">
                  {{ money(product.priceCents) }}
                </p>
                <Badge
                  class="mt-1"
                  :theme="product.isActive ? 'green' : 'gray'"
                  :label="
                    t(
                      product.isActive
                        ? 'productQuick.active'
                        : 'productQuick.inactive',
                    )
                  "
                />
              </div>
              <span
                class="hidden w-28 shrink-0 text-right text-xs text-ink-gray-5 sm:block"
                :title="dateTime(product.updatedAt)"
                >{{ timeAgo(product.updatedAt) }}</span
              >
            </article>
          </div>
        </section>
      </template>
      <section v-if="resources.length">
        <h2 class="mb-3 mt-0 text-base font-semibold">
          {{ t("productOverview.manage") }}
        </h2>
        <div class="grid grid-cols-2 gap-3 lg:grid-cols-5">
          <Button
            v-for="item in resources"
            :key="item.key"
            :route="item.path"
            variant="outline"
            size="lg"
            class="!h-auto min-h-24 !justify-start !rounded-xl !bg-surface-base !p-4 text-start"
            ><span class="flex min-w-0 flex-1 flex-col gap-3"
              ><component
                :is="item.icon"
                :size="18"
                class="text-ink-gray-5"
              /><span class="flex items-center justify-between gap-3"
                ><span class="whitespace-normal text-sm">{{
                  t("productOverview." + item.key)
                }}</span
                ><span class="text-lg font-semibold tabular-nums">{{
                  item.value
                }}</span></span
              ></span
            ></Button
          >
        </div>
      </section>
    </template>
  </div>
</template>
<script setup lang="ts">
import { Alert, Avatar, Badge, Button, LoadingText, Progress } from "frappe-ui";
import { ArrowUpRight, PackageOpen } from "lucide-vue-next";
import PageHeader from "../../components/PageHeader.vue";
import PageCreateActions from "../../components/PageCreateActions.vue";
import ResponsiveActionButton from "../../components/ResponsiveActionButton.vue";
import { useProductOverview } from "./composables/useProductOverview";
const {
  store,
  t,
  data,
  loading,
  error,
  updated,
  load,
  canList,
  listRoute,
  breakdownRoute,
  stats,
  checks,
  signals,
  coverage,
  resources,
  percent,
  addProduct,
  dateTime,
  money,
  timeAgo,
} = useProductOverview();
</script>

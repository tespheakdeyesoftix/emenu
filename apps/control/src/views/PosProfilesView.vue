<template>
  <PageHeader :title="t('nav.posProfiles')">
    <PageCreateActions
      v-if="options"
      :actions="[
        {
          label: t('selling.newProfile'),
          disabled:
            store.isReadOnly ||
            loading ||
            checkingQuota ||
            !options.branches.length ||
            quotaReached,
          onClick: openNewProfile,
        },
      ]"
    />
  </PageHeader>
  <section
    v-if="profileQuota || (options && options.branches.length > 1)"
    class="card mb-4 p-4 sm:p-5"
  >
    <div
      v-if="profileQuota"
      class="flex flex-wrap items-center justify-between gap-4"
      role="status"
    >
      <div class="flex min-w-0 flex-1 items-start gap-3">
        <div
          class="grid size-10 shrink-0 place-items-center rounded-xl bg-surface-gray-2 text-ink-gray-7"
        >
          <Monitor :size="20" aria-hidden="true" />
        </div>
        <div class="min-w-0 self-center">
          <p class="m-0 text-sm font-medium leading-6 text-ink-gray-9">
            {{
              profileQuota.limit === null
                ? t("selling.profileQuotaUnlimited", {
                    used: profileQuota.active,
                  })
                : t("selling.profileQuotaUsage", {
                    used: profileQuota.active,
                    limit: profileQuota.limit,
                  })
            }}
          </p>
          <p
            v-if="quotaReached"
            class="mb-0 mt-1 text-sm leading-5 text-amber-800"
          >
            {{ t("selling.profileQuotaReached") }}
          </p>
        </div>
      </div>
      <Button
        variant="outline"
        icon-left="lucide-refresh-cw"
        type="button"
        class="shrink-0"
        :disabled="loading || checkingQuota"
        @click="load(page)"
      >
        {{ t("selling.refreshProfileQuota") }}
      </Button>
    </div>
    <div
      v-if="options && options.branches.length > 1"
      :class="profileQuota ? 'mt-4 border-t border-outline-gray-1 pt-4' : ''"
    >
      <Select
        v-model="branchFilter"
        :aria-label="t('menus.branch')"
        :options="[
          { label: t('menus.allBranches'), value: '' },
          ...options.branches.map((branch) => ({
            label: branch.name,
            value: branch.id,
          })),
        ]"
        variant="outline"
        size="lg"
        class="w-full sm:max-w-xs"
      />
    </div>
  </section>
  <section class="card overflow-hidden" :aria-busy="loading">
    <LoadingText
      v-if="loading"
      :text="t('common.loading')"
      role="status"
      class="p-6"
    />
    <Alert v-else-if="error" theme="red" :title="error" class="m-4">
      <template #actions>
        <Button variant="subtle" size="lg" type="button" @click="load(page)">
          {{ t("common.tryAgain") }}
        </Button>
      </template>
    </Alert>
    <div
      v-else-if="!profiles.length"
      class="flex flex-col items-center gap-3 px-6 py-12 text-center"
    >
      <Monitor :size="32" class="text-ink-gray-4" aria-hidden="true" />
      <p class="m-0 text-sm text-ink-gray-6">{{ t("selling.noProfiles") }}</p>
    </div>
    <List divider="none" v-else :columns="['minmax(0, 1fr)']" class="divide-y divide-outline-gray-1">
      <ListRow v-for="profile in profiles" :key="profile.id">
        <div
          class="flex w-full items-center justify-between gap-3 p-4 sm:gap-4 sm:p-5"
        >
          <div class="flex min-w-0 flex-1 items-start gap-3 sm:gap-4">
            <div
              class="grid size-10 shrink-0 place-items-center rounded-xl border border-outline-gray-1 bg-surface-gray-1 text-ink-gray-6 sm:size-12"
            >
              <Monitor :size="22" aria-hidden="true" />
            </div>
            <div class="min-w-0 self-center">
              <div class="flex flex-wrap items-center gap-x-2 gap-y-1">
                <h2
                  class="m-0 min-w-0 break-words text-base font-semibold leading-6 text-ink-gray-9"
                >
                  {{ profile.name }}
                </h2>
                <Badge
                  :theme="profile.is_active ? 'green' : 'gray'"
                  :label="
                    t(profile.is_active ? 'selling.active' : 'selling.inactive')
                  "
                />
              </div>
              <p
                class="mb-0 mt-1 flex items-start gap-1.5 text-sm leading-5 text-ink-gray-6"
              >
                <Store :size="14" class="mt-0.5 shrink-0" aria-hidden="true" />
                <span class="break-words">{{ profile.branch_name }}</span>
              </p>
              <p
                v-if="profile.pending_config"
                class="mb-0 mt-2 text-xs leading-5 text-amber-800"
              >
                {{ t("selling.pendingProfile") }}
              </p>
            </div>
          </div>
          <Button
            variant="outline"
            size="lg"
            icon-left="lucide-pencil"
            class="shrink-0"
            type="button"
            :aria-label="t('common.edit') + ': ' + profile.name"
            :disabled="store.isReadOnly || !options"
            @click="editor = { profile }"
          >
            {{ t("common.edit") }}
          </Button>
        </div>
      </ListRow>
    </List>
    <div
      v-if="page > 1 || hasMore"
      class="flex flex-wrap items-center justify-between gap-2 border-t border-outline-gray-1 p-4"
    >
      <Button
        variant="subtle"
        size="lg"
        type="button"
        :disabled="loading || page === 1"
        @click="load(page - 1)"
      >
        {{ t("pages.orders.previous") }}
      </Button>
      <span class="text-sm text-ink-gray-6">{{
        t("pages.orders.page", { page })
      }}</span>
      <Button
        variant="subtle"
        size="lg"
        type="button"
        :disabled="loading || !hasMore"
        @click="load(page + 1)"
      >
        {{ t("pages.orders.next") }}
      </Button>
    </div>
  </section>

  <PosProfileEditor
    v-if="editor && options"
    :profile="editor.profile"
    :options="options"
    :quota="profileQuota"
    @quota="profileQuota = $event"
    @close="editor = null"
    @saved="profileSaved"
    @refresh="load(page)"
  />
</template>

<script setup lang="ts">
import { useWorkspacePageActions } from "../composables/useWorkspacePageActions";
import { List, ListRow } from "frappe-ui/list";
import { LoadingText, Alert, Badge, Button, Select, toast } from "frappe-ui";
import { Monitor, Store } from "lucide-vue-next";
import { computed, onMounted, ref, watch } from "vue";
import { useDefaultBranchFilter } from "../composables/useDefaultBranchFilter";
import { useI18n } from "vue-i18n";
import PageHeader from "../components/PageHeader.vue";
import PageCreateActions from "../components/PageCreateActions.vue";
import PosProfileEditor from "../components/PosProfileEditor.vue";
import { useAdminStore } from "../stores/admin";
import type { PosProfile, PosProfileOptions } from "../types/posProfile";
import type { PosProfileQuota } from "../../../../shared/posProfile";

const { t } = useI18n();
const store = useAdminStore();
const branchFilter = useDefaultBranchFilter();
watch(branchFilter, () => {
  void load(1);
});
const options = ref<PosProfileOptions>();
const profiles = ref<PosProfile[]>([]);
const page = ref(1);
const hasMore = ref(false);
const loading = ref(true);
const error = ref("");
const checkingQuota = ref(false);
const profileQuota = ref<PosProfileQuota>();
const quotaReached = computed(() => {
  const quota = profileQuota.value;
  return (
    quota !== undefined && quota.limit !== null && quota.active >= quota.limit
  );
});
const editor = ref<{ profile: PosProfile | null } | null>(null);

async function load(nextPage: number) {
  loading.value = true;
  error.value = "";
  try {
    const [list, choices] = await Promise.all([
      store.request(
        `/api/admin/pos/profiles?page=${nextPage}&branch_id=${encodeURIComponent(branchFilter.value)}`,
      ),
      store.request("/api/admin/pos/profile-options"),
    ]);
    profiles.value = list.profiles;
    profileQuota.value = list.profile_quota;
    page.value = list.page;
    hasMore.value = list.has_more;
    options.value = choices;
  } catch (cause) {
    error.value =
      cause instanceof Error ? cause.message : t("selling.loadFailed");
  } finally {
    loading.value = false;
  }
}

async function openNewProfile() {
  if (store.isReadOnly || loading.value || checkingQuota.value) return;
  checkingQuota.value = true;
  error.value = "";
  try {
    profileQuota.value = await store.request("/api/admin/pos/profile-quota");
    if (!quotaReached.value) editor.value = { profile: null };
  } catch (cause) {
    error.value =
      cause instanceof Error ? cause.message : t("selling.loadFailed");
  } finally {
    checkingQuota.value = false;
  }
}

function profileSaved(profile: PosProfile) {
  editor.value = { profile };
  toast.success(t("selling.profileSaved"));
  void load(page.value);
}

onMounted(() => load(1));
useWorkspacePageActions(
  "posProfiles",
  {
    "new-pos-profile": async () => {
      await openNewProfile();
      return Boolean(editor.value);
    },
  },
  () => !loading.value && !checkingQuota.value,
);
</script>

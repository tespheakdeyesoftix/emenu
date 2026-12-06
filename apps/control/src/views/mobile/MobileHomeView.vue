<template>
  <MobileWorkspaceHeader :title="t('mobileWorkspace.home')" />
  <div class="mx-auto max-w-xl space-y-5 pb-2">
    <div>
      <section
        class="relative isolate overflow-hidden rounded-[1.5rem] bg-[#132a22] text-white shadow-md shadow-emerald-950/15"
        aria-labelledby="workspace-welcome-title"
      >
        <img
          :src="welcomePhoto"
          alt=""
          class="absolute inset-0 size-full object-cover"
          :class="welcomePhoto === personalPhoto ? 'object-center' : 'object-[74%_center]'"
          fetchpriority="high"
          @error="rememberFailedPhoto"
        />
        <div
          aria-hidden="true"
          class="absolute inset-0 bg-gradient-to-r from-[#0d241c] via-[#0d241c]/80 to-[#0d241c]/10"
        />
        <div
          class="relative flex min-h-[11.25rem] flex-col items-start justify-center gap-3 px-4 py-5 sm:px-6"
        >
          <div
            class="flex items-center gap-2 rounded-full bg-[#25493a] px-2.5 py-1.5 text-xs-medium text-[#efffe3]"
            :class="canCustomize ? 'max-w-[calc(100%_-_2.5rem)]' : 'max-w-full'"
          >
            <Store
              :size="14"
              aria-hidden="true"
              class="shrink-0 text-[#c5eb9d]"
            />
            <span class="min-w-0 truncate">{{ store.business.name }}</span>
          </div>
          <h2
            id="workspace-welcome-title"
            class="m-0 max-w-[81%] break-words text-[clamp(1.65rem,7vw,2rem)] font-semibold leading-[1.12] tracking-tight text-white [text-wrap:balance]"
          >
            {{
              store.user.displayName
                ? t("mobileWorkspace.welcomeNamed", {
                    name: store.user.displayName,
                  })
                : t("mobileWorkspace.welcome")
            }}
          </h2>
          <p
            v-if="summary"
            class="m-0 flex items-center gap-2 text-sm text-white/90"
          >
            <CalendarDays
              :size="15"
              aria-hidden="true"
              class="text-[#c5eb9d]"
            />
            <time :datetime="summary.businessDate">{{
              formatBusinessDate(summary.businessDate)
            }}</time>
          </p>
        </div>
        <Button
          v-if="canCustomize"
          type="button"
          variant="ghost"
          icon="lucide-image-plus"
          :aria-label="t('mobileWorkspace.banner.title')"
          :title="t('mobileWorkspace.banner.title')"
          aria-haspopup="dialog"
          :aria-expanded="editorOpen"
          class="absolute right-3 top-3 z-10 !size-11 !rounded-xl border border-white/30 !bg-black/60 !text-white shadow-sm hover:!bg-black/75 focus-visible:!outline-white"
          @click="openEditor"
        />
      </section>
    </div>

    <MobileHomeAttendance
      v-if="summary && store.canAccessPage('employeeAttendance')"
      :home="summary"
    />

    <LoadingText v-if="loading && !summary" :text="t('common.loading')" role="status" />
    <Alert
      v-else-if="failed"
      theme="red"
      :title="t('mobileWorkspace.homeFailed')"
      :primary-action="{ label: t('common.tryAgain'), onClick: retry }"
    />
    <p v-else-if="!branchId" class="m-0 text-sm text-ink-gray-6">
      {{ t("mobileWorkspace.noBranch") }}
    </p>
    <section
      v-else-if="summary && Object.keys(summary.counts).length"
      aria-labelledby="home-work-title"
    >
      <div class="mb-1.5 flex min-h-10 flex-wrap items-center justify-between gap-x-2">
        <h2 id="home-work-title" class="m-0 text-lg font-semibold text-ink-gray-9">
          {{ t("mobileWorkspace.work") }}
        </h2>
        <Button
          :route="{ name: mobileWorkspaceRoutes.notifications }"
          :label="t('mobileWorkspace.viewActivity')"
          icon-right="lucide-arrow-right"
          variant="ghost"
          size="lg"
          class="!rounded-full !px-2 text-emerald-800"
        />
      </div>
      <div
        v-if="work.length"
        class="flex gap-2"
      >
        <Button
          v-for="row in work"
          :key="row.id"
          :route="row.route"
          variant="ghost"
          :class="row.tile"
          class="!h-auto min-w-0 flex-1 !items-stretch !justify-start !rounded-2xl border !px-2 !py-2.5 text-start sm:!px-3 [&>span.truncate]:min-w-0 [&>span.truncate]:w-full [&>span.truncate]:whitespace-normal"
        >
          <span class="flex items-center justify-between gap-1">
            <span class="grid size-8 shrink-0 place-items-center rounded-lg" :class="row.iconTile">
              <component :is="row.icon" :size="17" aria-hidden="true" />
            </span>
            <ArrowUpRight :size="15" aria-hidden="true" class="shrink-0 opacity-75" />
          </span>
          <span class="mt-2 block break-words text-[1.625rem] font-semibold leading-tight tabular-nums">{{ row.count }}</span>
          <span class="mt-1 block break-words text-xs font-medium leading-snug">{{ t(`mobileWorkspace.filter.${row.id}`) }}</span>
        </Button>
      </div>
      <p v-else class="m-0 flex items-center gap-2 rounded-2xl border border-emerald-200 bg-emerald-50 px-3 py-3 text-sm text-emerald-950">
        <CircleCheck :size="18" aria-hidden="true" class="shrink-0 text-emerald-700" />
        {{ t("mobileWorkspace.workEmpty") }}
      </p>
    </section>

    <section
      v-if="quickActions.length || showLiveMenu"
      aria-labelledby="home-actions-title"
    >
      <h2
        id="home-actions-title"
        class="mb-2 mt-0 text-lg font-semibold text-ink-gray-9"
      >
        {{ t("mobileWorkspace.quickActions") }}
      </h2>
      <div class="grid grid-cols-2 gap-2">
        <Button
          v-for="action in quickActions"
          :key="action.id"
          variant="outline"
          size="lg"
          class="!h-auto !min-h-14 min-w-0 !justify-start !rounded-xl !px-2.5 text-start [&>span.truncate]:min-w-0 [&>span.truncate]:whitespace-normal"
          @click="search.select(action.id)"
        >
          <template #prefix>
            <span class="grid size-8 shrink-0 place-items-center rounded-lg bg-[#173f32] text-white">
              <CalendarPlus v-if="action.id === 'new-booking'" :size="17" aria-hidden="true" />
              <Receipt v-else :size="17" aria-hidden="true" />
            </span>
          </template>
          <span class="break-words font-semibold leading-snug">{{ action.label }}</span>
        </Button>
        <Button
          v-if="showLiveMenu"
          :href="store.publicMenuUrl"
          variant="outline"
          size="lg"
          class="!h-auto !min-h-14 min-w-0 !rounded-xl"
          icon-left="lucide-external-link"
          :label="t('pages.overview.viewLiveMenu')"
        />
      </div>
    </section>
    <section v-if="pinned.length" aria-labelledby="home-shortcuts-title">
      <h2
        id="home-shortcuts-title"
        class="mb-2 mt-0 text-lg font-semibold text-ink-gray-9"
      >
        {{ t("mobileWorkspace.pinnedShortcuts") }}
      </h2>
      <div
        class="divide-y divide-outline-gray-1 rounded-6 border border-outline-gray-1 p-1"
      >
        <div
          v-for="shortcut in pinned"
          :key="shortcut.id"
          class="flex items-center gap-1"
        >
          <MobileWorkspaceRow
            :route="
              shortcut.page === 'overview' ? mobileOverviewPath : shortcut.path
            "
            :label="shortcut.label"
            :icon="pageNavigation[shortcut.page].icon"
            class="min-w-0 flex-1"
          />
          <WorkspaceShortcutPin
            :command-id="shortcut.id"
            :label="shortcut.label"
          />
        </div>
      </div>
    </section>
  </div>
  <BottomSheet
    v-if="canCustomize"
    v-model:open="editorOpen"
    :title="t('mobileWorkspace.banner.title')"
    :dismissible="!bannerSaving"
  >
    <div class="space-y-3 px-4 pb-[max(1rem,env(safe-area-inset-bottom))]">
      <p class="m-0 text-sm text-ink-gray-6">{{ t("mobileWorkspace.banner.fileHint") }}</p>
      <Alert v-if="bannerError" theme="red" :title="bannerError" role="alert" />
      <ImageUploadButton
        variant="solid"
        class="w-full !min-h-11"
        :label="t(personalPhoto ? 'mobileWorkspace.banner.replace' : 'mobileWorkspace.banner.upload')"
        :loading="bannerSaving"
        :loading-text="t('common.saving')"
        @select="selectBanner"
      />
      <Button
        v-if="personalPhoto"
        variant="outline"
        size="lg"
        icon-left="lucide-rotate-ccw"
        :label="t('mobileWorkspace.banner.restore')"
        :disabled="bannerSaving"
        class="w-full !min-h-11"
        @click="restoreBanner"
      />
    </div>
  </BottomSheet>
</template>

<script setup lang="ts">
import { Alert, BottomSheet, Button, LoadingText } from "frappe-ui";
import { ArrowUpRight, CalendarDays, CalendarPlus, CircleCheck, Receipt, Store } from "lucide-vue-next";
import { computed, reactive } from "vue";
import { useI18n } from "vue-i18n";
import { workspaceActivityGroups } from "../../../../../shared/workspaceHome";
import defaultWelcomePhoto from "../../assets/workspace-welcome.jpg";
import ImageUploadButton from "../../components/ImageUploadButton.vue";
import MobileWorkspaceHeader from "../../components/MobileWorkspaceHeader.vue";
import MobileWorkspaceRow from "../../components/MobileWorkspaceRow.vue";
import WorkspaceShortcutPin from "../../components/WorkspaceShortcutPin.vue";
import { useWorkspaceNavigation } from "../../composables/useWorkspaceNavigation";
import { useWorkspaceBanner } from "../../composables/useWorkspaceBanner";
import { useWorkspaceShell } from "../../composables/workspaceShellContext";
import { useAdminStore } from "../../stores/admin";
import { mobileOverviewPath, mobileWorkspaceRoutes } from "../../utils/mobileWorkspace";
import { formatBusinessDate } from "../../utils/salesTable";
import { activityAppearance, activityRoute } from "../../utils/workspaceActivity";
import MobileHomeAttendance from "./MobileHomeAttendance.vue";

const { t } = useI18n();
const store = useAdminStore();
const {
  search,
  home: { branchId, summary, loading, failed, retry },
  shortcuts: { pinned },
} = useWorkspaceShell();
const { pageNavigation } = useWorkspaceNavigation();
const {
  canCustomize,
  photo: personalPhoto,
  editorOpen,
  saving: bannerSaving,
  error: bannerError,
  openEditor,
  selectBanner,
  restoreBanner,
} = useWorkspaceBanner();
const failedPhotos = reactive(new Set<string>());
const welcomePhoto = computed(() => {
  const theme = store.business.menuTheme;
  const themePhoto = theme.backgroundType === "image" ? theme.backgroundImageUrl : "";
  return [personalPhoto.value, themePhoto].find((url) => url && !failedPhotos.has(url))
    || defaultWelcomePhoto;
});
function rememberFailedPhoto(event: Event) {
  const url = (event.target as HTMLImageElement).getAttribute("src");
  if (url) failedPhotos.add(url);
}
const quickActions = computed(() =>
  branchId.value
    ? ["new-booking", "new-sale"].flatMap((id) =>
        search.commands.value.filter((command) => command.id === id),
      )
    : [],
);
const showLiveMenu = computed(
  () => Boolean(store.publicMenuUrl) && quickActions.value.length < 2,
);

const work = computed(() => {
  if (!summary.value) return [];
  const { businessDate, counts, branchId } = summary.value;
  return workspaceActivityGroups.flatMap((id) => {
    const count = counts[id] ?? 0;
    return count > 0
      ? [{ id, count, ...activityAppearance[id], route: activityRoute(id, branchId, businessDate) }]
      : [];
  });
});
</script>

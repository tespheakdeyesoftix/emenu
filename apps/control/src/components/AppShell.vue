<template>
  <MobileShell v-if="isMobile" class="workspace-mobile-shell !touch-auto">
    <MobileWorkspaceHeader v-if="!store.loaded" :title="loadingTitle" />
    <div
      id="control-mobile-content"
      class="min-h-full"
      style="--workspace-header-height: 0px"
    />
    <template #nav>
      <div class="relative z-20 shrink-0">
        <div id="control-mobile-create-actions" class="absolute bottom-full end-4 mb-4" />
        <div id="control-mobile-selection-actions" />
        <MobileNav :aria-label="t('shell.workspace')">
          <MobileNavItem
            :route="{ name: mobileWorkspaceRoutes.home }"
            :label="t('mobileWorkspace.home')"
            icon="lucide-house"
          />
          <MobileNavItem
            id="mobile-manage-trigger"
            :route="
              onHome
                ? {
                    name: mobileWorkspaceRoutes.manage,
                    params: { module: manageModule || '' },
                  }
                : undefined
            "
            :active="
              Boolean(currentPage) || route.name === mobileWorkspaceRoutes.manage
            "
            :aria-current="
              currentPage || route.name === mobileWorkspaceRoutes.manage
                ? 'page'
                : undefined
            "
            :label="t('mobileWorkspace.manage')"
            :aria-haspopup="onHome ? undefined : 'dialog'"
            :aria-expanded="onHome ? undefined : manageSheetOpen"
            :aria-controls="manageSheetOpen ? 'mobile-manage-sheet' : undefined"
            icon="lucide-layout-grid"
            @click="openManageSheet"
          />
          <MobileNavItem
            :route="{ name: mobileWorkspaceRoutes.search }"
            :label="t('mobileWorkspace.search')"
            icon="lucide-search"
          />
          <MobileNavItem
            :route="{ name: mobileWorkspaceRoutes.notifications }"
            :label="t('mobileWorkspace.notifications')"
            :aria-label="notificationTotal ? t('mobileWorkspace.notificationsWithCount', { count: notificationTotal }) : t('mobileWorkspace.notifications')"
            class="min-w-0 [&>span]:text-[11px] max-[359px]:[&>span]:text-[10px]"
          >
            <template #default="{ active }">
              <span class="relative flex h-6 items-center">
                <Bell :size="23" aria-hidden="true" :class="active ? 'text-ink-gray-8' : 'text-ink-gray-5'" />
                <span
                  v-if="notificationTotal"
                  aria-hidden="true"
                  class="absolute -right-3 -top-1 flex h-[18px] min-w-[18px] items-center justify-center rounded-full bg-red-700 px-1 text-[10px] font-bold leading-none text-white ring-2 ring-white"
                >{{ notificationTotal > 99 ? '99+' : notificationTotal }}</span>
              </span>
            </template>
          </MobileNavItem>
          <MobileNavItem
            :route="{ name: mobileWorkspaceRoutes.account }"
            :label="t('mobileWorkspace.account')"
            icon="lucide-circle-user-round"
          />
        </MobileNav>
      </div>
    </template>
  </MobileShell>
  <div v-else class="min-h-screen lg:flex">
    <WorkspaceNavigation
      :user-name="userName"
      :user-initials="userInitials"
      :role-label="roleLabel"
      @open-account="accountOpen = true"
      @open-search="search.show"
    />
    <div
      class="min-w-0 flex-1"
      :style="{ '--workspace-header-height': headerHeight + 'px' }"
    >
      <div
        ref="workspaceHeader"
        data-workspace-header
        class="sticky top-0 z-20 border-b border-outline-gray-1 bg-surface-base"
      >
        <div
          class="relative mx-auto px-9"
          :class="{ 'max-w-[1560px]': !fullWidthBookingView }"
        >
          <PageHeaderTarget />
          <div v-if="!store.loaded" class="flex min-h-[71px] items-center">
            <h1
              class="min-w-0 text-2xl-semibold text-ink-gray-9 [overflow-wrap:anywhere]"
            >
              {{ loadingTitle }}
            </h1>
          </div>
        </div>
      </div>
      <div id="control-desktop-content" />
    </div>
  </div>
  <Teleport
    defer
    :to="isMobile ? '#control-mobile-content' : '#control-desktop-content'"
  >
    <Alert
      v-if="store.supportSession"
      class="mx-5 mt-3 lg:mx-9"
      theme="amber"
      icon="lucide-shield-alert"
      :title="t('shell.support.title')"
      :description="
        t('shell.support.message', {
          business: store.business.name,
          email: store.supportSession.actorEmail,
          time: supportExpiry,
        })
      "
      :primary-action="{
        label: t(signingOut ? 'shell.support.leaving' : 'shell.support.leave'),
        variant: 'solid',
        disabled: signingOut,
        onClick: signOut,
      }"
    />
    <Alert
      v-else-if="store.isReadOnly || store.subscription.status === 'trialing'"
      class="mx-5 mt-3 lg:mx-9"
      :theme="store.isReadOnly ? 'red' : 'amber'"
      icon="lucide-calendar-clock"
      :title="
        store.isReadOnly
          ? t('shell.subscription.expiredTitle')
          : t('shell.subscription.trialTitle', { plan: subscriptionPlanName })
      "
      :description="
        store.isReadOnly
          ? t('shell.subscription.expiredMessage')
          : t('shell.subscription.trialMessage', {
              days: store.subscription.daysRemaining,
              date: formatBusinessDate(store.subscription.expiresOn || ''),
            })
      "
    />
    <main
      class="mx-auto min-w-0 p-4 sm:p-5 lg:p-9"
      :class="{ 'max-w-[1560px]': !fullWidthBookingView }"
    >
      <div
        v-if="store.loading"
        class="card grid min-h-[420px] place-items-center p-8 text-center"
      >
        <div>
          <Spinner size="lg" class="mx-auto !size-9 text-ink-gray-5" />
          <p class="mb-0 mt-4 text-sm font-bold text-black/50">
            {{ t("shell.loadingWorkspace") }}
          </p>
        </div>
      </div>
      <div
        v-else-if="store.loadError"
        class="card grid min-h-[420px] place-items-center p-8 text-center"
      >
        <div class="max-w-md">
          <AlertTriangle :size="38" class="mx-auto text-red-500" />
          <h2 class="display mb-2 mt-4 text-2xl font-extrabold">
            {{ t("shell.loadFailed") }}
          </h2>
          <p class="text-sm leading-6 text-black/50">
            {{ store.loadError }} {{ t("shell.loadFailedDetail") }}
          </p>
          <Button variant="solid" size="lg" class="mt-3" @click="store.load">
            <template #prefix><RefreshCw :size="16" /></template
            >{{ t("common.tryAgain") }}
          </Button>
        </div>
      </div>
      <div
        v-else-if="store.loaded"
        :inert="contentReadOnly"
        :aria-disabled="contentReadOnly"
        :class="contentReadOnly ? 'select-none opacity-75' : ''"
      >
        <RouterView v-if="!currentPage || store.canAccessPage(currentPage)" />
        <WorkspaceUnavailableView v-else />
      </div>
    </main>
  </Teleport>
  <BottomSheet
    v-if="isMobile"
    v-model:open="manageSheetOpen"
    :title="t('mobileWorkspace.manage')"
    @after-leave="restoreManageFocus"
  >
    <Button
      variant="ghost"
      size="lg"
      icon="lucide-x"
      class="absolute end-4 top-5 z-10"
      :aria-label="t('common.close')"
      @click="manageSheetOpen = false"
    />
    <div
      id="mobile-manage-sheet"
      class="px-4 pb-[max(1rem,env(safe-area-inset-bottom))]"
    >
      <MobileManageMenu
        v-if="store.loaded"
        pinnable
        :selected-module="manageSheetModule"
        @select-module="manageSheetModule = $event"
        @navigate="manageSheetOpen = false"
      />
      <p v-else class="m-0 text-sm text-ink-gray-6">
        {{
          t(
            store.loading
              ? "shell.loadingWorkspace"
              : "mobileWorkspace.noPages",
          )
        }}
      </p>
    </div>
  </BottomSheet>
  <WorkspaceCommandPalette
    v-if="!isMobile"
    v-model:open="search.open.value"
    v-model:query="search.query.value"
    :groups="search.groups.value"
    :text="search.text.value"
    @select="search.select"
  />
  <AccountDialog
    v-if="!isMobile"
    :open="accountOpen"
    :name="userName"
    :email="store.user.email"
    :role="store.role"
    :initials="userInitials"
    :plan-name="subscriptionPlanName"
    :expires-on="store.subscription.expiresOn"
    :signing-out="signingOut"
    @close="accountOpen = false"
    @change-password="openPasswordDialog"
    @sign-out="signOut"
  />
  <ChangePasswordDialog
    :open="passwordOpen"
    :saving="passwordSaving"
    :error="passwordError"
    @close="passwordOpen = false"
    @submit="changePassword"
  />
</template>
<script setup lang="ts">
import {
  computed,
  onMounted,
  onUnmounted,
  nextTick,
  provide,
  ref,
  useTemplateRef,
  watch,
} from "vue";
import {
  Alert,
  BottomSheet,
  Button,
  MobileNav,
  MobileNavItem,
  MobileShell,
  PageHeaderTarget,
  Spinner,
  shellScrollContainer,
  toast,
} from "frappe-ui";
import { useI18n } from "vue-i18n";
import { useRoute, useRouter } from "vue-router";
import { AlertTriangle, Bell, RefreshCw } from "lucide-vue-next";
import AccountDialog from "./AccountDialog.vue";
import ChangePasswordDialog from "./ChangePasswordDialog.vue";
import MobileManageMenu from "./MobileManageMenu.vue";
import MobileWorkspaceHeader from "./MobileWorkspaceHeader.vue";
import WorkspaceNavigation from "./WorkspaceNavigation.vue";
import WorkspaceCommandPalette from "./WorkspaceCommandPalette.vue";
import { workspaceShellKey } from "../composables/workspaceShellContext";
import { useWorkspaceNavigation } from "../composables/useWorkspaceNavigation";
import {
  desktopWorkspaceQuery,
  isMobileWorkspaceRoute,
  mobileWorkspaceRoutes,
} from "../utils/mobileWorkspace";
import { formatBusinessDate } from "../utils/salesTable";
import type { ControlModule } from "../../../../shared/controlNavigation";
import { useWorkspaceSearch } from "../composables/useWorkspaceSearch";
import { useWorkspaceHome } from "../composables/useWorkspaceHome";
import { useWorkspaceHomeShortcuts } from "../composables/useWorkspaceHomeShortcuts";
import WorkspaceUnavailableView from "../views/WorkspaceUnavailableView.vue";
import { useAdminStore } from "../stores/admin";
import { workspaceActionsDisabled } from "../utils/workspaceHeader";
import {
  controlPageIds,
  sellingControlPages,
  employeeControlPages,
} from "../../../../shared/controlPages";
const { t, locale } = useI18n();
const store = useAdminStore();
watch(
  () => store.toast,
  (message) => {
    if (message) toast(message);
  },
);
const route = useRoute();
const router = useRouter();
const desktop = window.matchMedia(desktopWorkspaceQuery);
const isMobile = ref(!desktop.matches);
const onHome = computed(() => route.name === mobileWorkspaceRoutes.home);
const { visibleGroups, activeGroupId } = useWorkspaceNavigation();
const lastManageModule = ref<ControlModule>();
const manageModule = computed(
  () =>
    activeGroupId.value ??
    visibleGroups.value.find((group) => group.id === lastManageModule.value)
      ?.id ??
    visibleGroups.value[0]?.id,
);
const manageSheetOpen = ref(false);
const manageSheetModule = ref<ControlModule>();
let manageSheetPath = "";

function openManageSheet() {
  if (onHome.value) return;
  manageSheetPath = route.path;
  manageSheetModule.value = manageModule.value;
  manageSheetOpen.value = true;
}

function restoreManageFocus() {
  if (
    isMobile.value &&
    !manageSheetOpen.value &&
    route.path === manageSheetPath
  )
    document
      .getElementById("mobile-manage-trigger")
      ?.focus({ preventScroll: true });
}

watch(
  () => route.path,
  () => {
    manageSheetOpen.value = false;
  },
);

watch(
  [() => route.name, () => route.params.module, visibleGroups],
  ([name, module, groups]) => {
    if (name === mobileWorkspaceRoutes.manage) {
      lastManageModule.value =
        groups.find((group) => group.id === module)?.id ?? groups[0]?.id;
    }
  },
  { immediate: true },
);

const fullWidthBookingView = computed(
  () =>
    route.name === "bookings" &&
    ["tables", "calendar"].includes(String(route.params.bookingId)),
);
const search = useWorkspaceSearch();
const home = useWorkspaceHome(isMobile);
const { total: notificationTotal } = home;
const shortcuts = useWorkspaceHomeShortcuts(search.commands);
const workspaceHeader = useTemplateRef<HTMLElement>("workspaceHeader");
const headerHeight = ref(72);
const accountOpen = ref(false);
const passwordOpen = ref(false);
const signingOut = ref(false);
const passwordSaving = ref(false);
const passwordError = ref("");
const currentPage = computed(() =>
  controlPageIds.find((page) => page === route.name),
);
const loadingTitle = computed(() =>
  currentPage.value ? t(`nav.${currentPage.value}`) : t("shell.workspace"),
);
const contentReadOnly = computed(
  () =>
    store.isReadOnly &&
    !isMobileWorkspaceRoute(route.name) &&
    route.name !== "reports" &&
    route.name !== "orders" &&
    route.name !== "bookings" &&
    !(currentPage.value && (sellingControlPages.includes(currentPage.value) || employeeControlPages.includes(currentPage.value))),
);
provide(workspaceActionsDisabled, contentReadOnly);
const userName = computed(
  () =>
    store.user.displayName ||
    store.user.email ||
    (store.loading ? t("common.loading") : t("shell.accountOwner")),
);
const userInitials = computed(() => {
  const parts = userName.value.trim().split(/\s+/).filter(Boolean);
  return parts
    .slice(0, 2)
    .map((part) => part[0]?.toUpperCase() || "")
    .join("");
});
const roleLabel = computed(() => {
  const key = `shell.roles.${store.role}`;
  const label = t(key);
  return label === key ? store.role : label;
});
const subscriptionPlanName = computed(() =>
  store.subscription.planName === "Standard"
    ? t("shell.plans.standard")
    : store.subscription.planName,
);
const supportExpiry = computed(() => {
  if (!store.supportSession?.expiresAt) return t("shell.support.expiresSoon");
  return new Intl.DateTimeFormat(locale.value === "km" ? "km-KH" : "en", {
    hour: "numeric",
    minute: "2-digit",
  }).format(new Date(store.supportSession.expiresAt));
});

function openPasswordDialog() {
  accountOpen.value = false;
  passwordError.value = "";
  passwordOpen.value = true;
}

async function signOut() {
  signingOut.value = true;
  try {
    await store.signOut();
  } finally {
    signingOut.value = false;
  }
}

async function changePassword(currentPassword: string, newPassword: string) {
  passwordSaving.value = true;
  passwordError.value = "";
  try {
    await store.changePassword(currentPassword, newPassword);
    passwordOpen.value = false;
  } catch (error) {
    passwordError.value =
      error instanceof Error ? error.message : t("account.changeFailed");
  } finally {
    passwordSaving.value = false;
  }
}

provide(workspaceShellKey, {
  isMobile,
  search,
  home,
  shortcuts,
  manageModule,
  account: computed(() => ({
    name: userName.value,
    email: store.user.email,
    role: store.role,
    initials: userInitials.value,
    planName: subscriptionPlanName.value,
    expiresOn: store.subscription.expiresOn,
    signingOut: signingOut.value,
  })),
  openPasswordDialog,
  signOut,
});

function updateLayout(event: MediaQueryListEvent) {
  isMobile.value = !event.matches;
  manageSheetOpen.value = false;
  if (isMobile.value) {
    accountOpen.value = false;
    search.open.value = false;
  } else if (isMobileWorkspaceRoute(route.name)) {
    void router.replace("/");
  }
}

watch(
  [() => route.path, isMobile],
  async () => {
    if (!isMobile.value) return;
    await nextTick();
    shellScrollContainer.value?.scrollTo({ top: 0 });
  },
  { flush: "post" },
);

watch(
  workspaceHeader,
  (header, _, onCleanup) => {
    if (!header) return;
    const observer = new ResizeObserver(() => {
      headerHeight.value = header.offsetHeight;
    });
    observer.observe(header);
    onCleanup(() => observer.disconnect());
  },
  { flush: "post" },
);

function refreshAccessOnFocus() {
  if (store.loaded) void store.ensureWorkspaceAccess().catch(() => undefined);
}

onMounted(() => {
  void store.load();
  desktop.addEventListener("change", updateLayout);
  window.addEventListener("focus", refreshAccessOnFocus);
});
onUnmounted(() => {
  desktop.removeEventListener("change", updateLayout);
  window.removeEventListener("focus", refreshAccessOnFocus);
});
</script>

<style>
.workspace-mobile-shell:has([data-mobile-page-create]) #control-mobile-content {
  padding-bottom: 4.5rem;
}

.workspace-mobile-shell
  > div:first-child
  > header:not(.workspace-mobile-section-header) {
  padding-inline: 1rem !important;
}
</style>

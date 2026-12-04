<template>
  <aside class="sticky top-0 z-30 hidden h-dvh shrink-0 self-start lg:flex">
    <Button
      v-if="!openGroup && visibleGroups.length"
      variant="outline"
      size="md"
      icon="lucide-panel-left-open"
      class="absolute -right-4 top-5 z-10"
      :aria-label="t('shell.openSubmenu')"
      :tooltip="t('shell.openSubmenu')"
      @click="reopenSubmenu"
    />

    <SidebarRail class="!w-[84px] !px-2 !py-0 border-r border-outline-gray-1">
      <div
        class="grid h-[72px] w-full shrink-0 place-items-center border-b border-outline-gray-1"
      >
        <BrandMark
          :title="businessName"
          :logo-url="store.business.logoUrl"
          compact
        />
      </div>
      <SidebarRailItem
        id="workspace-search-trigger"
        :label="`${searchText.title} (Ctrl/Cmd+K)`"
        variant="ghost"
        class="!mt-2 !h-12 !w-full shrink-0 flex-col gap-1"
        :disabled="!store.loaded || !store.accessibleControlPages.length"
        aria-haspopup="dialog"
        @click="emit('openSearch')"
      >
        <Search :size="18" aria-hidden="true" />
        <KeyboardShortcut combo="Mod+K" class="!text-[10px]" />
      </SidebarRailItem>
      <nav
        :aria-label="t('shell.workspace')"
        class="min-h-0 w-full flex-1 space-y-1 overflow-y-auto overscroll-contain py-3"
      >
        <SidebarRailItem
          v-for="group in visibleGroups"
          :id="`workspace-group-${group.id}`"
          :key="group.id"
          :label="t(`nav.groups.${group.id}`)"
          variant="ghost"
          :active="activeRailItem === group.id"
          class="!h-12 !w-full flex-col gap-1"
          :aria-expanded="openGroupId === group.id"
          :aria-controls="
            openGroupId === group.id ? 'workspace-submenu' : undefined
          "
          @click="toggleGroup(group.id)"
        >
          <component :is="group.icon" :size="18" aria-hidden="true" />
          <span class="max-w-full truncate px-0.5 text-xs-medium">{{
            t(`nav.groups.${group.id}`)
          }}</span>
        </SidebarRailItem>
      </nav>
      <div
        class="flex w-full shrink-0 flex-col items-center gap-1 border-t border-outline-gray-1 py-2"
      >
        <SidebarRailItem
          :href="store.loaded ? store.publicMenuUrl || undefined : undefined"
          :label="t('common.viewMenu')"
          icon="lucide-external-link"
          variant="ghost"
          class="!h-9 !w-full"
          :disabled="!store.loaded || !store.publicMenuUrl"
          target="_blank"
          rel="noopener noreferrer"
        />
        <LanguageSwitcher compact />
        <SidebarRailItem
          :label="t('shell.openAccountMenu')"
          :description="`${userName} · ${roleLabel}`"
          variant="ghost"
          class="!size-10"
          :disabled="!store.loaded"
          @click="$emit('openAccount')"
        >
          <Avatar size="md" theme="amber"
            ><span class="text-xs-medium">{{ userInitials }}</span></Avatar
          >
        </SidebarRailItem>
      </div>
    </SidebarRail>

    <div
      v-if="openGroup"
      id="workspace-submenu"
      ref="submenu"
      @keydown.esc.stop="closeGroup"
    >
      <Sidebar
        width="14rem"
        :collapsible="false"
        :aria-label="t(`nav.groups.${openGroup.id}`)"
        class="border-r border-outline-gray-1"
      >
        <div
          class="flex h-[72px] shrink-0 items-center justify-between gap-2 border-b border-outline-gray-1 px-3"
        >
          <SidebarHeader
            :title="t(`nav.groups.${openGroup.id}`)"
            :show-logo="false"
          />
          <Button
            variant="ghost"
            size="md"
            icon="lucide-panel-left-close"
            :aria-label="t('shell.collapseSubmenu')"
            :tooltip="t('shell.collapseSubmenu')"
            @click="closeGroup"
          />
        </div>
        <div
          :key="openGroup.id"
          class="min-h-0 flex-1 space-y-1 overflow-y-auto overscroll-contain p-2"
        >
          <DefaultBranchSelector class="mb-3 border-b border-outline-gray-1 px-1 pb-3" />
          <template v-for="(section, sectionIndex) in openGroup.sections" :key="sectionIndex">
            <Divider v-if="sectionIndex > 0" flex-item class="!my-3" />
            <SidebarSection
              :id="`desktop-sidebar-section-${openGroup.id}-${sectionIndex}`"
              :title="t(sectionKind(openGroup.id, section) === 'settings' ? 'nav.settings' : 'nav.reports')"
              :collapsible="!!sectionKind(openGroup.id, section)"
              :open="sectionOpen(openGroup.id, section)"
              @toggle="toggleSection(openGroup.id, section)"
            >
            <template v-for="page in section" :key="page">
              <BookingSidebarLinks v-if="page === 'bookings'" />
              <SidebarItem
                v-else
                :route="pageRoute(page, openGroup.id)"
                :icon="pageNavigation[page].icon"
                :label="t(`nav.${page}`)"
                class="!h-9"
              />
            </template>
            </SidebarSection>
          </template>
        </div>
      </Sidebar>
    </div>
  </aside>

  <Dialog
    v-model:open="mobileOpen"
    :title="t('shell.workspace')"
    :show-close-button="false"
    size="sm"
    @after-leave="restoreNavigationFocus"
  >
    <template #title="{ close }">
      <div
        class="flex min-h-[72px] items-center gap-2 border-b border-outline-gray-1 px-4 py-2"
      >
        <BrandMark
          :title="businessName"
          :logo-url="store.business.logoUrl"
          compact
        />
        <div class="min-w-0 flex-1">
          <p class="text-sm-medium text-ink-gray-5">
            {{ t("shell.workspace") }}
          </p>
          <p class="break-words text-base-semibold text-ink-gray-9">
            {{ businessName }}
          </p>
        </div>
        <Button
          variant="ghost"
          size="md"
          icon="lucide-x"
          autofocus
          :aria-label="t('shell.closeNavigation')"
          @click="close"
        />
      </div>
    </template>
    <div id="workspace-navigation-drawer" class="flex min-h-0 flex-1 flex-col">
      <Sidebar
        width="100%"
        :collapsible="false"
        :aria-label="t('shell.workspace')"
        class="!h-auto min-h-0 flex-1 space-y-1 overflow-y-auto p-3"
      >
        <Button
          variant="outline"
          size="lg"
          icon-left="lucide-search"
          class="mb-3 w-full !justify-start"
          :disabled="!store.loaded || !store.accessibleControlPages.length"
          @click="requestMobileSearch"
        >
          {{ searchText.title }}
          <template #suffix><KeyboardShortcut combo="Mod+K" /></template>
        </Button>
        <DefaultBranchSelector class="mb-3 border-b border-outline-gray-1 pb-3" />
        <div v-for="group in visibleGroups" :key="group.id">
          <SidebarItem
            :label="t(`nav.groups.${group.id}`)"
            :icon="group.icon"
            :active="activeGroupId === group.id"
            class="!h-10"
            :aria-expanded="mobileGroupId === group.id"
            :aria-controls="`workspace-drawer-group-${group.id}`"
            @click="
              mobileGroupId = mobileGroupId === group.id ? null : group.id
            "
          >
            <template #suffix>
              <ChevronDown
                :size="15"
                class="transition-transform"
                :class="{ 'rotate-180': mobileGroupId === group.id }"
                aria-hidden="true"
              />
            </template>
          </SidebarItem>
          <div
            v-if="mobileGroupId === group.id"
            :id="`workspace-drawer-group-${group.id}`"
            class="space-y-1 border-l border-outline-gray-1 pl-2 ml-3"
          >
            <template v-for="(section, sectionIndex) in group.sections" :key="sectionIndex">
              <Divider v-if="sectionIndex > 0" flex-item class="!my-3" />
              <SidebarSection
                :id="`mobile-sidebar-section-${group.id}-${sectionIndex}`"
                :title="t(sectionKind(group.id, section) === 'settings' ? 'nav.settings' : 'nav.reports')"
                :collapsible="!!sectionKind(group.id, section)"
                :open="sectionOpen(group.id, section)"
                @toggle="toggleSection(group.id, section)"
              >
              <template v-for="page in section" :key="page">
                <BookingSidebarLinks v-if="page === 'bookings'" mobile @navigate="closeOnPageSelect" />
                <SidebarItem
                  v-else
                  :route="pageRoute(page, group.id)"
                  :label="t(`nav.${page}`)"
                  :icon="pageNavigation[page].icon"
                  class="!h-10"
                  @click="closeOnPageSelect"
                />
              </template>
              </SidebarSection>
            </template>
          </div>
        </div>
      </Sidebar>
      <div class="shrink-0 space-y-2 border-t border-outline-gray-1 p-3">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <Button
            :href="store.loaded ? store.publicMenuUrl || undefined : undefined"
            :disabled="!store.loaded || !store.publicMenuUrl"
            :label="t('common.viewMenu')"
            variant="subtle"
            icon-left="lucide-external-link"
            target="_blank"
            rel="noopener noreferrer"
          />
          <LanguageSwitcher />
        </div>
        <Button
          :disabled="!store.loaded"
          :aria-label="t('shell.openAccountMenu')"
          variant="outline"
          size="lg"
          class="w-full !justify-start"
          @click="requestMobileAccount"
        >
          <template #prefix>
            <Avatar size="sm" theme="amber">{{ userInitials }}</Avatar>
          </template>
          {{ userName }}
        </Button>
      </div>
    </div>
  </Dialog>
</template>

<script setup lang="ts">
import {
  Avatar,
  Button,
  Dialog,
  Divider,
  KeyboardShortcut,
  Sidebar,
  SidebarHeader,
  SidebarItem,
  SidebarRail,
  SidebarRailItem,
} from "frappe-ui";
import { computed, nextTick, onMounted, onUnmounted, ref, watch } from "vue";
import BookingSidebarLinks from "../views/bookings/BookingSidebarLinks.vue";
import SidebarSection from "./SidebarSection.vue";
import { useSidebarSections } from "../composables/useSidebarSections";
import { useI18n } from "vue-i18n";
import { useRoute } from "vue-router";
import {
  Armchair,
  BadgeDollarSign,
  BarChart3,
  CalendarClock,
  ChevronDown,
  ClipboardList,
  CreditCard,
  Images,
  LayoutDashboard,
  ListTree,
  Package,
  Palette,
  Printer,
  QrCode,
  Receipt,
  Send,
  Search,
  ShoppingCart,
  SlidersHorizontal,
  Store,
  Tags,
  Truck,
  Users,
  Utensils,
  type LucideIcon,
} from "lucide-vue-next";
import {
  controlPageIds,
  controlPages,
  type ControlPage,
} from "../../../../shared/controlPages";
import { controlModules, controlModuleSections, type ControlModule } from "../../../../shared/controlNavigation";
import { useAdminStore } from "../stores/admin";
import BrandMark from "./BrandMark.vue";
import DefaultBranchSelector from "./DefaultBranchSelector.vue";
import LanguageSwitcher from "./LanguageSwitcher.vue";
import { workspaceSearchText } from "../commands/workspaceCommands";

defineProps<{ userName: string; userInitials: string; roleLabel: string }>();
const emit = defineEmits<{ openAccount: []; openSearch: [] }>();
const mobileOpen = defineModel<boolean>("mobileOpen", { required: true });

const { t, locale } = useI18n();
const searchText = computed(() => workspaceSearchText[locale.value === "km" ? "km" : "en"]);
const route = useRoute();
const store = useAdminStore();
const { sectionKind, sectionOpen, toggleSection } = useSidebarSections();
const businessName = computed(() => store.business.name || "Angkor eMenu");

const moduleIcons = { menu: Utensils, service: ClipboardList, selling: ShoppingCart, business: Store } satisfies Record<ControlModule, LucideIcon>;
const groups = controlModules.map(module => ({ ...module, icon: moduleIcons[module.id] }));
type GroupId = ControlModule;

const pageNavigation = {
  overview: { group: "menu", icon: LayoutDashboard },
  users: { group: "business", icon: Users },
  business: { group: "business", icon: Store },
  tags: { group: "business", icon: Tags },
  branches: { group: "business", icon: Store },
  appearance: { group: "menu", icon: Palette },
  catalog: { group: "menu", icon: Package },
  menus: { group: "menu", icon: ListTree },
  priceLists: { group: "menu", icon: Tags },
  managePrices: { group: "menu", icon: BadgeDollarSign },
  sellingOverview: { group: "selling", icon: LayoutDashboard },
  cashierShiftOverview: { group: "selling", icon: CreditCard },
  posProfiles: { group: "selling", icon: SlidersHorizontal },
  documentSeries: { group: "selling", icon: Receipt },
  revenueGroups: { group: "menu", icon: Tags },
  deliveryCompanies: { group: "selling", icon: Truck },
  posSaleTypes: { group: "selling", icon: Tags },
  posPaymentTypes: { group: "selling", icon: CreditCard },
  currencyExchange: { group: 'selling', icon: BadgeDollarSign },
  printers: { group: "selling", icon: Printer },
  posCustomers: { group: "selling", icon: Users },
  salesList: { group: "selling", icon: Receipt },
  pendingSales: { group: "selling", icon: CalendarClock },
  tablePlan: { group: "selling", icon: Armchair },
  workingDays: { group: "selling", icon: CalendarClock },
  cashierShifts: { group: "selling", icon: CreditCard },
  saleSummaryReport: { group: "selling", icon: BarChart3 },
  saleTransactionReport: { group: "selling", icon: BarChart3 },
  hourlySaleSummary: { group: "selling", icon: BarChart3 },
  topSaleReport: { group: "selling", icon: BarChart3 },
  paymentTypeBreakdown: { group: "selling", icon: BarChart3 },
  voidSaleReport: { group: "selling", icon: BarChart3 },
    saleAnalyticsReport: { group: "selling", icon: BarChart3 },
  orders: { group: "service", icon: ClipboardList },
  bookings: { group: "service", icon: CalendarClock },
  tables: { group: "selling", icon: Armchair },
  telegramNotifications: { group: "business", icon: Send },
  reports: { group: "menu", icon: BarChart3 },
  banners: { group: "menu", icon: Images },
  qrDesigns: { group: "menu", icon: QrCode },
} satisfies Record<ControlPage, { group: GroupId | null; icon: LucideIcon }>;

const visibleGroups = computed(() =>
  groups
    .map((group) => {
      const sections = controlModuleSections(group.id, page => store.canAccessPage(page));
      return { ...group, sections };
    })
    .filter((group) => group.sections.length > 0),
);
const activeGroupId = computed(() => {
  const page = controlPageIds.find((page) => page === route.name);
  const preferred = page === "priceLists" && route.query.navModule === "selling" ? "selling" : null;
  const groupId = preferred && visibleGroups.value.some(group => group.id === preferred) ? preferred : page ? pageNavigation[page].group : null;
  return visibleGroups.value.some((group) => group.id === groupId) ? groupId : null;
});
function pageRoute(page: ControlPage, group: GroupId) {
  return page === "priceLists" && group === "selling"
    ? { path: controlPages[page].path, query: { navModule: group } }
    : controlPages[page].path;
}
const defaultGroupId = computed(
  () => activeGroupId.value ?? visibleGroups.value[0]?.id ?? null,
);
const groupStorageKey = "angkor_emenu_control_submenu_group";
const openGroupId = ref<GroupId | null>(null);
try {
  const savedValue = localStorage.getItem(groupStorageKey);
  const savedGroup = savedValue === "design" ? "menu" : savedValue;
  if (savedGroup && savedGroup !== "collapsed") {
    openGroupId.value =
      visibleGroups.value.find((group) => group.id === savedGroup)?.id ??
      defaultGroupId.value;
  }
} catch {
  // Navigation preferences still work for this session.
}
const openGroup = computed(() =>
  visibleGroups.value.find((group) => group.id === openGroupId.value),
);
// Opening a group and visiting a page share one rail selection.
const activeRailItem = computed(() => {
  if (openGroup.value) return openGroup.value.id;
  return activeGroupId.value;
});
const submenu = ref<HTMLElement>();
const mobileGroupId = ref<GroupId | null>(null);

watch(openGroupId, (groupId) => {
  try {
    localStorage.setItem(groupStorageKey, groupId ?? "collapsed");
  } catch {
    // Navigation preferences still work for this session.
  }
});

watch(
  () => route.name,
  () => {
    if (openGroupId.value && openGroupId.value !== activeGroupId.value)
      closeGroup();
  },
);

async function toggleGroup(id: GroupId) {
  if (openGroupId.value === id) {
    closeGroup();
    return;
  }
  openGroupId.value = id;
  await nextTick();
  const link =
    submenu.value?.querySelector<HTMLAnchorElement>("a[aria-current=page]") ??
    submenu.value?.querySelector<HTMLAnchorElement>("a");
  link?.focus();
}

function reopenSubmenu() {
  const id = defaultGroupId.value;
  if (id) void toggleGroup(id);
}

function closeGroup() {
  const id = openGroupId.value;
  if (id && submenu.value?.contains(document.activeElement)) {
    document.getElementById(`workspace-group-${id}`)?.focus();
  }
  openGroupId.value = null;
}

function closeOnPageSelect(event: MouseEvent) {
  if (
    event.button !== 0 ||
    event.ctrlKey ||
    event.metaKey ||
    event.shiftKey ||
    event.altKey
  ) {
    return;
  }
  if (mobileOpen.value) mobileOpen.value = false;
  else closeGroup();
}

watch(
  mobileOpen,
  (open) => {
    if (open) mobileGroupId.value = activeGroupId.value;
  },
  { flush: "sync" },
);

let accountRequested = false;
let searchRequested = false;
function requestMobileSearch() {
  searchRequested = true;
  mobileOpen.value = false;
}
function requestMobileAccount() {
  accountRequested = true;
  mobileOpen.value = false;
}

const desktop = window.matchMedia("(min-width: 1024px)");
function restoreNavigationFocus() {
  if (!desktop.matches && !mobileOpen.value)
    document.getElementById("workspace-navigation-trigger")?.focus();
  if (accountRequested) {
    accountRequested = false;
    emit("openAccount");
  }
  if (searchRequested) {
    searchRequested = false;
    emit("openSearch");
  }
}
function closeDrawerOnDesktop(event: MediaQueryListEvent) {
  if (event.matches) mobileOpen.value = false;
}
onMounted(() => desktop.addEventListener("change", closeDrawerOnDesktop));
onUnmounted(() => desktop.removeEventListener("change", closeDrawerOnDesktop));
</script>

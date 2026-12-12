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

    <SidebarRail class="!w-24 !px-2 !py-0 border-r border-outline-gray-1">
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
        class="min-h-0 w-full flex-1 space-y-1 overflow-y-auto overscroll-contain py-3 [scrollbar-width:thin]"
      >
        <SidebarRailItem
          v-for="group in visibleGroups"
          :id="`workspace-group-${group.id}`"
          :key="group.id"
          :label="railLabel(group.id)"
          :description="railLabelKeys[group.id] ? t(`nav.groups.${group.id}`) : undefined"
          variant="ghost"
          :active="activeGroupId === group.id"
          class="!h-auto !min-h-12 !w-full flex-col gap-1 px-1 py-2"
          :aria-expanded="openGroupId === group.id"
          :aria-controls="
            openGroupId === group.id ? 'workspace-submenu' : undefined
          "
          @click="toggleGroup(group.id)"
        >
          <component :is="group.icon" :size="18" class="shrink-0" aria-hidden="true" />
          <span class="max-w-full text-center text-xs-medium leading-snug [overflow-wrap:anywhere]">
            {{ railLabel(group.id) }}
          </span>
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
              :title="t(`nav.${sectionKind(openGroup.id, section) ?? 'reports'}`)"
              :collapsible="!!sectionKind(openGroup.id, section)"
              :open="sectionOpen(openGroup.id, section)"
              @toggle="toggleSection(openGroup.id, section)"
            >
            <template v-for="page in section" :key="page">
              <BookingSidebarLinks v-if="page === 'bookings'" />
              <SidebarItem
                v-else
                :route="workspacePageRoute(page, openGroup.id)"
                :icon="pageNavigation[page].icon"
                :label="t(page === 'menus' && openGroup.id === 'menu' ? 'nav.menuPage' : `nav.${page}`)"
                class="!h-9"
                @pointerenter="preloadPage(page, openGroup.id, $event)"
                @focusin="preloadPage(page, openGroup.id)"
              />
            </template>
            </SidebarSection>
          </template>
        </div>
      </Sidebar>
    </div>
  </aside>

</template>

<script setup lang="ts">
import {
  Avatar,
  Button,
  Divider,
  KeyboardShortcut,
  Sidebar,
  SidebarHeader,
  SidebarItem,
  SidebarRail,
  SidebarRailItem,
} from "frappe-ui";
import { computed, nextTick, ref, watch } from "vue";
import BookingSidebarLinks from "../views/bookings/BookingSidebarLinks.vue";
import SidebarSection from "./SidebarSection.vue";
import { useSidebarSections } from "../composables/useSidebarSections";
import { useI18n } from "vue-i18n";
import { loadRouteLocation, useRoute, useRouter } from "vue-router";
import { Search } from "lucide-vue-next";
import type { ControlModule } from "../../../../shared/controlNavigation";
import type { ControlPage } from "../../../../shared/controlPages";
import { useWorkspaceNavigation, workspacePageRoute } from "../composables/useWorkspaceNavigation";
import { useAdminStore } from "../stores/admin";
import BrandMark from "./BrandMark.vue";
import DefaultBranchSelector from "./DefaultBranchSelector.vue";
import LanguageSwitcher from "./LanguageSwitcher.vue";
import { workspaceSearchText } from "../commands/workspaceCommands";

defineProps<{ userName: string; userInitials: string; roleLabel: string }>();
const emit = defineEmits<{ openAccount: []; openSearch: [] }>();

const { t, locale } = useI18n();
const searchText = computed(() => workspaceSearchText[locale.value === "km" ? "km" : "en"]);
const route = useRoute();
const router = useRouter();
const store = useAdminStore();
const { sectionKind, sectionOpen, toggleSection } = useSidebarSections();
const businessName = computed(() => store.business.name || "Angkor eMenu");
const railLabelKeys: Partial<Record<ControlModule, string>> = {
  products: "nav.products",
  employees: "nav.railEmployees",
};

function railLabel(id: ControlModule) {
  return t(railLabelKeys[id] ?? `nav.groups.${id}`);
}

function preloadPage(page: ControlPage, group: ControlModule, pointer?: PointerEvent) {
  if (pointer?.pointerType === "touch" || route.name === page) return;
  void loadRouteLocation(router.resolve(workspacePageRoute(page, group))).catch(() => undefined);
}

const { visibleGroups, activeGroupId, pageNavigation } = useWorkspaceNavigation();
const defaultGroupId = computed(
  () => activeGroupId.value ?? visibleGroups.value[0]?.id ?? null,
);
const groupStorageKey = "angkor_emenu_control_submenu_group";
const submenuExpanded = ref(false);
const browsingGroupId = ref<ControlModule | null>(null);
try {
  const savedValue = localStorage.getItem(groupStorageKey);
  submenuExpanded.value = Boolean(savedValue && savedValue !== "collapsed");
} catch {
  // Navigation preferences still work for this session.
}
const openGroupId = computed(() =>
  submenuExpanded.value
    ? (visibleGroups.value.find((group) => group.id === browsingGroupId.value)?.id ?? defaultGroupId.value)
    : null,
);
const openGroup = computed(() =>
  visibleGroups.value.find((group) => group.id === openGroupId.value),
);
const submenu = ref<HTMLElement>();

watch(openGroupId, (groupId) => {
  if (!groupId && submenuExpanded.value) return;
  try {
    localStorage.setItem(groupStorageKey, groupId ?? "collapsed");
  } catch {
    // Navigation preferences still work for this session.
  }
});

watch(
  [() => route.path, activeGroupId],
  () => {
    const focusWasInSubmenu = submenu.value?.contains(document.activeElement);
    browsingGroupId.value = null;
    if (focusWasInSubmenu) void focusSubmenuLink();
  },
);

function toggleGroup(id: ControlModule) {
  if (openGroupId.value === id) {
    closeGroup();
    return;
  }
  browsingGroupId.value = id;
  submenuExpanded.value = true;
  void focusSubmenuLink();
}

async function focusSubmenuLink() {
  await nextTick();
  const link =
    submenu.value?.querySelector<HTMLAnchorElement>("a[aria-current=page]") ??
    submenu.value?.querySelector<HTMLAnchorElement>("a");
  link?.focus();
}

function reopenSubmenu() {
  const id = defaultGroupId.value;
  if (id) toggleGroup(id);
}

function closeGroup() {
  const id = openGroupId.value;
  if (id && submenu.value?.contains(document.activeElement)) {
    document.getElementById(`workspace-group-${id}`)?.focus();
  }
  submenuExpanded.value = false;
  browsingGroupId.value = null;
}

</script>

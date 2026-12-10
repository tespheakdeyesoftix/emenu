<template>
  <div class="mx-auto max-w-xl">
    <template v-if="group">
      <div v-if="visibleGroups.length > 1" class="mb-4 overflow-x-auto">
        <TabButtons
          :model-value="group.id"
          :options="tabs"
          :aria-label="t('mobileWorkspace.manage')"
          variant="underline"
          size="md"
          fluid
          @update:model-value="selectModule"
        />
      </div>
      <p
        v-if="pinnable"
        class="mb-2 mt-0 text-xs text-ink-gray-6"
        aria-live="polite"
      >
        {{
          t("mobileWorkspace.pinnedCount", {
            count: shortcuts.pinned.value.length,
            max: shortcuts.limit,
          })
        }}
      </p>

      <div :key="group.id" class="space-y-3">
        <div
          v-for="(section, index) in group.sections"
          :key="index"
          class="divide-y divide-outline-gray-1 rounded-6 border border-outline-gray-1 p-1"
        >
          <MobileWorkspaceRow
            v-if="sectionKind(group.id, section)"
            :label="t(`nav.${sectionKind(group.id, section)}`)"
            :aria-expanded="sectionExpanded(index, section)"
            :aria-controls="`mobile-manage-section-${menuId}-${index}`"
            @click="expanded[index] = !sectionExpanded(index, section)"
          >
            <template #suffix
              ><ChevronDown
                aria-hidden="true"
                class="size-4 text-ink-gray-5"
                :class="{ 'rotate-180': sectionExpanded(index, section) }"
            /></template>
          </MobileWorkspaceRow>
          <div
            v-show="!sectionKind(group.id, section) || sectionExpanded(index, section)"
            :id="`mobile-manage-section-${menuId}-${index}`"
            class="divide-y divide-outline-gray-1"
          >
            <template v-for="page in section" :key="page">
              <div v-if="page === 'bookings'">
                <MobileWorkspaceRow
                  :label="t('nav.bookings')"
                  :icon="pageNavigation.bookings.icon"
                  :aria-expanded="bookingsOpen"
                  :aria-controls="bookingsId"
                  @click="bookingsOpen = !bookingsOpen"
                >
                  <template #suffix
                    ><ChevronDown
                      aria-hidden="true"
                      class="size-4 text-ink-gray-5"
                      :class="{ 'rotate-180': bookingsOpen }"
                  /></template>
                </MobileWorkspaceRow>
                <div
                  v-show="bookingsOpen"
                  :id="bookingsId"
                  class="ms-4 divide-y divide-outline-gray-1 border-s border-outline-gray-1 ps-1"
                >
                  <div
                    v-for="item in bookingPages"
                    :key="item.id"
                    class="flex items-center gap-1"
                  >
                    <MobileWorkspaceRow
                      :route="item.path"
                      :label="item.label"
                      class="min-w-0 flex-1"
                      @click="navigate"
                    />
                    <WorkspaceShortcutPin
                      v-if="pinnable"
                      :command-id="item.id"
                      :label="item.label"
                    />
                  </div>
                </div>
              </div>
              <div v-else class="flex items-center gap-1">
                <MobileWorkspaceRow
                  :route="workspacePageRoute(page, group.id, true)"
                  :label="t(page === 'menus' && group.id === 'menu' ? 'nav.menuPage' : `nav.${page}`)"
                  :icon="pageNavigation[page].icon"
                  class="min-w-0 flex-1"
                  @click="navigate"
                />
                <WorkspaceShortcutPin
                  v-if="pinnable"
                  :command-id="page"
                  :label="t(`nav.${page}`)"
                />
              </div>
            </template>
          </div>
        </div>
      </div>
    </template>
    <p v-else class="m-0 text-sm text-ink-gray-6">
      {{ t("mobileWorkspace.noPages") }}
    </p>
  </div>
</template>

<script setup lang="ts">
import { TabButtons, type TabButtonValue } from "frappe-ui";
import { ChevronDown } from "lucide-vue-next";
import { computed, ref, useId, watch } from "vue";
import { useI18n } from "vue-i18n";
import MobileWorkspaceRow from "./MobileWorkspaceRow.vue";
import WorkspaceShortcutPin from "./WorkspaceShortcutPin.vue";
import { sectionKind } from "../composables/useSidebarSections";
import {
  useWorkspaceNavigation,
  workspacePageRoute,
} from "../composables/useWorkspaceNavigation";
import { useWorkspaceShell } from "../composables/workspaceShellContext";
import type { ControlModule } from "../../../../shared/controlNavigation";
import type { ControlPage } from "../../../../shared/controlPages";

const { t } = useI18n();
const props = defineProps<{
  selectedModule?: ControlModule;
  pinnable?: boolean;
}>();
const emit = defineEmits<{
  selectModule: [module: ControlModule];
  navigate: [];
}>();
const { search, shortcuts } = useWorkspaceShell();
const menuId = useId();
const bookingsId = `mobile-manage-bookings-${menuId}`;
const { visibleGroups, pageNavigation } = useWorkspaceNavigation();
const group = computed(
  () =>
    visibleGroups.value.find((item) => item.id === props.selectedModule) ??
    visibleGroups.value[0],
);
const tabs = computed(() =>
  visibleGroups.value.map((item) => ({
    value: item.id,
    label: t(`nav.groups.${item.id}`),
  })),
);
const bookingPages = computed(() =>
  search.commands.value.filter(
    (command) => command.page === "bookings" && !command.action,
  ),
);
const expanded = ref<Record<number, boolean>>({});
function sectionExpanded(index: number, section: ControlPage[]) {
  return expanded.value[index] ?? (group.value?.id === "employees" && sectionKind("employees", section) === "attendance");
}
const bookingsOpen = ref(false);

watch(
  () => group.value?.id,
  () => {
    expanded.value = {};
    bookingsOpen.value = false;
  },
);

function selectModule(value: TabButtonValue) {
  const module = visibleGroups.value.find((item) => item.id === value);
  if (module) emit("selectModule", module.id);
}

function navigate(event: MouseEvent) {
  if (
    event.button === 0 &&
    !event.ctrlKey &&
    !event.metaKey &&
    !event.shiftKey &&
    !event.altKey
  )
    emit("navigate");
}
</script>

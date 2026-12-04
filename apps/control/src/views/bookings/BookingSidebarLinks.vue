<script setup lang="ts">
import { computed } from "vue";
import { useRoute } from "vue-router";
import { useI18n } from "vue-i18n";
import { Divider, SidebarItem } from "frappe-ui";
import {
  CalendarDays,
  Settings,
  ChartColumn,
  LayoutDashboard,
  LayoutGrid,
  List,
} from "lucide-vue-next";
import { useAdminStore } from "../../stores/admin";
import { bookingPages } from "./bookingLabels";
defineProps<{ mobile?: boolean }>();
defineEmits<{ navigate: [event: MouseEvent] }>();
const store = useAdminStore();
const pages = computed(() => bookingPages.filter(p => p.id !== "settings" || ["owner","manager"].includes(store.role)));
const route = useRoute();
const { t, locale } = useI18n();
const icons = {
  overview: LayoutDashboard,
  list: List,
  calendar: CalendarDays,
  tables: LayoutGrid,
  reports: ChartColumn,
  settings: Settings,
};
const activeSection = computed(() => {
  if (route.name !== "bookings") return null;
  const section = route.params.bookingId;
  if (!section) return "overview";
  return bookingPages.find((page) => page.id === section)?.id ?? "list";
});
</script>
<template>
  <p class="px-3 pb-1 pt-2 text-xs-medium text-ink-gray-5">
    {{ t("nav.bookings") }}
  </p>
  <template v-for="item in pages" :key="item.id">
    <Divider v-if="item.id === 'reports' || item.id === 'settings'" flex-item class="!my-3" />
    <SidebarItem
    :route="'/bookings/' + item.id"
    :label="locale === 'km' ? item.km : item.en"
    :icon="icons[item.id]"
    :active="item.id === activeSection"
    :class="mobile ? '!h-10' : '!h-9'"
    @click="$emit('navigate', $event)"
    />
  </template>
</template>

<template>
  <section
    v-if="error || (data?.counts.total ?? 0) > 0"
    aria-labelledby="home-attendance-title"
  >
    <div class="mb-2 flex flex-wrap items-center justify-between gap-x-2">
      <div>
        <h2
          id="home-attendance-title"
          class="m-0 text-lg font-semibold text-ink-gray-9"
        >
          {{ t("attendance.homeTitle") }}
        </h2>
        <p v-if="branchName" class="mb-0 mt-1 text-xs text-ink-gray-6">
          {{ branchName }}
        </p>
      </div>
      <Button
        :route="controlPages.employeeAttendance.path"
        :label="t('attendance.homeOpenRecord')"
        icon-right="lucide-arrow-right"
        variant="ghost"
      />
    </div>
    <Alert
      v-if="error"
      theme="red"
      :title="error"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }"
    />
    <div v-else-if="data" class="grid grid-cols-3 gap-2">
      <Button
        v-for="group in groups"
        :id="triggerId(group)"
        :key="group.id"
        type="button"
        variant="outline"
        :aria-expanded="open && activeGroup.id === group.id"
        aria-haspopup="dialog"
        class="!h-auto min-w-0 !items-start !justify-start !rounded-xl !p-2.5 text-start [&>span.truncate]:w-full [&>span.truncate]:whitespace-normal"
        :class="group.appearance"
        @click="showRoster(group)"
      >
        <span class="flex items-center justify-between gap-1">
          <span class="text-2xl font-semibold tabular-nums">{{
            groupCount(group)
          }}</span>
          <ChevronRight :size="15" aria-hidden="true" class="shrink-0" />
        </span>
        <span class="mt-1 block break-words text-xs font-medium">{{
          t(group.label)
        }}</span>
      </Button>
    </div>
  </section>

  <BottomSheet
    v-model:open="open"
    :title="t(activeGroup.label)"
    @after-leave="restoreFocus"
  >
    <div class="space-y-3 px-4 pb-[max(1rem,env(safe-area-inset-bottom))]">
      <p class="m-0 flex flex-wrap items-center gap-2 text-sm text-ink-gray-6">
        <time :datetime="home.businessDate">{{
          attendanceDate(home.businessDate)
        }}</time>
        <span v-if="branchName">· {{ branchName }}</span>
      </p>
      <Alert
        v-if="roster.error.value"
        theme="red"
        :title="roster.error.value"
        :primary-action="{ label: t('common.tryAgain'), onClick: roster.load }"
      />
      <LoadingText
        v-else-if="roster.loading.value"
        :text="t('common.loading')"
        role="status"
      />
      <p
        v-else-if="!employees.length"
        class="m-0 rounded-xl bg-surface-gray-2 p-3 text-sm text-ink-gray-6"
      >
        {{ t(activeGroup.emptyLabel) }}
      </p>
      <ul v-else class="m-0 grid list-none gap-2 p-0">
        <li
          v-for="{ employee, avatar, status } in employees"
          :key="employee.id"
          class="flex items-center gap-2.5 rounded-xl border border-outline-gray-2 p-3"
        >
          <EmployeeAvatar :employee="avatar" />
          <div class="min-w-0 flex-1">
            <p class="m-0 break-words text-sm font-semibold text-ink-gray-9">
              {{ employee.name }}
            </p>
            <p class="m-0 mt-0.5 break-all font-mono text-xs text-ink-gray-6">
              {{ employee.code }}
            </p>
          </div>
          <Badge
            :theme="statusTheme[status]"
            :label="t(`attendance.${status}`)"
          />
        </li>
      </ul>
      <div
        v-if="page > 1 || total > pageSize"
        class="flex flex-wrap items-center justify-between gap-2"
      >
        <Button
          :label="t('pages.orders.previous')"
          :disabled="page === 1 || roster.loading.value"
          @click="page--"
        />
        <span class="text-xs text-ink-gray-6">{{
          t("pages.orders.page", { page })
        }}</span>
        <Button
          :label="t('pages.orders.next')"
          :disabled="page * pageSize >= total || roster.loading.value"
          @click="page++"
        />
      </div>
    </div>
  </BottomSheet>
</template>

<script setup lang="ts">
import { Alert, Badge, BottomSheet, Button, LoadingText } from "frappe-ui";
import { ChevronRight } from "lucide-vue-next";
import { computed, ref, shallowRef, useId, watch } from "vue";
import { useI18n } from "vue-i18n";
import { controlPages } from "../../../../../shared/controlPages";
import type {
  AttendanceDayPage,
  AttendanceStatus,
} from "../../../../../shared/employeeAttendance";
import type { WorkspaceHome } from "../../../../../shared/workspaceHome";
import { useAdminStore } from "../../stores/admin";
import EmployeeAvatar from "../employees/components/EmployeeAvatar.vue";
import {
  attendanceDate,
  attendancePath,
  statusTheme,
  useAttendanceQuery,
} from "../employees/composables/useAttendance";

const groups = [
  {
    id: "present",
    statuses: ["present"],
    label: "attendance.present",
    emptyLabel: "attendance.homeNoPresent",
    appearance: "!border-outline-green-3 !bg-surface-green-2 !text-ink-green-7",
  },
  {
    id: "absences",
    statuses: ["absent", "day_off"],
    label: "attendance.homeAbsences",
    emptyLabel: "attendance.homeNoAbsences",
    appearance: "!border-outline-amber-3 !bg-surface-amber-2 !text-ink-amber-7",
  },
  {
    id: "unmarked",
    statuses: ["unmarked"],
    label: "attendance.unmarked",
    emptyLabel: "attendance.homeNoUnmarked",
    appearance: "!border-outline-gray-2 !bg-surface-gray-2 !text-ink-gray-8",
  },
] as const;
type AttendanceGroup = (typeof groups)[number];

const props = defineProps<{ home: WorkspaceHome }>();
const { t } = useI18n();
const store = useAdminStore();
const branchName = computed(() =>
  store.workspaceBranches.length > 1
    ? store.workspaceBranches.find(
        (branch) => branch.id === props.home.branchId,
      )?.name
    : "",
);
const open = ref(false);
const activeGroup = shallowRef<AttendanceGroup>(groups[0]);
const page = ref(1);
const pageSize = 10;
const sectionId = `home-attendance-${useId()}`;
const triggerId = (group: AttendanceGroup) => `${sectionId}-${group.id}`;

function attendanceQuery(
  limit: number,
  statuses: readonly AttendanceStatus[] = [],
  currentPage = 1,
) {
  const params = new URLSearchParams({
    branchId: props.home.branchId,
    workDate: props.home.businessDate,
    punches: "0",
    page_size: String(limit),
    page: String(currentPage),
  });
  for (const status of statuses) params.append("status", status);
  return `${attendancePath("/attendance")}?${params}`;
}

const { data, error, load } = useAttendanceQuery<AttendanceDayPage>(() =>
  attendanceQuery(1),
);
const roster = useAttendanceQuery<AttendanceDayPage>(() =>
  open.value
    ? attendanceQuery(pageSize, activeGroup.value.statuses, page.value)
    : "",
);
const total = computed(
  () => roster.data.value?.total ?? groupCount(activeGroup.value),
);
const employees = computed(() =>
  (roster.data.value?.rows ?? []).map(({ employee, status }) => ({
    employee,
    status,
    avatar: {
      id: employee.id,
      employeeName: employee.name,
      hasPhoto: employee.hasPhoto,
    },
  })),
);
watch(
  () => props.home,
  (current, previous) => {
    if (
      current.branchId !== previous.branchId ||
      current.businessDate !== previous.businessDate
    ) {
      open.value = false;
      page.value = 1;
      return;
    }
    void load();
    if (open.value) void roster.load();
  },
);
watch(roster.data, (value) => {
  if (value && !value.rows.length && page.value > 1)
    page.value = Math.max(1, Math.ceil(value.total / pageSize));
});
watch(
  () => data.value?.counts.total,
  (count) => {
    if (count === 0) open.value = false;
  },
);
function groupCount(group: AttendanceGroup) {
  return group.statuses.reduce(
    (total, status) => total + (data.value?.counts[status] ?? 0),
    0,
  );
}
function showRoster(group: AttendanceGroup) {
  activeGroup.value = group;
  page.value = 1;
  open.value = true;
}
function restoreFocus() {
  if (!open.value)
    document.getElementById(triggerId(activeGroup.value))?.focus();
}
</script>

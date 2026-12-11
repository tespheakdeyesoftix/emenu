<template>
  <span ref="target" class="inline-flex shrink-0" aria-hidden="true">
    <Avatar
      :key="photoUrl"
      :image="photoUrl || undefined"
      :class="large ? 'size-14' : 'size-8'"
      :size="large ? '3xl' : 'lg'"
    >
      {{ businessInitials(employee.employeeName) }}
    </Avatar>
  </span>
</template>

<script setup lang="ts">
import { Avatar } from "frappe-ui";
import { onMounted, onScopeDispose, ref, watch } from "vue";
import { businessInitials } from "../../../../../../shared/businessInitials";
import type { EmployeeListRow } from "../../../../../../shared/employees";
import { useEmployeeClient } from "../composables/employeeClient";

const props = defineProps<{
  employee: Pick<EmployeeListRow, "id" | "employeeName" | "hasPhoto">;
  large?: boolean;
  eager?: boolean;
}>();
const client = useEmployeeClient();
const target = ref<HTMLElement | null>(null);
const visible = ref(Boolean(props.eager));
const photoUrl = ref("");
let observer: IntersectionObserver | undefined;

function releasePhoto() {
  if (photoUrl.value) URL.revokeObjectURL(photoUrl.value);
  photoUrl.value = "";
}

watch(
  [() => props.employee, visible],
  async ([employee, isVisible], _, onCleanup) => {
    releasePhoto();
    if (!isVisible || !employee.hasPhoto) return;
    const controller = new AbortController();
    onCleanup(() => controller.abort());
    try {
      const image = await client.photo(employee.id, controller.signal);
      if (!controller.signal.aborted && image.size)
        photoUrl.value = URL.createObjectURL(image);
    } catch {
      // Photos can be removed or access can change while the list is open.
    }
  },
  { immediate: true },
);

onMounted(() => {
  if (visible.value) return;
  if (!target.value || typeof IntersectionObserver === "undefined") {
    visible.value = true;
    return;
  }
  observer = new IntersectionObserver(
    (entries) => {
      if (!entries.some((entry) => entry.isIntersecting)) return;
      visible.value = true;
      observer?.disconnect();
    },
    { rootMargin: "160px" },
  );
  observer.observe(target.value);
});

onScopeDispose(() => {
  observer?.disconnect();
  releasePhoto();
});
</script>

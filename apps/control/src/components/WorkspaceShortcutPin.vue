<template>
  <Button
    :variant="pinned ? 'subtle' : 'ghost'"
    size="lg"
    :icon="pinned ? 'lucide-pin-off' : 'lucide-pin'"
    :aria-label="actionLabel"
    :title="actionLabel"
    :aria-pressed="pinned"
    @click="toggle"
  />
</template>

<script setup lang="ts">
import { Button, toast } from "frappe-ui";
import { computed } from "vue";
import { useI18n } from "vue-i18n";
import { useWorkspaceShell } from "../composables/workspaceShellContext";

const props = defineProps<{ commandId: string; label: string }>();
const { t } = useI18n();
const { shortcuts } = useWorkspaceShell();
const pinned = computed(() => shortcuts.isPinned(props.commandId));
const actionLabel = computed(() =>
  t(pinned.value ? "mobileWorkspace.unpin" : "mobileWorkspace.pin", {
    page: props.label,
  }),
);

function toggle() {
  if (shortcuts.toggle(props.commandId) === "limit") {
    toast.error(t("mobileWorkspace.pinLimit", { max: shortcuts.limit }));
  }
}
</script>

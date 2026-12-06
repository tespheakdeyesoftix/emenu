<template>
  <template v-if="mobile">
    <Teleport
      v-if="actions.length && !store.isReadOnly && !actionsDisabled"
      defer
      to="#control-mobile-create-actions"
    >
      <Button
        v-if="primary"
        v-bind="fabProps"
        :aria-haspopup="primary.dialog ? 'dialog' : undefined"
        @click="primary.onClick()"
      />
      <Dropdown v-else :options="menuOptions" :disabled="fabProps.disabled" side="top" align="end" :offset="8">
        <template #trigger><Button v-bind="fabProps" /></template>
        <template #item-label="{ item }">
          <span class="flex min-h-9 items-center">{{ item.label }}</span>
        </template>
      </Dropdown>
    </Teleport>
  </template>
  <template v-else>
    <Button
      v-for="action in desktopActions"
      :key="action.label"
      type="button"
      :variant="action.variant ?? 'solid'"
      :size="action.size ?? 'lg'"
      :icon-left="action.icon ?? 'lucide-plus'"
      :label="action.label"
      :disabled="action.disabled"
      :title="action.help"
      :aria-description="action.help"
      :aria-haspopup="action.dialog ? 'dialog' : undefined"
      @click="action.onClick()"
    />
  </template>
</template>

<script setup lang="ts">
import { Button, Dropdown, type ButtonProps } from "frappe-ui";
import { computed, inject } from "vue";
import { useI18n } from "vue-i18n";
import { workspaceShellKey } from "../composables/workspaceShellContext";
import { useAdminStore } from "../stores/admin";
import { workspaceActionsDisabled } from "../utils/workspaceHeader";

type CreateAction = {
  label: string;
  onClick: () => void;
  icon?: string;
  variant?: ButtonProps["variant"];
  size?: ButtonProps["size"];
  disabled?: boolean;
  help?: string;
  dialog?: boolean;
  mobileOnly?: boolean;
};

const props = defineProps<{ actions: readonly CreateAction[] }>();
const { t } = useI18n();
const store = useAdminStore();
const mobile = inject(workspaceShellKey, null)?.isMobile;
const actionsDisabled = inject(workspaceActionsDisabled);
const desktopActions = computed(() => props.actions.filter(action => !action.mobileOnly));
const primary = computed(() => props.actions.length === 1 ? props.actions[0] : undefined);
const fabProps = computed(() => ({
  type: "button" as const,
  variant: "solid" as const,
  size: "lg" as const,
  icon: "lucide-plus",
  class: "!size-14 !rounded-full shadow-lg [&_svg]:!size-6",
  "data-mobile-page-create": "",
  "aria-label": primary.value?.label ?? t("common.add"),
  "aria-description": primary.value?.help,
  title: primary.value?.help || primary.value?.label || t("common.add"),
  disabled: props.actions.every(action => action.disabled),
}));
const menuOptions = computed(() => props.actions.map(action => ({
  label: action.label,
  icon: action.icon ?? "lucide-plus",
  description: action.help,
  disabled: action.disabled,
  onClick: action.onClick,
})));
</script>

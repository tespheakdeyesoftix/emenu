<template>
  <Dialog
    v-if="open"
    :open="true"
    :title="title"
    :size="dialogSizes[size]"
    :dismissible="closeOnBackdrop"
    :show-close-button="false"
    @close="$emit('close')"
  >
    <template #title="{ close }">
      <div class="flex items-center justify-between gap-3">
        <h2 class="min-w-0 text-xl-semibold text-ink-gray-9">{{ title }}</h2>
        <div class="ml-auto flex shrink-0 items-center gap-1">
          <slot name="header-actions" />
          <Button
            variant="ghost"
            icon="lucide-x"
            :aria-label="t('common.close')"
            @click="close"
          />
        </div>
      </div>
    </template>
    <div
      class="admin-modal-body"
      :class="{
        'admin-modal-body--window': fullscreen,
        'admin-modal-body--fixed': fixedHeight,
        'admin-modal-body--fullscreen': mobileFullscreen,
        'admin-modal-body--fit': fitViewport,
      }"
    >
      <slot />
    </div>
    <template v-if="$slots.footer" #actions>
      <slot name="footer" />
    </template>
  </Dialog>
</template>

<script setup lang="ts">
import { Button, Dialog } from "frappe-ui";
import { useI18n } from "vue-i18n";

const dialogSizes = {
  default: "lg",
  medium: "2xl",
  large: "5xl",
  wide: "7xl",
} as const;

withDefaults(
  defineProps<{
    open: boolean;
    title: string;
    closeOnBackdrop?: boolean;
    size?: keyof typeof dialogSizes;
    mobileFullscreen?: boolean;
    fixedHeight?: boolean;
    fullscreen?: boolean;
    fitViewport?: boolean;
  }>(),
  {
    closeOnBackdrop: true,
    size: "default",
  },
);
defineEmits<{ close: [] }>();
const { t } = useI18n();
</script>

<style>
.dialog-scroll-container [data-position]:has(.admin-modal-body--fit) {
  height: 100dvh;
  min-height: 0;
  padding: 1rem;
}
[data-slot="content"]:has(.admin-modal-body--fit) {
  display: flex;
  flex-direction: column;
  max-height: calc(100dvh - 2rem);
  margin: 0;
}
[data-slot="content"]:has(.admin-modal-body--fit) > :first-child {
  display: flex;
  flex: 1;
  min-height: 0;
  flex-direction: column;
  padding-bottom: 0;
}
[data-slot="content"]:has(.admin-modal-body--fit) > :first-child > div,
[data-slot="content"]:has(.admin-modal-body--fit) > :first-child > div > div {
  display: flex;
  flex: 1;
  min-height: 0;
  flex-direction: column;
}
.admin-modal-body--fit {
  flex: 1;
  min-height: 0;
  max-height: none;
}
[data-slot="content"]:has(.admin-modal-body--fit) > [data-slot="actions"] {
  flex-shrink: 0;
  padding-top: 1rem;
  padding-bottom: max(1rem, env(safe-area-inset-bottom));
}
@media (max-width: 639px) {
  .dialog-scroll-container [data-position]:has(.admin-modal-body--fit) {
    padding: 0;
  }
  [data-slot="content"]:has(.admin-modal-body--fit) {
    height: 100dvh;
    min-height: 0;
    max-height: 100dvh;
    border-radius: 0;
  }
}
</style>

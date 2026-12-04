<script setup lang="ts">
import { Button } from "frappe-ui";
import { useBookingText } from "./bookingLabels";

defineProps<{
  unavailable: string;
  size?: "sm" | "md" | "lg";
}>();
defineEmits<{ create: [] }>();
const { t } = useBookingText();
</script>

<template>
  <Button
    type="button"
    variant="solid"
    :size="size"
    icon-left="lucide-plus"
    aria-haspopup="dialog"
    :label="t('New Booking', 'បង្កើតការកក់')"
    :disabled="!!unavailable"
    :title="unavailable || undefined"
    :aria-description="unavailable || undefined"
    @click="$emit('create')"
  />
</template>

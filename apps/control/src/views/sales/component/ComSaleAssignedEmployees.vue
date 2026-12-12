<template>
  <section
    v-if="employees.length"
    class="mt-3 space-y-2"
    :aria-label="t('saleAssignments.title')"
  >
    <h4 class="m-0 text-xs font-medium text-ink-gray-6">
      {{ t("saleAssignments.title") }}
    </h4>
    <div
      v-for="employee in employees"
      :key="employee.id"
      class="min-w-0 rounded-lg border border-outline-gray-1 bg-surface-gray-1 p-3"
    >
      <div class="flex min-w-0 items-start gap-2">
        <UserRound
          :size="15"
          class="mt-0.5 shrink-0 text-ink-gray-5"
          aria-hidden="true"
        />
        <p class="m-0 min-w-0 break-words text-sm font-medium text-ink-gray-8">
          {{ employee.name }}
        </p>
      </div>
      <dl class="mb-0 mt-2 space-y-2">
        <div
          v-for="commission in employee.commissions"
          :key="commission.type"
          class="flex flex-wrap justify-between gap-x-4 gap-y-1"
        >
          <dt class="min-w-0">
            <span class="block text-xs text-ink-gray-6">{{
              commission.label
            }}</span>
            <span
              class="mt-0.5 flex items-center gap-1 text-xs text-ink-gray-5"
            >
              <Clock3 :size="12" class="shrink-0" aria-hidden="true" />{{
                commission.duration
              }}
            </span>
          </dt>
          <dd
            class="m-0 shrink-0 text-sm font-medium tabular-nums text-ink-gray-8"
          >
            {{ commission.amount }}
          </dd>
        </div>
      </dl>
    </div>
  </section>
</template>
<script setup lang="ts">
import { useI18n } from "vue-i18n";
import { Clock3, UserRound } from "lucide-vue-next";
import type { AssignedSaleEmployee } from "../saleDetail";
defineProps<{ employees: AssignedSaleEmployee[] }>();
const { t } = useI18n();
</script>

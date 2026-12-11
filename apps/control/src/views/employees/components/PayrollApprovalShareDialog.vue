<template>
  <ModalPanel
    :open="true"
    :title="t('payroll.shareApproval')"
    @close="emit('close')"
  >
    <div class="space-y-3">
      <Textarea
        :model-value="message"
        :label="t('payroll.approvalRequest')"
        readonly
        :rows="4"
      />
      <Select
        v-if="ownerOptions.length > 1"
        v-model="email"
        :options="ownerOptions"
        :label="t('payroll.emailRecipient')"
        :placeholder="t('payroll.chooseOwner')"
      />
      <Alert v-if="shareError" theme="red" :title="shareError" role="alert" />
      <div class="flex flex-wrap gap-2">
        <Button
          v-if="canShare"
          variant="solid"
          icon-left="lucide-share-2"
          :label="t('payroll.shareViaApp')"
          @click="share"
        />
        <Button
          variant="outline"
          icon-left="lucide-mail"
          :href="emailLink"
          :label="t('payroll.shareEmail')"
        />
        <Button
          variant="outline"
          icon-left="lucide-send"
          :href="telegramLink"
          target="_blank"
          rel="noopener noreferrer"
          label="Telegram"
        />
        <Button
          variant="outline"
          icon-left="lucide-copy"
          :label="t(copied ? 'payroll.requestCopied' : 'payroll.copyRequest')"
          @click="copy"
        />
      </div>
    </div>
    <template #footer>
      <Button :label="t('common.close')" @click="emit('close')" />
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { Alert, Button, Select, Textarea } from "frappe-ui";
import { computed, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useRouter } from "vue-router";
import {
  payrollEndpoint,
  type PayrollApprovalRecipient,
  type PayrollRun,
} from "../../../../../../shared/employeePayroll";
import ModalPanel from "../../../components/ModalPanel.vue";
import { useAdminStore } from "../../../stores/admin";
import { useAttendanceQuery } from "../composables/useAttendance";
import { payrollPeriod } from "../composables/useEmployeePayroll";

const props = defineProps<{ run: PayrollRun }>();
const emit = defineEmits<{ close: [] }>();
const { t } = useI18n();
const router = useRouter();
const store = useAdminStore();
const { data: recipients } = useAttendanceQuery<{
  owners: PayrollApprovalRecipient[];
}>(
  () =>
    `${payrollEndpoint}/${encodeURIComponent(props.run.id)}/approval-recipients`,
);
const ownerOptions = computed(() =>
  (recipients.value?.owners ?? []).map(({ name, email }) => ({
    label: `${name} (${email})`,
    value: email,
  })),
);
const email = ref("");
const shareError = ref("");
const copied = ref(false);
const canShare = typeof navigator.share === "function";
const url = computed(
  () =>
    new URL(
      router.resolve({
        name: "employeePayroll",
        params: { payrollId: props.run.id },
      }).href,
      window.location.origin,
    ).href,
);
const subject = computed(() =>
  t("payroll.approvalSubject", { business: store.business.name }),
);
const text = computed(() =>
  t("payroll.approvalMessage", {
    business: store.business.name,
    period: [props.run.branchName, payrollPeriod(props.run)]
      .filter(Boolean)
      .join(" · "),
  }),
);
const message = computed(() => `${text.value}\n\n${url.value}`);
const emailLink = computed(() => {
  const recipient =
    ownerOptions.value.length === 1 ? ownerOptions.value[0].value : email.value;
  const address = encodeURIComponent(recipient).replace("%40", "@");
  return `mailto:${address}?subject=${encodeURIComponent(subject.value)}&body=${encodeURIComponent(message.value)}`;
});
const telegramLink = computed(
  () =>
    `https://t.me/share/url?${new URLSearchParams({ url: url.value, text: text.value })}`,
);

async function share() {
  shareError.value = "";
  try {
    await navigator.share({
      title: subject.value,
      text: text.value,
      url: url.value,
    });
  } catch (error) {
    if (!(error instanceof DOMException && error.name === "AbortError"))
      shareError.value = t("payroll.approvalShareFailed");
  }
}

async function copy() {
  shareError.value = "";
  try {
    await navigator.clipboard.writeText(message.value);
    copied.value = true;
  } catch {
    shareError.value = t("payroll.approvalCopyFailed");
  }
}
</script>

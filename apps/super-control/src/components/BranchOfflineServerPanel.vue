<template>
  <section :aria-label="`Offline server for ${branchName}`">
    <header class="flex justify-end">
      <button
        class="btn-soft"
        type="button"
        :disabled="loading || resetting"
        @click="load"
      >
        Refresh assignment
      </button>
    </header>
    <p class="text-sm text-black/55">
      Release a lost or replaced POS register so the branch can use a
      replacement.
    </p>
    <p v-if="loading" role="status">Loading offline server assignment…</p>
    <template v-else-if="preview">
      <p
        v-if="!preview.authority"
        class="rounded-2xl bg-emerald-50 p-4 text-sm font-bold text-emerald-800"
      >
        No offline server is assigned to this branch.
      </p>
      <template v-else>
        <dl class="grid gap-3 rounded-2xl bg-canvas p-4 text-sm sm:grid-cols-2">
          <div>
            <dt class="label">Assigned device</dt>
            <dd class="m-0 break-all">{{ deviceName }}</dd>
          </div>
          <div>
            <dt class="label">Device ID</dt>
            <dd class="m-0 break-all font-mono text-xs">
              {{ preview.authority.deviceId }}
            </dd>
          </div>
          <div>
            <dt class="label">Assigned at</dt>
            <dd class="m-0">
              {{ formatTimestamp(preview.authority.enrolledAt) }}
            </dd>
          </div>
          <div>
            <dt class="label">Last synced sequence</dt>
            <dd class="m-0">{{ preview.authority.lastSequence }}</dd>
          </div>
        </dl>
        <p class="text-sm text-black/60">
          {{ preview.credentials.length }} active device credential(s) will be
          revoked across this branch’s POS profiles.
        </p>
        <ul
          v-if="preview.credentials.length"
          class="list-inside p-0 text-sm text-black/60"
        >
          <li v-for="device in preview.credentials" :key="device.id">
            {{ device.deviceName }} · {{ device.profileName }}
          </li>
        </ul>
        <p
          v-if="preview.authority.publicKey === null"
          class="text-sm text-amber-800"
        >
          This older assignment has no saved device key. All active credentials
          with this device ID in this branch will be revoked.
        </p>
        <div class="grid grid-cols-1 gap-2 text-sm sm:grid-cols-3">
          <p class="m-0 rounded-xl border border-black/10 p-3">
            <strong>{{ preview.activity.workingDays }}</strong> open working
            days
          </p>
          <p class="m-0 rounded-xl border border-black/10 p-3">
            <strong>{{ preview.activity.cashierShifts }}</strong> open cashier
            shifts
          </p>
          <p class="m-0 rounded-xl border border-black/10 p-3">
            <strong>{{ preview.activity.unpaidBills }}</strong> unpaid bills
          </p>
        </div>
        <div
          class="my-4 rounded-2xl border border-amber-200 bg-amber-50 p-4 text-sm text-amber-950"
        >
          <p class="m-0 font-bold">
            Cloud sales and operating records are preserved.
          </p>
          <p class="mb-0">
            This clears the selected branch’s server assignment and revokes the
            assigned register’s credentials. Sales and other changes stored only
            on the lost device cannot be recovered by this reset. Use a device
            backup to recover them.
          </p>
          <p v-if="hasActivity" class="mb-0 font-bold">
            Open working days, shifts, and unpaid bills must be resolved before
            the replacement can set up a new offline server. This reset does not
            close or delete them.
          </p>
        </div>
        <form class="grid gap-4" @submit.prevent="reset">
          <fieldset class="m-0 grid gap-4 border-0 p-0" :disabled="resetting">
            <button
              class="btn-soft justify-self-start"
              type="button"
              @click="downloadBackup"
            >
              Download assignment backup (JSON)
            </button>
            <label class="flex items-start gap-2 text-sm"
              ><input
                v-model="backupSaved"
                class="mt-1"
                type="checkbox"
                :disabled="!downloaded"
              />I saved the assignment backup.</label
            >
            <label class="flex items-start gap-2 text-sm"
              ><input
                v-model="acknowledgeUnsyncedData"
                class="mt-1"
                type="checkbox"
              />I understand that unsynced data on the lost device needs a
              device backup to recover.</label
            >
            <label v-if="hasActivity" class="flex items-start gap-2 text-sm"
              ><input
                v-model="acknowledgeOpenActivity"
                class="mt-1"
                type="checkbox"
              />I will resolve the open branch activity before setting up the
              replacement server.</label
            >
            <label
              ><span class="label">Reason for reset</span
              ><textarea
                v-model="reason"
                class="input"
                maxlength="500"
                required
                placeholder="For example, the offline server device was lost or replaced"
              />
            </label>
            <label
              ><span class="label"
                >Type branch name to confirm: {{ preview.branchName }}</span
              ><input
                v-model="confirmation"
                class="input"
                autocomplete="off"
                required
            /></label>
            <p v-if="expired" class="m-0 text-sm text-red-700">
              This preview expired. Refresh the assignment and download a new
              backup.
            </p>
            <button
              class="btn-primary justify-self-start !bg-red-600"
              type="submit"
              :disabled="!canReset"
            >
              {{ resetting ? "Resetting…" : "Reset offline server assignment" }}
            </button>
          </fieldset>
        </form>
      </template>
      <p
        v-if="!preview.authority && hasActivity"
        class="rounded-2xl bg-amber-50 p-4 text-sm font-bold text-amber-900"
      >
        This branch still has {{ preview.activity.workingDays }} open working
        day(s), {{ preview.activity.cashierShifts }} open shift(s), and
        {{ preview.activity.unpaidBills }} unpaid bill(s). Resolve these before
        setting up the replacement offline server.
      </p>
      <p v-if="!preview.authority" class="text-sm text-black/60">
        On the replacement POS, sign in as the owner and select this branch.
        Resolve any open branch activity, then use Settings → Store devices →
        Set up offline server and pair the other devices again.
      </p>
    </template>
    <p v-if="error" role="alert" class="text-sm font-bold text-red-700">
      {{ error }}
    </p>
    <p v-if="notice" role="status" class="text-sm font-bold text-emerald-700">
      {{ notice }}
    </p>
  </section>
</template>
<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from "vue";
import { api } from "../api";
import type {
  OfflineServerPreview,
  OfflineServerResetResult,
} from "../../../../shared/posOfflineRecovery";
const emit = defineEmits<{ "busy-change": [busy: boolean] }>();
const props = defineProps<{
  businessId: string;
  branchId: string;
  branchName: string;
}>();
const preview = ref<OfflineServerPreview | null>(null),
  loading = ref(false),
  resetting = ref(false),
  error = ref(""),
  notice = ref("");
const confirmation = ref(""),
  reason = ref(""),
  downloaded = ref(false),
  backupSaved = ref(false),
  acknowledgeUnsyncedData = ref(false),
  acknowledgeOpenActivity = ref(false);
const path = `/api/super/businesses/${props.businessId}/branches/${props.branchId}/offline-server`;
const hasActivity = computed(
  () =>
    preview.value && Object.values(preview.value.activity).some((n) => n > 0),
);
const clock = ref(Date.now());
const clockTimer = setInterval(() => {
  clock.value = Date.now();
}, 1000);
onUnmounted(() => clearInterval(clockTimer));
const expired = computed(
  () => !preview.value || clock.value >= preview.value.expiresAt,
);
const deviceName = computed(
  () =>
    preview.value?.credentials[0]?.deviceName ||
    preview.value?.authority?.deviceId,
);
const canReset = computed(
  () =>
    preview.value?.token &&
    !expired.value &&
    !resetting.value &&
    downloaded.value &&
    backupSaved.value &&
    acknowledgeUnsyncedData.value &&
    (!hasActivity.value || acknowledgeOpenActivity.value) &&
    reason.value.trim() &&
    confirmation.value === preview.value.branchName,
);
function formatTimestamp(value: string) {
  const date = new Date(value);
  return Number.isNaN(date.getTime())
    ? "—"
    : date.toLocaleString("en-GB", {
        day: "2-digit",
        month: "2-digit",
        year: "numeric",
        hour: "2-digit",
        minute: "2-digit",
      });
}
function clearConfirmation() {
  confirmation.value = "";
  downloaded.value = false;
  backupSaved.value = false;
  acknowledgeUnsyncedData.value = false;
  acknowledgeOpenActivity.value = false;
}
async function load() {
  notice.value = "";
  loading.value = true;
  error.value = "";
  clearConfirmation();
  try {
    preview.value = await api<OfflineServerPreview>(path);
  } catch (e) {
    preview.value = null;
    error.value = e instanceof Error ? e.message : String(e);
  } finally {
    loading.value = false;
  }
}
function downloadBackup() {
  const data = preview.value;
  if (!data?.authority) return;
  const body = {
    format: "emenu-offline-server-assignment-v1",
    createdAt: new Date().toISOString(),
    businessId: data.businessId,
    businessName: data.businessName,
    branchId: data.branchId,
    branchName: data.branchName,
    authority: data.authority,
    credentials: data.credentials,
    activity: data.activity,
  };
  const url = URL.createObjectURL(
    new Blob([JSON.stringify(body, null, 2)], { type: "application/json" }),
  );
  const link = document.createElement("a");
  link.href = url;
  link.download = `offline-server-${data.businessId}-${data.branchId}.json`;
  document.body.appendChild(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
  downloaded.value = true;
}
async function reset() {
  if (!canReset.value || !preview.value) return;
  resetting.value = true;
  error.value = "";
  notice.value = "";
  try {
    const result = await api<OfflineServerResetResult>(path + "/reset", {
      method: "POST",
      body: JSON.stringify({
        token: preview.value.token,
        confirmation: confirmation.value,
        reason: reason.value,
        backupSaved: backupSaved.value,
        acknowledgeUnsyncedData: acknowledgeUnsyncedData.value,
        acknowledgeOpenActivity: acknowledgeOpenActivity.value,
      }),
    });
    await load();
    notice.value = `Offline server assignment cleared. ${result.revokedCredentials} device credential(s) revoked. Cloud sales, working days, and shifts are preserved.`;
  } catch (e) {
    error.value = e instanceof Error ? e.message : String(e);
    if (preview.value) preview.value.token = null;
    clearConfirmation();
  } finally {
    resetting.value = false;
  }
}
onMounted(load);
watch(resetting, (value) => emit("busy-change", value), { flush: "sync" });
</script>

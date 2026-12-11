<template>
  <PageHeader :title="t('nav.users')">
    <PageCreateActions
      :actions="[{ label: t('staff.add'), icon: 'lucide-user-plus', disabled: store.isReadOnly || loading || atCapacity, help: atCapacity ? t('staff.limitReached') : undefined, onClick: () => edit() }]"
    />
  </PageHeader>

  <section class="card overflow-hidden" :aria-busy="loading">
    <LoadingText v-if="loading" :text="t('common.loading')" class="p-6" />
    <Alert v-else-if="error" theme="red" :title="error" class="m-4"
      :primary-action="{ label: t('common.tryAgain'), onClick: load }" />
    <div v-else>
      <div class="border-b border-outline-gray-1 px-5 py-4">
        <p class="m-0 text-base-semibold">{{ capacity.limit === null
          ? t('staff.unlimitedUsers', { count: capacity.current })
          : t('staff.userCapacity', { count: capacity.current, limit: capacity.limit }) }}</p>
        <p class="mb-0 mt-1 text-sm text-ink-gray-5">{{ t('staff.ownerCounts') }}</p>
        <Alert v-if="atCapacity" theme="amber" class="mt-3" :title="t('staff.limitReached')" />
      </div>
      <div class="overflow-x-auto">
      <ResponsiveListView :columns="columns" :rows="users" row-key="id"
        :options="{ selectable: false, rowHeight: 76, getRowRoute: () => null }" class="!w-full !min-w-[880px] p-2">
        <template #cell="{ column, row }">
          <div v-if="column.key === 'name'" class="min-w-0">
            <p class="truncate font-semibold">{{ row.name }}</p>
            <p class="truncate text-sm text-ink-gray-5">{{ row.email }}</p>
          </div>
          <Badge v-else-if="column.key === 'role'" :label="t('staff.roles.' + row.role)"
            :theme="row.role === 'owner' ? 'green' : 'gray'" />
          <span v-else-if="column.key === 'permissions'" class="text-sm text-ink-gray-6">
            {{ t('staff.allowedCount', { count: permissionCount(row), total: userPermissionKeys.length }) }}
          </span>
          <div v-else class="flex w-full items-center justify-end gap-2 whitespace-nowrap p-1" data-user-actions>
            <span v-if="row.role === 'owner'" class="text-sm text-ink-gray-5">{{ t("staff.accountOwner") }}</span>
            <template v-else>
              <Button variant="outline" size="md" icon-left="lucide-pencil" class="shrink-0" :disabled="store.isReadOnly || row.memberships > 1" @click.stop="edit(row)">{{ t("common.edit") }}</Button>
              <Button variant="ghost" theme="red" size="md" icon-left="lucide-user-minus" class="shrink-0" :disabled="store.isReadOnly" @click.stop="removeTarget = row">{{ t("staff.remove") }}</Button>
            </template>
          </div>
        </template>
      </ResponsiveListView>
      </div>
    </div>
  </section>

  <ModalPanel :open="Boolean(draft)" :title="t(draft?.id ? 'staff.edit' : 'staff.add')"
    size="large" :close-on-backdrop="!saving" @close="close">
    <form v-if="draft" id="staff-user-form" class="grid items-start gap-6 lg:grid-cols-[minmax(0,0.9fr)_minmax(0,1.4fr)]" @submit.prevent="save">
      <div class="min-w-0 space-y-5">
        <section class="space-y-4" aria-labelledby="staff-account-heading">
          <h3 id="staff-account-heading" class="m-0 flex items-center gap-2 text-base-semibold text-ink-gray-9">
            <Icon name="lucide-user-round" class="size-4 text-ink-gray-5" />
            {{ t("staff.accountDetails") }}
          </h3>
          <TextInput v-model="draft.name" :label="t('staff.name')" size="lg" variant="outline" maxlength="120" required :disabled="saving" />
          <TextInput v-model="draft.email" :label="t('staff.email')" type="email" size="lg" variant="outline" maxlength="254" required :disabled="saving || Boolean(draft.id)" />
          <TextInput v-model="password" :label="t(draft.id ? 'staff.newPassword' : 'staff.password')" type="password"
            size="lg" variant="outline" minlength="8" maxlength="128" :required="!draft.id"
            :description="draft.id ? t('staff.passwordHelp') : undefined" :disabled="saving" autocomplete="new-password" />
          <TextInput v-model="draft.username" :label="t('staff.username')" size="lg" variant="outline" maxlength="40"
            :description="t('staff.usernameHelp')" :disabled="saving" />
          <Select v-model="draft.role" :label="t('staff.role')" :options="roleOptions" size="lg" variant="outline" :disabled="saving" />
        </section>
        <section v-if="branches.length > 1" class="rounded-xl border border-outline-gray-1 bg-surface-gray-1 p-4" aria-labelledby="staff-branches-heading">
          <h3 id="staff-branches-heading" class="m-0 mb-2 flex items-center gap-2 text-base-semibold">
            <Icon name="lucide-store" class="size-4 text-ink-gray-5" />{{ t('branchAccess.title') }}
          </h3>
          <p class="mb-3 mt-0 text-sm text-ink-gray-5">{{ t('branchAccess.help') }}</p>
          <fieldset :disabled="saving" class="max-h-48 space-y-3 overflow-y-auto" :aria-label="t('branchAccess.title')">
            <Checkbox v-for="branch in branches" :key="branch.id" class="!flex w-full" :label="branch.name"
              :description="branch.is_active ? undefined : t('branchAccess.inactive')"
              :model-value="draft.branch_ids.includes(branch.id)" @update:model-value="toggleBranch(branch.id, $event === true)" />
          </fieldset>
          <Alert v-if="!hasActiveBranch" theme="amber" :title="t('branchAccess.required')" class="mt-3" />
        </section>
        <section class="rounded-xl border border-outline-gray-1 bg-surface-gray-1 p-4" aria-labelledby="staff-profiles-heading">
          <h3 id="staff-profiles-heading" class="mb-3 mt-0 flex items-center gap-2 text-base-semibold">
            <Icon name="lucide-monitor" class="size-4 text-ink-gray-5" />
            {{ t("staff.profiles") }}
          </h3>
          <fieldset v-if="draft.role === 'editor'" class="max-h-48 space-y-3 overflow-y-auto" :disabled="saving" :aria-label="t('staff.profiles')">
            <p v-if="!profiles.length" class="m-0 text-sm text-ink-gray-5">{{ t("staff.noProfiles") }}</p>
            <Checkbox class="!flex w-full" v-for="profile in eligibleProfiles" :key="profile.id" :label="profile.name" :description="profile.branch"
              :model-value="draft.profile_ids.includes(profile.id)" @update:model-value="toggleProfile(profile.id, $event === true)" />
          </fieldset>
          <p v-else class="m-0 text-sm text-ink-gray-5">{{ t("staff.managerProfiles") }}</p>
        </section>
      </div>
      <section class="min-w-0 space-y-4" aria-labelledby="staff-permissions-heading" data-permission-panel>
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h3 id="staff-permissions-heading" class="m-0 flex items-center gap-2 text-base-semibold text-ink-gray-9">
            <Icon name="lucide-shield-check" class="size-4 text-ink-gray-5" />
            {{ t("staff.permissions") }}
          </h3>
          <Badge :label="t('staff.allowedCount', { count: permissionCount(draft), total: userPermissionKeys.length })" theme="gray" />
        </div>
        <div class="grid gap-4 sm:grid-cols-2">
          <fieldset v-for="group in permissionGroups.filter(({ id }) => id !== 'payroll' || draft?.role === 'manager')" :key="group.id" :disabled="saving"
            class="min-w-0 rounded-xl border border-outline-gray-1 p-4" :aria-labelledby="'staff-permission-' + group.id">
            <div class="mb-4 flex flex-wrap items-center gap-2">
              <span :id="'staff-permission-' + group.id" class="flex min-w-0 flex-1 items-center gap-2 text-base-semibold text-ink-gray-9">
                <Icon :name="group.icon" class="size-4 shrink-0 text-ink-gray-5" />
                {{ t("staff.groups." + group.id) }}
              </span>
              <Button type="button" size="sm" variant="ghost" class="ml-auto shrink-0"
                :disabled="saving || store.isReadOnly"
                :aria-label="t(groupSelected(group.keys) ? 'staff.unselectAllSection' : 'staff.selectAllSection', { section: t('staff.groups.' + group.id) })"
                @click="togglePermissionGroup(group.keys)">
                {{ t(groupSelected(group.keys) ? 'staff.unselectAll' : 'staff.selectAll') }}
              </Button>
            </div>
            <div class="space-y-3">
              <Checkbox v-for="key in group.keys" :key="key" v-model="draft.permissions[key]"
                class="!flex w-full" :label="t('staff.actions.' + key)" :data-permission="key"
                :description="group.id === 'corrections' ? t('staff.descriptions.' + key) : undefined" />
            </div>
          </fieldset>
        </div>
      </section>
      <Alert v-if="saveError" theme="red" :title="saveError" class="lg:col-span-2" />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" :disabled="saving" @click="close">{{ t("common.cancel") }}</Button>
        <Button variant="solid" type="submit" form="staff-user-form" :loading="saving" :disabled="store.isReadOnly || (!draft?.id && atCapacity)">{{ t("common.save") }}</Button>
      </div>
    </template>
  </ModalPanel>
  <ConfirmDialog :open="Boolean(removeTarget)" :title="t('staff.removeTitle')"
    :message="t('staff.removeMessage', { name: removeTarget?.name })" :confirm-label="t('staff.remove')"
    :busy="removing" :error="removeError" @close="removeTarget = null" @confirm="remove" />
</template>

<script setup lang="ts">
import { useWorkspacePageActions } from "../composables/useWorkspacePageActions";
import { Alert, Badge, Button, Checkbox, Icon, LoadingText, Select, TextInput } from "frappe-ui";
import ResponsiveListView from "../components/ResponsiveListView.vue";
import { computed, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { userPermissionKeys, type UserPermission, type UserPermissions } from "../../../../shared/userPermissions";
import { AUTH_VERSION, createPasswordProof } from "../utils/passwordProof";
import { ControlRequestError, useAdminStore } from "../stores/admin";
import { useUserBranchAccess } from "../composables/useUserBranchAccess";
import PageHeader from "../components/PageHeader.vue";
import PageCreateActions from "../components/PageCreateActions.vue";
import ModalPanel from "../components/ModalPanel.vue";
import ConfirmDialog from "../components/ConfirmDialog.vue";

type Staff = {
  id: string; name: string; email: string; username: string | null;
  role: "owner" | "manager" | "editor"; permissions: UserPermissions; profile_ids: string[]; memberships: number; branch_ids?: string[];
};
type Draft = Omit<Staff, "memberships" | "role" | "username"> & { role: "manager" | "editor"; username: string; branch_ids: string[] };
const { t, locale } = useI18n();
const store = useAdminStore();
const users = ref<Staff[]>([]);
const profiles = ref<{ id: string; name: string; branch: string; branch_id?: string }[]>([]);
const loading = ref(true);
const capacity = ref<{ current: number; limit: number | null }>({ current: 0, limit: null });
const atCapacity = computed(() => capacity.value.limit !== null && capacity.value.current >= capacity.value.limit);
const error = ref("");
const draft = ref<Draft | null>(null);
const { branches, eligibleProfiles, hasActiveBranch, initialBranchIds, toggleBranch } = useUserBranchAccess(draft, profiles);
const password = ref("");
const saving = ref(false);
const saveError = ref("");
const removeTarget = ref<Staff | null>(null);
const removing = ref(false);
const removeError = ref("");
const roleOptions = computed(() => ["editor","manager"].map(value => ({ value, label: t("staff.roles." + value) })));
const permissionGroups: { id: string; icon: string; keys: UserPermission[] }[] = [
  { id: "operations", icon: "lucide-calendar-clock", keys: [
    "allow_start_working_day", "allow_close_working_day", "allow_start_cashier_shift", "allow_close_cashier_shift",
  ] },
  { id: "items", icon: "lucide-package", keys: [
    "allow_change_product_price", "allow_change_tax_rule", "allow_change_currency_exchange_rate", "allow_free_item", "allow_discount_on_item",
  ] },
  { id: "payments", icon: "lucide-receipt", keys: [
    "allow_discount_on_bill", "allow_process_payment", "allow_accept_payment", "allow_cancel_print_bill",
  ] },
  { id: "corrections", icon: "lucide-file-pen-line", keys: ["allow_void_bill", "allow_void_closed_bill", "allow_edit_closed_bill"] },
  { id: "payroll", icon: "lucide-banknote", keys: ["allow_prepare_payroll"] },
];
const columns = computed(() => [
  { key: "name", label: t("staff.name"), width: "minmax(240px,2fr)" },
  { key: "role", label: t("staff.role"), width: "120px" },
  { key: "permissions", label: t("staff.permissions"), width: "minmax(130px,1fr)" },
  { key: "actions", label: "", width: "280px", align: "end" },
]);
function message(cause: unknown) {
  if (cause instanceof ControlRequestError && cause.serverCode === "PLAN_USER_LIMIT") return t("staff.limitReached");
  return cause instanceof ControlRequestError && cause.serverMessage && locale.value === "en"
    ? cause.serverMessage : cause instanceof Error ? cause.message : t("selling.saveFailed");
}
async function load() {
  loading.value = true;
  error.value = "";
  try {
    const [members, choices] = await Promise.all([store.request("/api/admin/users"), store.request("/api/admin/users/options")]);
    users.value = members.users.filter((user: Staff) => user.role !== "owner");
    capacity.value = members.capacity ?? { current: members.users.length, limit: null };
    profiles.value = choices.profiles;
    branches.value = choices.branches || [];
  } catch (cause) { error.value = message(cause); }
  finally { loading.value = false; }
}
function permissionCount(user: Pick<Staff, "permissions">) { return userPermissionKeys.filter(key => user.permissions[key]).length; }
function groupSelected(keys: UserPermission[]) {
  return Boolean(draft.value && keys.every(key => draft.value!.permissions[key]));
}
function togglePermissionGroup(keys: UserPermission[]) {
  if (!draft.value || saving.value || store.isReadOnly) return;
  const selected = !groupSelected(keys);
  for (const key of keys) draft.value.permissions[key] = selected;
}
function edit(user?: Staff) {
  if (store.isReadOnly || (!user && atCapacity.value)) return;
  draft.value = user ? {
    id: user.id, name: user.name, email: user.email, role: user.role === "manager" ? "manager" : "editor",
    username: user.username ?? "", permissions: { ...user.permissions }, profile_ids: [...user.profile_ids],
    branch_ids: initialBranchIds(user.branch_ids),
  } : {
    id: "", name: "", email: "", username: "", role: "editor", profile_ids: [],
    branch_ids: initialBranchIds(),
    permissions: Object.fromEntries(userPermissionKeys.map(key => [key, false])) as UserPermissions,
  };
  password.value = "";
  saveError.value = "";
}
function toggleProfile(id: string, enabled: boolean) {
  if (!draft.value) return;
  draft.value.profile_ids = enabled ? [...draft.value.profile_ids, id] : draft.value.profile_ids.filter(value => value !== id);
}
function close() { if (!saving.value) draft.value = null; }
async function save() {
  if (!draft.value || saving.value || store.isReadOnly) return;
  if (!draft.value.id && atCapacity.value) { saveError.value = t("staff.limitReached"); return; }
  if (!hasActiveBranch.value) {
    saveError.value = t('branchAccess.required'); return;
  }
  saving.value = true;
  saveError.value = "";
  try {
    const { id, ...data } = draft.value;
    const body = { ...data, email: data.email.trim().toLowerCase(), ...(password.value ? {
      passwordProof: await createPasswordProof(data.email, password.value), authVersion: AUTH_VERSION,
    } : {}) };
    await store.request(id ? "/api/admin/users/" + encodeURIComponent(id) : "/api/admin/users",
      { method: id ? "PATCH" : "POST", body: JSON.stringify(body) });
    draft.value = null;
    password.value = "";
    await load();
  } catch (cause) {
    saveError.value = message(cause);
    if (cause instanceof ControlRequestError && cause.serverCode === "PLAN_USER_LIMIT") {
      const latest = await store.request("/api/admin/users").catch(() => null);
      if (latest?.capacity) capacity.value = latest.capacity;
    }
  }
  finally { saving.value = false; }
}
async function remove() {
  if (!removeTarget.value || removing.value || store.isReadOnly) return;
  removing.value = true;
  removeError.value = "";
  try {
    await store.request("/api/admin/users/" + encodeURIComponent(removeTarget.value.id), { method: "DELETE" });
    removeTarget.value = null;
    await load();
  } catch (cause) { removeError.value = message(cause); }
  finally { removing.value = false; }
}
onMounted(load);
useWorkspacePageActions("users", { "new-user": () => { if (atCapacity.value) return false; edit(); } }, () => !loading.value);
</script>

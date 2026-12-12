<template>
  <ModalPanel
    :open="true"
    :title="t(currentProfile ? 'selling.editProfile' : 'selling.newProfile')"
    size="large"
    :close-on-backdrop="!saving"
    @close="close"
  >
    <form id="pos-profile-form" class="space-y-5" novalidate @submit.prevent="save">
      <fieldset class="min-w-0" :disabled="saving || store.isReadOnly">
        <SettingsTabs
          v-model="profileTab"
          :tabs="profileTabs"
          :label="t('nav.posProfiles')"
        >
          <TabPanel
            as="section"
            :force-mount="true"
            value="general"
            data-profile-tab="general"
            class="space-y-4 data-[state=inactive]:hidden"
          >
            <div class="grid gap-4 sm:grid-cols-2">
              <label>
                <span class="label">{{ t("selling.name") }}</span>
                <TextInput size="lg" variant="outline" v-model.trim="name" required maxlength="120" />
              </label>
              <label>
                <span class="label">{{ t("menus.branch") }}</span>
                <TextInput size="lg" variant="outline" v-if="currentProfile"
                  :model-value="currentProfile.branch_name"

                  readonly
                />
                <Select
                  size="lg"
                  variant="outline"
                  v-else
                  v-model="branchId"
                  required
                  @update:model-value="tableGroupIds = []"
                  :options="[...options.branches.map(branch => ({ label: branch.name, value: branch.id }))]"
                />
              </label>
            </div>
            <div class="flex flex-wrap gap-4 text-sm font-semibold">
              <label class="flex items-center gap-2"
                ><Checkbox v-model="active" type="checkbox" />{{
                  t("selling.active")
                }}</label
              >
              <label class="flex items-center gap-2"
                ><Checkbox v-model="config.working_day_enabled" type="checkbox" />{{
                  t("selling.workingDay")
                }}</label
              >
              <label v-if="config.working_day_enabled" class="flex items-center gap-2">
                <Checkbox v-model="config.allow_close_working_day" />{{ t("documentSeries.allowCloseDay") }}
              </label>
              <label class="flex items-center gap-2">
                <Checkbox v-model="config.accept_online_order"
                  :aria-label="t('selling.acceptOnlineOrder')" />
                {{ t("selling.acceptOnlineOrder") }}
              </label>
              <label class="flex items-center gap-2">
                <Checkbox v-model="config.show_cash_float_closing_amount"
                  :aria-label="t('selling.showCashFloatClosingAmount')" />
                {{ t("selling.showCashFloatClosingAmount") }}
              </label>
            </div>

            <PosProfileWorkingDayLimits v-if="config.working_day_enabled" v-model="config" />
            <Alert v-if="quotaReached" theme="amber" :title="t('selling.profileQuotaReached')" />
            <div class="grid items-start gap-4 sm:grid-cols-2">
              <label class="block">
                <span class="label">{{ t("selling.defaultCustomer") }}</span>
                <Select
                  size="lg"
                  variant="outline"
                  v-model="config.default_customer_id"
                  :options="[
                    { label: t('selling.walkIn'), value: walkInId },
                    ...options.customers.map(customer => ({ label: customer.name, value: customer.id })),
                  ]"
                />
              </label>
              <label class="block">
                <span class="label">{{ t("selling.defaultPriceRule") }}</span>
                <Select v-model="defaultPriceList" size="lg" variant="outline"
                  :aria-label="t('selling.defaultPriceRule')" :options="priceListChoices" />
                <p class="mb-0 mt-2 text-sm text-ink-gray-5">{{ t(defaultPriceList ? "selling.defaultPriceRuleHelp" : "selling.businessPricingHelp") }}</p>
              </label>
            </div>

            <fieldset class="space-y-4 rounded-xl border border-outline-gray-2 p-4">
              <legend class="px-1 text-sm font-semibold">{{ t("saleTypes.allowed") }}</legend>
              <Checkbox v-model="allSaleTypes" :label="t('saleTypes.allEnabled')" :aria-label="t('saleTypes.allEnabled')" />
              <p class="m-0 text-sm text-ink-gray-5">{{ t("saleTypes.allowedHelp") }}</p>
              <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-4">
                <Checkbox v-for="type in enabledSaleTypes" :key="type.code" :model-value="isSaleTypeAllowed(type.code)"
                  :label="type.name" :aria-label="t('saleTypes.allowFor',{name:type.name})"
                  @update:model-value="toggleSaleType(type.code,Boolean($event))" />
              </div>
              <p v-if="!saleTypeChoices.length" role="alert" class="m-0 text-sm text-red-600">{{ t("saleTypes.chooseAllowed") }}</p>
              <label class="block sm:max-w-md">
                <span class="label">{{ t("saleTypes.default") }}</span>
                <Select v-model="config.default_sale_type" size="lg" variant="outline" required
                  :aria-label="t('saleTypes.default')" :options="saleTypeChoices" />
                <p class="mb-0 mt-2 text-sm text-ink-gray-5">{{ t("saleTypes.profileHelp") }}</p>
              </label>
              <label class="block sm:max-w-md">
                <span class="label">{{ t('deliveryCompanies.default') }}</span>
                <Select v-model="defaultDeliveryCompany" size="lg" variant="outline"
                  :aria-label="t('deliveryCompanies.default')" :options="deliveryCompanyChoices" />
                <p class="mb-0 mt-2 text-sm text-ink-gray-5">{{ t('deliveryCompanies.defaultHelp') }}</p>
              </label>
            </fieldset>

            <fieldset v-if="config.table_mode !== 'disabled'" class="space-y-3 rounded-xl border border-outline-gray-2 p-4">
              <legend class="px-1 text-sm font-semibold">{{ t("selling.tablePlanSettings") }}</legend>
              <label class="flex items-center gap-2 text-sm">
                <Checkbox v-model="config.prompt_guest_cover" />
                {{ t("selling.promptGuestCover") }}
              </label>
              <div class="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">
                <ColorField
                  v-for="status in posTableStatuses"
                  :key="status"
                  v-model="tableStatusColors[status]"
                  :label="t(`selling.tableStatuses.${status}`)"
                />
              </div>
              <Button
                variant="ghost"
                :label="t('selling.resetTableColors')"
                @click="Object.assign(tableStatusColors, posTableStatusColors)"
              />
            </fieldset>
          </TabPanel>

          <TabPanel as="section" :force-mount="true" value="series" data-profile-tab="series" class="space-y-5 data-[state=inactive]:hidden">
            <p class="text-sm text-ink-gray-6">{{ t("documentSeries.profileHelp") }}</p>
            <div class="grid gap-5 sm:grid-cols-2">
              <label><span class="label">{{ t("documentSeries.tables.working_days") }}</span>
                <Select v-model="config.working_day_series_id" size="lg" variant="outline" :required="config.working_day_enabled" :aria-label="t('documentSeries.tables.working_days')" :options="seriesChoices('working_days')" />
              </label>
              <label><span class="label">{{ t("documentSeries.tables.cashier_shifts") }}</span>
                <Select v-model="config.cashier_shift_series_id" size="lg" variant="outline" :required="requiresShiftSeries" :aria-label="t('documentSeries.tables.cashier_shifts')" :options="seriesChoices('cashier_shifts')" />
              </label>
              <label><span class="label">{{ t("documentSeries.tables.sales") }}</span>
                <Select v-model="config.sale_series_id" size="lg" variant="outline" required :aria-label="t('documentSeries.tables.sales')" :options="seriesChoices('sales')" />
              </label>
              <Select v-model="config.sale_document_number_on" size="lg" variant="outline" :label="t('documentSeries.generateOn')" :options="[{value:'print_bill',label:t('documentSeries.onPrint')},{value:'close_order',label:t('documentSeries.onClose')}]" />
            </div>
            <p class="text-sm text-ink-gray-5">{{ t("documentSeries.requiredHelp") }}</p>
            <p class="text-sm text-ink-gray-5">{{ t("documentSeries.printHelp") }}</p>
          </TabPanel>

          <TabPanel as="section" :force-mount="true" value="users" data-profile-tab="users"
            class="space-y-4 data-[state=inactive]:hidden">
            <div class="flex flex-wrap items-start justify-between gap-2">
              <div>
                <h3 class="text-base font-semibold">{{ t("selling.profileUsers.title") }}</h3>
                <p class="mt-1 text-sm text-ink-gray-6">{{ t("selling.profileUsers.help") }}</p>
              </div>
              <span class="text-sm text-ink-gray-6">{{ t("selling.profileUsers.selected", { count: selectedStaffCount }) }}</span>
            </div>
            <LoadingText v-if="usersLoading" :text="t('common.loading')" role="status" />
            <Alert v-else-if="usersError" theme="red" :title="usersError"
              :primary-action="{ label: t('common.tryAgain'), onClick: loadProfileUsers }" />
            <template v-else>
              <TextInput v-model="userSearch" size="lg" variant="outline" type="search"
                :aria-label="t('selling.profileUsers.search')" :placeholder="t('selling.profileUsers.search')" />
              <p v-if="!matchingUsers.length" class="text-sm text-ink-gray-6">{{ t("selling.profileUsers.noMatches") }}</p>
              <div v-else class="grid max-h-80 gap-3 overflow-y-auto sm:grid-cols-2">
                <Checkbox v-for="user in matchingUsers" :key="user.id" class="!flex rounded-lg border border-outline-gray-2 p-3"
                  :label="user.name" :description="userDescription(user)"
                  :model-value="user.role !== 'editor' || selectedUserIds.includes(user.id)"
                  :disabled="saving || user.role !== 'editor'"
                  @update:model-value="toggleUser(user, $event === true)" />
              </div>
              <p class="text-sm text-ink-gray-6">{{ t("selling.profileUsers.automaticAccess") }}</p>
            </template>
          </TabPanel>

          <TabPanel
            as="section"
            :force-mount="true"
            value="catalog"
            data-profile-tab="catalog"
            class="space-y-4 data-[state=inactive]:hidden"
          >
            <label class="block sm:max-w-md">
              <span class="label">{{ t("selling.catalogMode") }}</span>
              <Select
                size="lg"
                variant="outline"
                v-model="config.catalog_mode"
                @update:model-value="selectCatalogNodes([])"
                :options="[
                  { label: t('selling.categories'), value: 'category' },
                  { label: t('nav.menus'), value: 'menu' },
                ]"
              />
            </label>
            <PosCatalogPicker
              v-if="catalogChoices.length || selectedIds.length"
              :key="config.catalog_mode"
              :model-value="selectedIds"
              :items="catalogChoices"
              :flat="config.catalog_mode === 'menu'"
              @update:model-value="selectCatalogNodes"
            />
            <label v-if="config.catalog_mode === 'menu'" class="block sm:max-w-md">
              <span class="label">{{ t("selling.defaultMenu") }}</span>
              <Select
                v-model="defaultMenu"
                size="lg"
                variant="outline"
                :disabled="!selectedMenus.length"
                :options="[
                  { label: t('selling.noDefaultMenu'), value: '' },
                  ...selectedMenus.map(menu => ({ label: menu.name, value: menu.id })),
                ]"
              />
            </label>
          </TabPanel>

          <TabPanel
            as="section"
            :force-mount="true"
            value="tables"
            data-profile-tab="tables"
            class="space-y-4 data-[state=inactive]:hidden"
          >
            <label class="block sm:max-w-md">
              <span class="label">{{ t("selling.tableMode") }}</span>
              <Select
                size="lg"
                variant="outline"
                v-model="config.table_mode"
                :options="[...tableModes.map(mode => ({ label: t(`selling.modes.${mode}`), value: mode }))]"
              />
            </label>
            <p
              v-if="currentProfile?.pending_config && currentProfile.pending_config.table_mode !== currentProfile.config.table_mode"
              class="text-sm font-semibold text-amber-800"
              role="status"
            >
              {{
                t("selling.pendingTableMode", {
                  active: t(`selling.modes.${currentProfile.config.table_mode}`),
                  pending: t(`selling.modes.${currentProfile.pending_config.table_mode}`),
                })
              }}
            </p>
            <PosTableGroupPicker
              v-if="config.table_mode !== 'disabled'"
              v-model="tableGroupIds"
              :groups="branchTableGroups"
            />
          </TabPanel>

          <TabPanel
            as="section"
            :force-mount="true"
            value="payments"
            data-profile-tab="payments"
            class="space-y-4 data-[state=inactive]:hidden"
          >
            <h3 class="font-bold">{{ t("selling.paymentTypes") }}</h3>
            <p v-if="!options.payment_types.length" class="text-sm text-black/60">
              {{ t("selling.noPaymentTypes") }}
            </p>
            <List
              v-else
              divider="none"
              class="max-h-64 divide-y divide-black/10 overflow-y-auto overscroll-contain"
            >
              <ListRow
                v-for="{ payment, position } in paymentChoices"
                :key="payment.id"
                class="!flex min-h-12 flex-wrap items-center gap-x-3 gap-y-1 py-2 text-sm"
              >
                <Checkbox
                  class="min-w-0 flex-1"
                  :label="payment.name"
                  :description="paymentCurrency(payment)"
                  :model-value="position !== -1"
                  @update:model-value="togglePayment(payment, $event === true)"
                />
                <template v-if="position !== -1">
                  <Select
                    v-if="!payment.currency"
                    :aria-label="t('common.currency')"
                    :model-value="paymentCurrency(payment)"
                    :options="[{ label: 'USD', value: 'USD' }, { label: 'KHR', value: 'KHR' }]"
                    @update:model-value="setPaymentCurrency(payment.id, $event)"
                  />
                  <label class="flex cursor-pointer items-center gap-2">
                    <Checkbox
                      :model-value="allowsCashFloat(payment)"
                      @update:model-value="setCashFloat(payment.id, $event === true)"
                    />
                    {{ t("selling.allowCashFloat") }}
                  </label>
                  <label class="flex cursor-pointer items-center gap-2">
                    <Checkbox
                      :model-value="requiresCustomer(payment)"
                      :aria-label="t('selling.requireCustomerForPayment', { name: payment.name })"
                      @update:model-value="setRequireCustomer(payment.id, $event === true)"
                    />
                    {{ t("selling.requireCustomer") }}
                  </label>
                  <div class="flex shrink-0 items-center gap-1">
                    <Button
                      variant="ghost"
                      type="button"
                      class="size-8 disabled:opacity-30"
                      :aria-label="t('menus.moveUp', { name: payment.name })"
                      :disabled="position === 0"
                      @click="movePayment(position, -1)"
                    >
                      <template #icon><ArrowUp :size="16" aria-hidden="true" /></template>
                    </Button>
                    <Button
                      variant="ghost"
                      type="button"
                      class="size-8 disabled:opacity-30"
                      :aria-label="t('menus.moveDown', { name: payment.name })"
                      :disabled="position === acceptedPayments.length - 1"
                      @click="movePayment(position, 1)"
                    >
                      <template #icon><ArrowDown :size="16" aria-hidden="true" /></template>
                    </Button>
                  </div>
                </template>
              </ListRow>
            </List>

            <label class="block sm:max-w-md">
              <span class="label">{{ t("selling.defaultPayment") }}</span>
              <Select
                size="lg"
                variant="outline"
                v-model="config.default_payment_type_id"
                required
                :options="[
                  { label: t('selling.choosePayment'), value: '', disabled: true },
                  ...acceptedPayments.map(payment => ({ label: payment.name, value: payment.id })),
                ]"
              />
            </label>
          </TabPanel>

          <TabPanel
            as="section"
            :force-mount="true"
            value="tax"
            data-profile-tab="tax"
            class="space-y-4 data-[state=inactive]:hidden"
          >
            <PosTaxRulesEditor
              v-model="config.tax_rules"
              v-model:default-rule-id="config.default_tax_rule_id"
            />
          </TabPanel>

          <TabPanel as="section" :force-mount="true" value="telegram" data-profile-tab="telegram"
            class="data-[state=inactive]:hidden">
            <PosProfileTelegramSettings v-model="telegramSettings" />
          </TabPanel>
        </SettingsTabs>
      </fieldset>
      <Alert v-if="error" theme="red" :title="error" />
    </form>
    <template #footer>
      <div class="flex justify-end gap-2">
        <Button variant="subtle" size="lg"
          type="button"
          :disabled="saving"
          @click="close"
        >
          {{ t("common.cancel") }}
        </Button>
        <Button variant="solid" size="lg"
          type="submit"
          form="pos-profile-form"
          :disabled="
            saving || store.isReadOnly || !usersReady || !options.payment_types.length || quotaReached
          "
        >
          {{ t(saving ? "common.saving" : "common.save") }}
        </Button>
      </div>
    </template>
  </ModalPanel>
</template>

<script setup lang="ts">
import { List, ListRow } from "frappe-ui/list";
import { Alert, Button, Checkbox, LoadingText, Select, TabPanel, TextInput } from "frappe-ui";
import { computed, nextTick, onMounted, ref } from "vue";
import { useI18n } from "vue-i18n";
import { ArrowDown, ArrowUp } from "lucide-vue-next";
import { defaultSaleTypes, enabledProfileSaleTypes } from "../../../../shared/saleTypes";
import { defaultPaymentRequiresCustomer, posTableStatusColors, posTableStatuses, type ProfileConfig, type PosProfileQuota, type PosTableStatusColors } from "../../../../shared/posProfile";
import { ControlRequestError, useAdminStore } from "../stores/admin";
import type {
  PosPaymentOption,
  PosProfile,
  PosProfileOptions,
  PosProfileUser,
} from "../types/posProfile";
import ColorField from "./ColorField.vue";
import ModalPanel from "./ModalPanel.vue";
import PosCatalogPicker from "./PosCatalogPicker.vue";
import PosTableGroupPicker from "./PosTableGroupPicker.vue";
import PosTaxRulesEditor from "./PosTaxRulesEditor.vue";
import SettingsTabs from "./SettingsTabs.vue";
import PosProfileTelegramSettings from "./PosProfileTelegramSettings.vue";
import PosProfileWorkingDayLimits from "./PosProfileWorkingDayLimits.vue";
import { defaultWorkingDayTimeSettings, workingDayTimeSettings } from "../../../../shared/workingDayLimits";
import { defaultPosTelegramSettings, type PosProfileTelegramSettings as TelegramSettings } from "../../../../shared/posProfileTelegram";

const props = defineProps<{
  profile: PosProfile | null;
  options: PosProfileOptions;
  quota?: PosProfileQuota;
}>();
const emit = defineEmits<{ close: []; saved: [profile: PosProfile]; quota: [quota: PosProfileQuota]; refresh: [] }>();
const { t, locale } = useI18n();
const store = useAdminStore();
const currentProfile = ref(props.profile);
const profileTab = ref("general");
const profileTabs = computed(() => [
  { id: "general", label: t("selling.profileTabs.general") },
  { id: "series", label: t("nav.documentSeries") },
  { id: "users", label: t("staff.title") },
  { id: "catalog", label: t("selling.profileTabs.catalog") },
  { id: "tables", label: t("selling.profileTabs.tables") },
  { id: "payments", label: t("selling.profileTabs.payments") },
  { id: "tax", label: t("selling.profileTabs.tax") },
  { id: "telegram", label: t("profileTelegram.title") },
]);
const tableModes = ["disabled", "optional", "required"] as const;
const walkInId = `walkin_${store.business.id}`;
const savedConfig = props.profile?.pending_config ?? props.profile?.config;
let originalConfig = savedConfig && editableConfig(savedConfig);
const config = ref<ProfileConfig>(
  originalConfig
    ? JSON.parse(JSON.stringify(originalConfig))
    : {
        working_day_series_id: props.options.document_series?.find(row=>row.table_name==='working_days')?.id??null,
        cashier_shift_series_id: props.options.document_series?.find(row=>row.table_name==='cashier_shifts')?.id??null,
        sale_series_id: props.options.document_series?.find(row=>row.table_name==='sales')?.id??null,
        allow_close_working_day: true,
        sale_document_number_on: "print_bill",
        working_day_enabled: false,
        ...defaultWorkingDayTimeSettings,
        cashier_shift_enabled: false,
        show_cash_float_closing_amount: true,
        accept_online_order: false,
        table_mode: "disabled",
        catalog_mode: "category",
        selected_ids: null,
        default_menu_id: null,
        default_price_list_id: null,
        allowed_sale_types: null,
        default_delivery_company: null,
        default_sale_type: (props.options.sale_types ?? defaultSaleTypes).find(type=>type.enabled)?.code ?? "dine_in",
        payment_types: [],
        default_payment_type_id: "",
        default_customer_id: walkInId,
        tax_mode: "disabled",
        tax_rate_bps: 0,
        tax_rules: [],
        default_tax_rule_id: null,
      },
);
const telegramSettings = computed({
  get: () => config.value.telegram_notifications ?? { ...defaultPosTelegramSettings },
  set: (value: TelegramSettings) => { config.value.telegram_notifications = value; },
});
const seriesChoices=(table:string)=>[{value:"",label:t('documentSeries.choose')},...(props.options.document_series??[]).filter(row=>row.table_name===table).map(row=>({value:row.id,label:row.name+" · "+row.template}))];
const requiresShiftSeries=computed(()=>config.value.working_day_enabled||config.value.cashier_shift_enabled||acceptedPayments.value.some(allowsCashFloat));
const deliveryCompanyChoices=computed(()=>[{label:t('deliveryCompanies.noDefault'),value:''},
  ...(props.options.delivery_companies??[]).filter(company=>company.enabled).map(company=>({label:company.name,value:company.id}))]);
const defaultDeliveryCompany=computed({get:()=>config.value.default_delivery_company??'',set:(value:string)=>{config.value.default_delivery_company=value||null;}});
const enabledSaleTypes = computed(()=>(props.options.sale_types ?? defaultSaleTypes).filter(type=>type.enabled));
const saleTypeChoices = computed(()=>enabledProfileSaleTypes(props.options.sale_types ?? defaultSaleTypes,config.value.allowed_sale_types)
  .map(type=>({label:type.name,value:type.code})));
function keepAllowedDefault() {
  if(!saleTypeChoices.value.some(type=>type.value===config.value.default_sale_type))
    config.value.default_sale_type=saleTypeChoices.value[0]?.value??"";
}
const allSaleTypes=computed({
  get:()=>config.value.allowed_sale_types==null,
  set:(all:boolean)=>{config.value.allowed_sale_types=all?null:enabledSaleTypes.value.map(type=>type.code);keepAllowedDefault();},
});
const isSaleTypeAllowed=(code:string)=>config.value.allowed_sale_types==null||config.value.allowed_sale_types.includes(code);
function toggleSaleType(code:string,checked:boolean) {
  const allowed=config.value.allowed_sale_types??enabledSaleTypes.value.map(type=>type.code);
  config.value.allowed_sale_types=checked?[...new Set([...allowed,code])]:allowed.filter(value=>value!==code);
  keepAllowedDefault();
}
const name = ref(props.profile?.name ?? "");
const branchId = ref(
  props.profile?.branch_id ?? store.preferredBranchId(props.options.branches),
);
const active = ref(props.profile?.is_active ?? true);
const profileQuota = ref(props.quota);
const quotaReached = computed(() => {
  const quota = profileQuota.value;
  return active.value && !currentProfile.value?.is_active && quota !== undefined &&
    quota.limit !== null && quota.active >= quota.limit;
});
async function refreshQuota() {
  const quota: PosProfileQuota = await store.request("/api/admin/pos/profile-quota");
  profileQuota.value = quota;
  emit("quota", quota);
}
const selectedIds = ref([...(config.value.selected_ids ?? [])]);
const tableStatusColors = ref<PosTableStatusColors>({ ...posTableStatusColors, ...config.value.table_status_colors });
const tableGroupIds = ref([...(config.value.table_group_ids ?? [])]);
const saving = ref(false);
const error = ref("");
const users = ref<PosProfileUser[]>([]);
const selectedUserIds = ref<string[]>([]);
let originalUserIds: string[] = [];
const userSearch = ref("");
const usersLoading = ref(true);
const usersReady = ref(false);
const usersError = ref("");
const selectedStaffCount = computed(() => users.value.filter(user => user.role === "editor" && selectedUserIds.value.includes(user.id)).length);
const matchingUsers = computed(() => {
  const search = userSearch.value.trim().toLowerCase();
  return users.value.filter(user => !search || `${user.name} ${user.email}`.toLowerCase().includes(search));
});
function userDescription(user: PosProfileUser) {
  return `${t('staff.roles.' + user.role)} · ${user.email}`;
}
function toggleUser(user: PosProfileUser, checked: boolean) {
  if (user.role !== "editor" || saving.value) return;
  selectedUserIds.value = checked ? [...new Set([...selectedUserIds.value,user.id])]
    : selectedUserIds.value.filter(id => id !== user.id);
}
async function loadProfileUsers() {
  usersLoading.value = true;
  usersReady.value = false;
  usersError.value = "";
  try {
    const [choices, grants] = await Promise.all([
      store.request("/api/admin/pos/profile-users"),
      currentProfile.value ? store.request(`/api/admin/pos/profiles/${encodeURIComponent(currentProfile.value.id)}/grants`)
        : Promise.resolve({ user_ids: [] }),
    ]);
    users.value = choices.users;
    selectedUserIds.value = [...grants.user_ids];
    originalUserIds = [...grants.user_ids];
    usersReady.value = true;
  } catch {
    usersError.value = t("selling.profileUsers.loadFailed");
    profileTab.value = "users";
  } finally { usersLoading.value = false; }
}
onMounted(loadProfileUsers);

const paymentTypesById = computed(
  () => new Map(config.value.payment_types.map((type) => [type.id, type])),
);
const paymentOptionsById = computed(() =>
  new Map(props.options.payment_types.map((payment) => [payment.id, payment])),
);
const acceptedPayments = computed(() =>
  config.value.payment_types
    .map(({ id }) => paymentOptionsById.value.get(id))
    .filter((payment): payment is PosPaymentOption => payment !== undefined),
);
const paymentChoices = computed(() => [
  ...acceptedPayments.value.map((payment, position) => ({ payment, position })),
  ...props.options.payment_types
    .filter(({ id }) => !paymentTypesById.value.has(id))
    .map((payment) => ({ payment, position: -1 })),
]);
const rootMenus = computed(() =>
  props.options.menus.filter(({ parent_id }) => parent_id === null),
);
const catalogChoices = computed(() =>
  config.value.catalog_mode === "menu" ? rootMenus.value : props.options.categories,
);
const selectedMenus = computed(() =>
  rootMenus.value.filter(({ id }) => selectedIds.value.includes(id)),
);
const defaultMenu = computed({
  get: () => selectedMenus.value.find(({ id }) => id === config.value.default_menu_id)?.id ?? "",
  set: (id: string) => {
    config.value.default_menu_id = id || null;
  },
});
const defaultPriceList = computed({
  get: () => config.value.default_price_list_id ?? "",
  set: (id: string) => { config.value.default_price_list_id = id || null; },
});
const priceListChoices = computed(() => {
  const lists = props.options.price_lists ?? [];
  return [
    { label: t("selling.useBusinessPricing"), value: "" },
    ...lists.map(list => ({ label: list.name, value: list.id })),
    ...(defaultPriceList.value && !lists.some(list => list.id === defaultPriceList.value)
      ? [{ label: t("selling.unavailablePriceRule"), value: defaultPriceList.value }] : []),
  ];
});
const branchTableGroups = computed(() =>
  (props.options.table_groups ?? []).filter(
    (group) => group.branch_id === branchId.value,
  ),
);

function editableConfig({ default_tax_rule, pos_receipt: _receipt, ...config }: PosProfile["config"]): ProfileConfig {
  return { ...config, ...workingDayTimeSettings(config), accept_online_order: config.accept_online_order ?? false, default_delivery_company:config.default_delivery_company??null,allowed_sale_types:config.allowed_sale_types??null,allow_close_working_day:config.allow_close_working_day??true,sale_document_number_on:config.sale_document_number_on??"print_bill",show_cash_float_closing_amount: config.show_cash_float_closing_amount ?? true };
}

function selectCatalogNodes(ids: string[]) {
  selectedIds.value = ids;
  if (!defaultMenu.value) config.value.default_menu_id = null;
}

function paymentCurrency(payment: PosPaymentOption) {
  if (payment.currency) return payment.currency;
  return (
    paymentTypesById.value.get(payment.id)?.currency ??
    originalConfig?.payment_types.find(({ id }) => id === payment.id)
      ?.currency ?? store.business.currency
  );
}

function setPaymentCurrency(id: string, currency: unknown) {
  const payment = paymentTypesById.value.get(id);
  if (payment && (currency === "USD" || currency === "KHR"))
    payment.currency = currency;
}

function allowsCashFloat(payment: PosPaymentOption) {
  return (
    paymentTypesById.value.get(payment.id)?.allow_cash_float ??
    (config.value.cashier_shift_enabled && payment.kind === "cash")
  );
}

function togglePayment(payment: PosPaymentOption, accepted: boolean) {
  if (!accepted) {
    removePayment(payment.id);
    return;
  }
  if (paymentTypesById.value.has(payment.id)) return;
  config.value.payment_types.push({
    id: payment.id,
    currency: paymentCurrency(payment),
    allow_cash_float:
      originalConfig?.payment_types.find(({ id }) => id === payment.id)
        ?.allow_cash_float ?? allowsCashFloat(payment),
    require_customer: originalConfig?.payment_types.find(({ id }) => id === payment.id)?.require_customer ?? defaultPaymentRequiresCustomer(payment.payment_type_group),
  });
  if (!config.value.default_payment_type_id)
    config.value.default_payment_type_id = payment.id;
}

function removePayment(id: string) {
  config.value.payment_types = config.value.payment_types.filter(
    (item) => item.id !== id,
  );
  if (config.value.default_payment_type_id === id)
    config.value.default_payment_type_id =
      acceptedPayments.value[0]?.id ?? "";
}

function movePayment(position: number, step: -1 | 1) {
  const payment = acceptedPayments.value[position];
  const neighbor = acceptedPayments.value[position + step];
  if (!payment || !neighbor) return;

  const types = [...config.value.payment_types];
  const from = types.findIndex(({ id }) => id === payment.id);
  const to = types.findIndex(({ id }) => id === neighbor.id);
  [types[from], types[to]] = [types[to], types[from]];
  config.value.payment_types = types;
}

function setCashFloat(id: string, enabled: boolean) {
  const type = paymentTypesById.value.get(id);
  if (type) type.allow_cash_float = enabled;
}

function requiresCustomer(payment: PosPaymentOption) {
  return paymentTypesById.value.get(payment.id)?.require_customer ??
    defaultPaymentRequiresCustomer(payment.payment_type_group);
}

function setRequireCustomer(id: string, enabled: boolean) {
  const type = paymentTypesById.value.get(id);
  if (type) type.require_customer = enabled;
}

function close() {
  if (!saving.value) emit("close");
}

async function save(event: SubmitEvent) {
  if (saving.value || store.isReadOnly || !usersReady.value) return;
  error.value = "";
  if (selectedUserIds.value.length > 100) {
    profileTab.value = "users";
    error.value = t("selling.profileUsers.tooMany");
    return;
  }
  const form = event.currentTarget as HTMLFormElement;
  if (!form.checkValidity()) {
    const control = form.querySelector<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>(
      "input:invalid, select:invalid, textarea:invalid",
    );
    const tab = control?.closest<HTMLElement>("[data-profile-tab]")?.dataset.profileTab;
    if (tab) profileTab.value = tab;
    const disclosure = control?.closest("details");
    if (disclosure) disclosure.open = true;
    await nextTick();
    control?.reportValidity();
    return;
  }
  if (!name.value) {
    profileTab.value = "general";
    return;
  }
  if(!saleTypeChoices.value.length||!saleTypeChoices.value.some(type=>type.value===config.value.default_sale_type)) {
    profileTab.value="general";
    error.value=t(saleTypeChoices.value.length?"saleTypes.chooseDefault":"saleTypes.chooseAllowed");
    return;
  }
  const cashByCurrency = new Map<string, string>();
  for (const payment of acceptedPayments.value.filter(payment => payment.kind === "cash")) {
    const currency = paymentCurrency(payment);
    const first = cashByCurrency.get(currency);
    if (first) {
      profileTab.value = "payments";
      error.value = t("selling.duplicateCashPayments", { currency, first, second: payment.name });
      return;
    }
    cashByCurrency.set(currency, payment.name);
  }
  const updated: ProfileConfig = {
    ...config.value,
    payment_types: config.value.payment_types.map(type => ({ ...type,
      require_customer: type.require_customer ?? defaultPaymentRequiresCustomer(paymentOptionsById.value.get(type.id)?.payment_type_group),
    })),
    prompt_guest_cover: config.value.prompt_guest_cover ?? false,
    table_status_colors: { ...tableStatusColors.value },
    selected_ids: selectedIds.value.length ? selectedIds.value : null,
    default_menu_id: config.value.catalog_mode === "menu" ? defaultMenu.value || null : null,
  };
  const keepExistingShifts =
    config.value.cashier_shift_enabled &&
    !originalConfig?.payment_types.some(
      (type) => type.allow_cash_float === true,
    );
  updated.cashier_shift_enabled =
    keepExistingShifts || acceptedPayments.value.some(allowsCashFloat);
  if (updated.cashier_shift_enabled && !config.value.cashier_shift_enabled) {
    updated.payment_types = updated.payment_types.map((type) => ({
      ...type,
      allow_cash_float: type.allow_cash_float ?? false,
    }));
  }
  if (tableGroupIds.value.length || updated.table_group_ids)
    updated.table_group_ids = tableGroupIds.value.length
      ? tableGroupIds.value
      : null;
  const requiredSeries = [
    ["sales", updated.sale_series_id, true],
    ["working_days", updated.working_day_series_id, updated.working_day_enabled],
    ["cashier_shifts", updated.cashier_shift_series_id, updated.working_day_enabled || updated.cashier_shift_enabled],
  ] as const;
  for (const [table, id, required] of requiredSeries) {
    if (required && !id) {
      profileTab.value = "series";
      error.value = t("documentSeries.selectionRequired", { table:t("documentSeries.tables."+table) });
      return;
    }
  }
  const changed = JSON.stringify(updated) !== JSON.stringify(originalConfig);
  if (
    changed &&
    !updated.payment_types.some(({ currency }) =>
      currency === store.business.currency,
    )
  ) {
    profileTab.value = "payments";
    error.value = t("selling.businessCurrencyRequired", {
      currency: store.business.currency,
    });
    return;
  }
  saving.value = true;
  let profileWritten = false;
  let savingUserAccess = false;
  try {
    if (active.value && !currentProfile.value?.is_active) {
      await refreshQuota();
      if (quotaReached.value) {
        profileTab.value = "general";
        return;
      }
    }
    const body = {
      name: name.value,
      branch_id: branchId.value,
      is_active: active.value,
      ...(changed ? { config: updated } : {}),
    };
    const path = currentProfile.value
      ? `/api/admin/pos/profiles/${encodeURIComponent(currentProfile.value.id)}`
      : "/api/admin/pos/profiles";
    const saved: PosProfile = await store.request(path, {
      method: currentProfile.value ? "PATCH" : "POST",
      body: JSON.stringify(body),
    });
    currentProfile.value = saved;
    profileWritten = true;
    originalConfig = editableConfig(saved.pending_config ?? saved.config);
    config.value = JSON.parse(JSON.stringify(originalConfig));
    name.value = saved.name;
    branchId.value = saved.branch_id;
    active.value = saved.is_active;
    selectedIds.value = [...(config.value.selected_ids ?? [])];
    tableGroupIds.value = [...(config.value.table_group_ids ?? [])];
    tableStatusColors.value = { ...posTableStatusColors, ...config.value.table_status_colors };
    if (JSON.stringify([...selectedUserIds.value].sort()) !== JSON.stringify([...originalUserIds].sort())) {
      savingUserAccess = true;
      await store.request(`/api/admin/pos/profiles/${encodeURIComponent(saved.id)}/grants`, {
        method: "PUT", body: JSON.stringify({ user_ids: selectedUserIds.value }),
      });
      originalUserIds = [...selectedUserIds.value];
      savingUserAccess = false;
    }
    emit("saved", saved);
  } catch (cause) {
    if (profileWritten && savingUserAccess) {
      error.value = t("selling.profileUsers.saveFailed");
      profileTab.value = "users";
      emit("refresh");
      return;
    }
    if (cause instanceof ControlRequestError && cause.serverCode === "PLAN_POS_PROFILE_LIMIT") {
      error.value = t("selling.profileQuotaReached");
      profileTab.value = "general";
      await refreshQuota().catch(() => undefined);
      if (quotaReached.value) error.value = "";
    } else {
      error.value = cause instanceof ControlRequestError && cause.status < 500 && locale.value === "en" && cause.serverMessage
        ? cause.serverMessage
        : cause instanceof Error ? cause.message : t("selling.saveFailed");
    }
  } finally {
    saving.value = false;
  }
}
</script>

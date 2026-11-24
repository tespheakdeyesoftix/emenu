<template>
  <PageHeader :title="t('nav.branchSettings')" />
  <section class="card mx-auto w-full max-w-5xl p-5 sm:p-7">
    <label class="block max-w-sm">
      <span class="label">{{ t('branchSettings.branch') }}</span>
      <select class="field w-full" :value="branch" :disabled="saving" @change="selectBranch">
        <option v-for="b in branches" :key="b.id" :value="b.id">{{ b.name }}</option>
      </select>
    </label>
    <Alert v-if="error" theme="red" :title="error" class="mt-4">
      <template #actions><Button @click="reload">{{ t('common.tryAgain') }}</Button></template>
    </Alert>
    <p v-if="loading" class="mt-5">{{ t('common.loading') }}</p>
    <p v-else-if="!branches.length && !error" class="mt-5">{{ t('branchSettings.empty') }}</p>
    <form v-else-if="loaded" class="mt-6 border-t pt-5" @submit.prevent="save">
      <h2 class="text-lg font-semibold">{{ t('branchSettings.heading') }}</h2>
      <p class="mb-4 mt-1 text-sm text-ink-gray-6">{{ t('branchSettings.hint') }}</p>
      <fieldset :disabled="saving || store.isReadOnly" class="space-y-3">
        <div v-for="kind in documentKinds" :key="kind" class="grid items-end gap-3 rounded-lg border p-4 sm:grid-cols-[1.2fr_2fr_1fr_1fr_1.6fr]">
          <strong class="self-center text-sm">{{ t('branchSettings.' + kind) }}</strong>
          <label><span class="label">{{ t('branchSettings.pattern') }}</span>
            <input v-model="form[kind].pattern" maxlength="48" class="field w-full" spellcheck="false" />
          </label>
          <label><span class="label">{{ t('branchSettings.period') }}</span>
            <select :value="cycle(form[kind].pattern)" class="field w-full" @change="setCycle(kind, $event)">
              <option value="">{{ t('branchSettings.continuous') }}</option><option value="{YYYY}">{{ t('branchSettings.year') }}</option>
              <option value="{YYYYMM}">{{ t('branchSettings.month') }}</option>
            </select>
          </label>
          <label><span class="label">{{ t('branchSettings.digits') }}</span>
            <input v-model.number="form[kind].digits" class="field w-full" type="number" required min="1" max="12" step="1" />
          </label>
          <div><span class="label">{{ t('branchSettings.example') }}</span>
            <output class="block break-all py-2 font-mono text-sm">{{ validSeries(form[kind]) ? seriesPreview(form[kind], date) : '—' }}</output>
          </div>
        </div>
      </fieldset>
      <p v-if="!valid" role="alert" class="mt-3 text-sm text-red-700">{{ t('branchSettings.invalid') }}</p>
      <footer class="mt-5 flex items-center justify-end gap-4">
        <span v-if="saved && !dirty" role="status" class="text-sm text-green-700">{{ t('branchSettings.saved') }}</span>
        <Button type="submit" variant="solid" size="lg" :disabled="store.isReadOnly || saving || !valid || (revision > 0 && !dirty)">
          {{ t(saving ? 'common.saving' : revision ? 'common.save' : 'branchSettings.activate') }}
        </Button>
      </footer>
    </form>
  </section>
</template>

<script setup lang="ts">
import { computed, onMounted, ref } from "vue";
import { onBeforeRouteLeave } from "vue-router";
import { useI18n } from "vue-i18n";
import { Alert, Button } from "frappe-ui";
import PageHeader from "../components/PageHeader.vue";
import { useAdminStore } from "../stores/admin";
import { defaultBranchSeries, documentKinds, seriesPreview, validSeries, type BranchSeries, type DocumentKind } from "../../../../shared/documentSeries";

const { t } = useI18n();
const store = useAdminStore();
const branches = ref<{id: string; name: string; isDefault: number}[]>([]);
const branch = ref("");
const form = ref<BranchSeries>(structuredClone(defaultBranchSeries));
const revision = ref(0), original = ref(""), date = ref("");
const loading = ref(true), saving = ref(false), loaded = ref(false), saved = ref(false), error = ref("");
const valid = computed(() => documentKinds.every(k => validSeries(form.value[k])));
const dirty = computed(() => loaded.value && original.value !== JSON.stringify(form.value));
const cycle = (pattern: string) => pattern.match(/\{YYYY(?:MM)?\}/)?.[0] ?? "";
function setCycle(kind: DocumentKind, event: Event) {
  const token = (event.target as HTMLSelectElement).value;
  const row = form.value[kind], old = cycle(row.pattern);
  if (old && !token) {
    const [left, right] = row.pattern.split(old);
    row.pattern = left + (left && /[-_/. ]/.test(left.slice(-1)) && left.slice(-1) === right[0] ? right.slice(1) : right);
  } else {
    row.pattern = old ? row.pattern.replace(old, token) : row.pattern + token;
  }
}
function discard() { return !dirty.value || window.confirm(t('branchSettings.unsaved')); }
onBeforeRouteLeave(() => !saving.value && discard());
function selectBranch(event: Event) {
  const select = event.target as HTMLSelectElement;
  if (!discard()) { select.value = branch.value; return; }
  branch.value = select.value;
  void load();
}
let serial = 0;
async function load() {
  const request = ++serial;
  loading.value = true; loaded.value = false; saved.value = false; error.value = "";
  try {
    const result = await store.request('/api/admin/branches/' + encodeURIComponent(branch.value) + '/settings');
    if (request !== serial) return;
    form.value = result.series ?? structuredClone(defaultBranchSeries);
    revision.value = result.revision; date.value = result.localDate;
    original.value = JSON.stringify(form.value); loaded.value = true;
  } catch (cause) {
    if (request === serial) error.value = String(cause instanceof Error ? cause.message : cause);
  } finally { if (request === serial) loading.value = false; }
}
async function reload() {
  if (branch.value) { if (discard()) await load(); return; }
  try {
    branches.value = (await store.request('/api/admin/branches')).branches;
    branch.value = (branches.value.find(b => b.isDefault) ?? branches.value[0])?.id ?? "";
    if (branch.value) await load();
  } catch (cause) { error.value = String(cause instanceof Error ? cause.message : cause); }
  finally { loading.value = false; }
}
async function save() {
  if (!valid.value || saving.value) return;
  saving.value = true; error.value = "";
  try {
    const result = await store.request('/api/admin/branches/' + encodeURIComponent(branch.value) + '/settings', {
      method: "PUT", body: JSON.stringify({ revision: revision.value, series: form.value }),
    });
    revision.value = result.revision; original.value = JSON.stringify(form.value); saved.value = true;
  } catch (cause) { error.value = String(cause instanceof Error ? cause.message : cause); }
  finally { saving.value = false; }
}
onMounted(reload);
</script>

<style scoped>
.field { min-height: 2.5rem; border: 1px solid var(--outline-gray-2, #d4d4d4); border-radius: .5rem; padding: .375rem .625rem; background: var(--surface-white, white); }
</style>

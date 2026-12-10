<template>
  <section class="panel p-6" aria-labelledby="control-pages-title">
    <div class="flex items-start gap-3">
      <span
        class="grid size-10 shrink-0 place-items-center rounded-2xl bg-lime/40"
        ><PanelLeft :size="18" aria-hidden="true"
      /></span>
      <div>
        <h2 id="control-pages-title" class="display m-0 text-xl font-extrabold">
          Control app sidebar
        </h2>
        <p class="mb-0 mt-1 text-sm leading-6 text-black/55">
          Show or hide modules and pages for this business. Hidden pages also
          block direct links.
        </p>
      </div>
    </div>
    <form class="mt-5 grid gap-4" @submit.prevent="save">
      <div class="flex flex-wrap gap-2">
        <button
          type="button"
          class="btn-soft"
          :disabled="saving || allEnabled"
          @click="turnAllOn"
        >
          Turn all on
        </button>
        <button
          type="button"
          class="btn-soft"
          :disabled="saving || allDisabled"
          @click="turnAllOff"
        >
          Turn all off
        </button>
      </div>
      <div class="space-y-3">
        <section
          v-for="module in modules"
          :key="module.id"
          class="overflow-hidden rounded-2xl border border-black/10"
          :aria-labelledby="'control-module-title-' + module.id"
        >
          <div
            class="flex flex-wrap items-center gap-x-3 bg-cream/60 px-3 py-2"
          >
            <button
              :id="'control-module-title-' + module.id"
              type="button"
              class="flex min-w-0 flex-1 items-center gap-3 rounded-lg py-2 text-left focus-visible:outline focus-visible:outline-2 focus-visible:outline-moss"
              :aria-expanded="expanded.includes(module.id)"
              :aria-controls="'control-module-pages-' + module.id"
              @click="toggleExpanded(module.id)"
            >
              <component
                :is="moduleIcons[module.id]"
                :size="18"
                class="shrink-0"
                aria-hidden="true"
              />
              <span class="font-extrabold">{{ module.label }}</span>
              <span
                class="ml-auto whitespace-nowrap rounded-full bg-white px-2 py-1 text-xs text-black/55"
                >{{
                  moduleHidden(module.id)
                    ? "Hidden"
                    : `${enabledCount(module.id)} / ${module.pages.length}`
                }}</span
              >
              <ChevronDown
                :size="16"
                class="shrink-0 transition-transform"
                :class="{ 'rotate-180': expanded.includes(module.id) }"
                aria-hidden="true"
              />
            </button>
            <label
              class="flex cursor-pointer items-center gap-2 whitespace-nowrap rounded-lg px-2 py-2 text-xs font-bold"
            >
              <input
                type="checkbox"
                role="switch"
                class="size-4 accent-ink"
                :checked="!moduleHidden(module.id)"
                :disabled="saving"
                :aria-label="`Show ${module.label} module`"
                @change="
                  setModule(
                    module.id,
                    ($event.target as HTMLInputElement).checked,
                  )
                "
              />
              Show module
            </label>
          </div>
          <div
            v-show="expanded.includes(module.id)"
            :id="'control-module-pages-' + module.id"
            role="region"
            :aria-labelledby="'control-module-title-' + module.id"
            class="p-3"
          >
            <p
              v-if="moduleHidden(module.id)"
              class="mb-3 mt-0 text-xs leading-5 text-black/55"
            >
              The module is hidden. Your page choices are kept for when you show
              it again.
            </p>
            <fieldset
              class="m-0 min-w-0 border-0 p-0"
              :disabled="saving || moduleHidden(module.id)"
            >
              <legend class="sr-only">{{ module.label }} pages</legend>
              <template
                v-for="(pages, sectionIndex) in module.settingsSections"
                :key="sectionIndex"
              >
                <hr
                  v-if="sectionIndex > 0"
                  class="my-3 border-0 border-t border-black/10"
                />
                <p
                  v-if="
                    module.additionalPages.length &&
                    sectionIndex === module.settingsSections.length - 1
                  "
                  class="mb-2 mt-0 text-xs font-bold text-black/50"
                >
                  Pricing pages
                </p>
                <div
                  class="grid gap-2 sm:grid-cols-2"
                  :class="{ 'opacity-50': moduleHidden(module.id) }"
                >
                  <label
                    v-for="page in pages"
                    :key="page"
                    class="flex cursor-pointer items-start gap-3 rounded-xl bg-cream px-3 py-2.5 text-sm font-bold"
                  >
                    <input
                      v-model="enabledPages"
                      :value="page"
                      class="mt-0.5 size-4 shrink-0 accent-ink"
                      type="checkbox"
                    />
                    {{ controlPages[page].label }}
                  </label>
                </div>
              </template>
            </fieldset>
          </div>
        </section>
      </div>
      <p v-if="allUnavailable" class="m-0 text-xs leading-5 text-black/55">
        All Control app modules will be unavailable to this business.
      </p>
      <p
        v-if="error"
        class="m-0 rounded-xl bg-red-50 p-3 text-xs font-bold text-red-700"
        role="alert"
      >
        {{ error }}
      </p>
      <button
        type="submit"
        class="btn-primary w-full"
        :disabled="saving || !dirty"
      >
        <LoaderCircle v-if="saving" :size="16" class="animate-spin" /><Save
          v-else
          :size="16"
        />
        {{ saving ? "Saving…" : "Save sidebar settings" }}
      </button>
    </form>
  </section>
</template>
<script setup lang="ts">
import { computed, ref, watch } from "vue";
import {
  ChevronDown,
  ClipboardList,
  ContactRound,
  LoaderCircle,
  PanelLeft,
  Save,
  ShoppingCart,
  Store,
  Utensils,
} from "lucide-vue-next";
import {
  controlPageIds,
  controlPages,
  type ControlPage,
} from "../../../../shared/controlPages";
import {
  controlModules,
  controlModuleIds,
  controlModulePages,
  type ControlModule,
} from "../../../../shared/controlNavigation";
import { api } from "../api";
import { useSuperStore } from "../stores/super";
type Settings = {
  disabledControlPages: ControlPage[];
  disabledControlModules: ControlModule[];
};
const props = defineProps<{
  business: {
    id: string;
    disabledControlPages: ControlPage[];
    disabledControlModules?: ControlModule[];
  };
}>();
const emit = defineEmits<{ saved: [settings: Settings] }>();
const store = useSuperStore();
const moduleIcons = {
  menu: Utensils,
  products: Store,
  service: ClipboardList,
  selling: ShoppingCart,
  employees: ContactRound,
  business: Store,
};
const modules = controlModules.map((module) => ({
  ...module,
  pages: controlModulePages(module.id),
  settingsSections: [
    ...module.sections,
    ...(module.additionalPages.length ? [module.additionalPages] : []),
  ],
}));
const enabledPages = ref<ControlPage[]>([]),
  disabledModules = ref<ControlModule[]>([]),
  expanded = ref<ControlModule[]>(["menu"]);
watch(
  () =>
    [
      props.business.id,
      props.business.disabledControlPages,
      props.business.disabledControlModules,
    ] as const,
  () => {
    enabledPages.value = controlPageIds.filter(
      (page) => !props.business.disabledControlPages.includes(page),
    );
    disabledModules.value = [...(props.business.disabledControlModules ?? [])];
  },
  { immediate: true },
);
const disabledPages = computed(() =>
  controlPageIds.filter((page) => !enabledPages.value.includes(page)),
);
const same = (a: readonly string[], b: readonly string[]) =>
  a.length === b.length && a.every((value) => b.includes(value));
const dirty = computed(
  () =>
    !same(disabledPages.value, props.business.disabledControlPages) ||
    !same(disabledModules.value, props.business.disabledControlModules ?? []),
);
const saving = ref(false),
  error = ref("");
function moduleHidden(id: ControlModule) {
  return disabledModules.value.includes(id);
}
function enabledCount(id: ControlModule) {
  return controlModulePages(id).filter((page) =>
    enabledPages.value.includes(page),
  ).length;
}
const allEnabled = computed(
  () =>
    !disabledModules.value.length &&
    enabledPages.value.length === controlPageIds.length,
);
const allDisabled = computed(
  () =>
    disabledModules.value.length === controlModuleIds.length &&
    !enabledPages.value.length,
);
const allUnavailable = computed(() =>
  modules.every(
    (module) => moduleHidden(module.id) || enabledCount(module.id) === 0,
  ),
);
function toggleExpanded(id: ControlModule) {
  expanded.value = expanded.value.includes(id)
    ? expanded.value.filter((value) => value !== id)
    : [...expanded.value, id];
}
function setModule(id: ControlModule, show: boolean) {
  disabledModules.value = show
    ? disabledModules.value.filter((value) => value !== id)
    : [...new Set([...disabledModules.value, id])];
}
function turnAllOn() {
  enabledPages.value = [...controlPageIds];
  disabledModules.value = [];
}
function turnAllOff() {
  enabledPages.value = [];
  disabledModules.value = [...controlModuleIds];
}
async function save() {
  if (saving.value || !dirty.value) return;
  saving.value = true;
  error.value = "";
  try {
    const result = await api<Settings>(
      `/api/super/businesses/${props.business.id}/control-pages`,
      {
        method: "PUT",
        body: JSON.stringify({
          disabledControlPages: disabledPages.value,
          disabledControlModules: disabledModules.value,
        }),
      },
    );
    emit("saved", result);
    store.notify("Sidebar settings saved");
  } catch (value) {
    error.value =
      value instanceof Error
        ? value.message
        : "Could not save sidebar settings";
  } finally {
    saving.value = false;
  }
}
</script>

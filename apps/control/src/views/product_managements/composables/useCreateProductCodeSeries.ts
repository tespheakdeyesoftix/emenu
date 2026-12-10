import { computed, reactive, ref, watch, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import { managedSeriesPreview, renderSeriesTemplate, validSeriesTemplate, type SeriesReset } from "../../../../../../shared/managedDocumentSeries";
import { ControlRequestError, useAdminStore } from "../../../stores/admin";

export function useCreateProductCodeSeries(open: Readonly<Ref<boolean>>, categoryName: Readonly<Ref<string>>) {
  const store = useAdminStore(), { t } = useI18n();
  const saving = ref(false), error = ref("");
  const draft = reactive({ name: "", template: "", digits: 4 as number | string, reset: "continues" as SeriesReset });
  const date = ref("");
  watch(open, visible => {
    if (!visible) return;
    error.value = "";
    Object.assign(draft, { name: categoryName.value.trim() ? t("productCodes.defaultSeriesName", { name: categoryName.value.trim() }).slice(0, 120) : "", template: "", digits: 4, reset: "continues" });
    const parts = new Intl.DateTimeFormat("en", { timeZone: store.business.timezone || "Asia/Phnom_Penh", year: "numeric", month: "2-digit", day: "2-digit" }).formatToParts(new Date());
    const part = (type: string) => parts.find(value => value.type === type)?.value || "";
    date.value = `${part("year")}-${part("month")}-${part("day")}`;
  }, { immediate: true });
  const validTemplate = computed(() => validSeriesTemplate(draft.template.trim()) && renderSeriesTemplate(draft.template.trim(), date.value).length + 12 <= 64);
  const valid = computed(() => Boolean(draft.name.trim() && draft.name.trim().length <= 120 && validTemplate.value && Number.isInteger(Number(draft.digits)) && Number(draft.digits) >= 1 && Number(draft.digits) <= 12));
  const preview = computed(() => validTemplate.value && Number.isInteger(Number(draft.digits)) && Number(draft.digits) >= 1 && Number(draft.digits) <= 12
    ? managedSeriesPreview({ template: draft.template.trim(), digits: Number(draft.digits) }, date.value) : "—");
  async function save() {
    if (!valid.value || saving.value || store.isReadOnly) return;
    saving.value = true;
    error.value = "";
    try {
      return await store.createCategoryProductCodeSeries({ name: draft.name.trim(), template: draft.template.trim(), digits: Number(draft.digits), reset: draft.reset });
    } catch (cause) {
      error.value = cause instanceof ControlRequestError && cause.serverMessage ? cause.serverMessage : cause instanceof Error ? cause.message : t("productCodes.createFailed");
    } finally { saving.value = false; }
  }
  return { draft, saving, error, valid, validTemplate, preview, save };
}

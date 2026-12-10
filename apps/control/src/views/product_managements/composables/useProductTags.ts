import { computed, ref, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import {
  maxDocumentTags,
  type DocumentTag,
} from "../../../../../../shared/documentTags";
import { useDocumentTags } from "../../../composables/useDocumentTags";

export function useProductTags(
  model: Ref<string[]>,
  filterMode: Ref<boolean> = ref(false),
) {
  const definitions = useDocumentTags(),
    search = ref(""),
    { t } = useI18n();
  const selected = computed(() =>
    model.value.map(
      (id) =>
        definitions.tags.value.find((tag) => tag.id === id) ?? {
          id,
          name: t("tags.unavailable"),
          color: "#64748B",
          enabled: false,
        },
    ),
  );
  const matches = computed(() =>
    definitions.tags.value.filter(
      (tag) =>
        (filterMode.value || tag.enabled || model.value.includes(tag.id)) &&
        tag.name.toLowerCase().includes(search.value.trim().toLowerCase()),
    ),
  );
  function toggle(tag: DocumentTag, checked: boolean) {
    if (!checked) {
      model.value = model.value.filter((id) => id !== tag.id);
      return;
    }
    if (
      (!filterMode.value && !tag.enabled) ||
      model.value.includes(tag.id) ||
      model.value.length >= maxDocumentTags
    )
      return;
    model.value = [...model.value, tag.id];
  }
  return { ...definitions, search, selected, matches, toggle, maxDocumentTags };
}

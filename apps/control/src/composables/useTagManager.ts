import { ref } from "vue";
import { useI18n } from "vue-i18n";
import type { DocumentTag } from "../../../../shared/documentTags";
import { useAdminStore, ControlRequestError } from "../stores/admin";
import { useDocumentTags } from "./useDocumentTags";

export function useTagManager() {
  const definitions = useDocumentTags(),
    store = useAdminStore(),
    { t } = useI18n();
  const draft = ref<DocumentTag | null>(null),
    removeTarget = ref<DocumentTag | null>(null),
    saving = ref(false),
    removing = ref(false),
    saveError = ref(""),
    removeError = ref("");
  const message = (cause: unknown) =>
    cause instanceof ControlRequestError && cause.serverMessage
      ? cause.serverMessage
      : cause instanceof Error
        ? cause.message
        : t("tags.failed");
  function edit(tag?: DocumentTag) {
    if (store.isReadOnly) return;
    saveError.value = "";
    draft.value = tag
      ? { ...tag }
      : { id: "", name: "", color: "#3B82F6", enabled: true };
  }
  function close() {
    if (!saving.value) draft.value = null;
  }
  async function save() {
    if (!draft.value?.name.trim() || saving.value || store.isReadOnly) return;
    saving.value = true;
    saveError.value = "";
    try {
      const { id, ...body } = draft.value;
      definitions.accept(
        await store.request(
          "/api/admin/tags" + (id ? "/" + encodeURIComponent(id) : ""),
          {
            method: id ? "PATCH" : "POST",
            body: JSON.stringify({
              ...body,
              revision: definitions.revision.value,
            }),
          },
        ),
      );
      draft.value = null;
    } catch (cause) {
      saveError.value = message(cause);
      if (cause instanceof ControlRequestError && cause.status === 409)
        await definitions.load();
    } finally {
      saving.value = false;
    }
  }
  function askRemove(tag: DocumentTag) {
    if (store.isReadOnly) return;
    removeError.value = "";
    removeTarget.value = tag;
  }
  async function remove() {
    if (!removeTarget.value || removing.value || store.isReadOnly) return;
    removing.value = true;
    removeError.value = "";
    try {
      definitions.accept(
        await store.request(
          "/api/admin/tags/" + encodeURIComponent(removeTarget.value.id),
          {
            method: "DELETE",
            body: JSON.stringify({ revision: definitions.revision.value }),
          },
        ),
      );
      removeTarget.value = null;
    } catch (cause) {
      removeError.value = message(cause);
      if (cause instanceof ControlRequestError && cause.status === 409)
        await definitions.load();
    } finally {
      removing.value = false;
    }
  }
  return {
    ...definitions,
    draft,
    removeTarget,
    saving,
    removing,
    saveError,
    removeError,
    edit,
    close,
    save,
    askRemove,
    remove,
    store,
  };
}

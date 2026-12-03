import { onMounted, onScopeDispose, ref, watch } from "vue";
import type { DocumentTag } from "../../../../shared/documentTags";
import { useAdminStore, ControlRequestError } from "../stores/admin";

export function useDocumentTags() {
  const store = useAdminStore(),
    tags = ref<DocumentTag[]>([]),
    revision = ref(""),
    loading = ref(true),
    error = ref("");
  let requestId = 0;
  async function load() {
    const id = ++requestId,
      business = store.business.id;
    loading.value = true;
    error.value = "";
    try {
      const result = await store.request("/api/admin/tags");
      if (id === requestId && business === store.business.id) {
        tags.value = result.tags;
        revision.value = result.revision;
      }
    } catch (cause) {
      if (id === requestId)
        error.value =
          cause instanceof ControlRequestError
            ? (cause.serverMessage ?? cause.message)
            : cause instanceof Error
              ? cause.message
              : "Unable to load tags";
    } finally {
      if (id === requestId) loading.value = false;
    }
  }
  function accept(result: { tags: DocumentTag[]; revision: string }) {
    tags.value = result.tags;
    revision.value = result.revision;
  }
  watch(
    () => store.business.id,
    () => {
      tags.value = [];
      revision.value = "";
      void load();
    },
  );
  onMounted(load);
  onScopeDispose(() => {
    requestId++;
  });
  return { tags, revision, loading, error, load, accept };
}

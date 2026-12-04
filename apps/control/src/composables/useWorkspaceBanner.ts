import { computed, onMounted, onScopeDispose, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../stores/admin";
import { compressImageForUpload } from "../utils/imageCompression";

const endpoint = "/api/admin/workspace-home/banner";

export function useWorkspaceBanner() {
  const store = useAdminStore();
  const { t } = useI18n();
  const canCustomize = computed(() => Boolean(store.user.id) && !store.supportSession);
  const photo = ref("");
  const editorOpen = ref(false);
  const saving = ref(false);
  const error = ref("");
  const read = new AbortController();
  const write = new AbortController();

  function showPhoto(image?: Blob) {
    if (photo.value) URL.revokeObjectURL(photo.value);
    photo.value = image?.size ? URL.createObjectURL(image) : "";
  }

  onMounted(async () => {
    if (!canCustomize.value) return;
    try {
      const image: Blob = await store.request(endpoint, { signal: read.signal }, "blob");
      if (!read.signal.aborted) showPhoto(image);
    } catch {
      // The existing welcome image is also the fallback when loading fails.
    }
  });
  onScopeDispose(() => {
    read.abort();
    write.abort();
    showPhoto();
  });

  function openEditor() {
    error.value = "";
    editorOpen.value = true;
  }

  async function save(file?: File) {
    if (saving.value || !canCustomize.value) return;
    saving.value = true;
    error.value = "";
    try {
      const image = file ? await compressImageForUpload(file, "banner") : undefined;
      if (write.signal.aborted) return;
      await store.request(endpoint, {
        method: image ? "PUT" : "DELETE",
        ...(image && { body: image, headers: { "content-type": image.type } }),
        signal: write.signal,
      });
      if (write.signal.aborted) return;
      read.abort();
      showPhoto(image);
      editorOpen.value = false;
    } catch {
      if (!write.signal.aborted)
        error.value = t(file ? "mobileWorkspace.banner.uploadFailed" : "mobileWorkspace.banner.restoreFailed");
    } finally {
      saving.value = false;
    }
  }

  function selectBanner(event: Event) {
    const input = event.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = "";
    if (file) void save(file);
  }

  return { canCustomize, photo, editorOpen, saving, error, openEditor, selectBanner, restoreBanner: () => save() };
}

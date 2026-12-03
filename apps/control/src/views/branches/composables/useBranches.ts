import { computed, onMounted, onScopeDispose, ref } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import type { BranchSummary } from "../branch";

export function useBranches() {
  const { t } = useI18n();
  const store = useAdminStore();
  const branches = ref<BranchSummary[]>([]);
  const loading = ref(false),
    error = ref(""),
    query = ref("");
  const selectedId = ref("");
  let request: AbortController | undefined;
  const rows = computed(() => {
    const text = query.value.trim().toLocaleLowerCase();
    return [...branches.value]
      .sort((a, b) => b.isDefault - a.isDefault || a.name.localeCompare(b.name))
      .filter((branch) =>
        `${branch.name} ${branch.slug}`.toLocaleLowerCase().includes(text),
      );
  });
  const columns = computed(() => [
    { key: "name", label: t("branches.name"), width: 2 },
    { key: "isActive", label: t("branches.status"), width: 1 },
  ]);
  async function load() {
    request?.abort();
    const controller = new AbortController();
    request = controller;
    loading.value = true;
    error.value = "";
    try {
      const result = await store.request("/api/admin/branches", {
        signal: controller.signal,
      });
      if (!controller.signal.aborted) branches.value = result.branches;
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value =
          cause instanceof Error ? cause.message : t("branches.loadFailed");
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }
  onMounted(load);
  function updateBranch(branch: BranchSummary) {
    const index = branches.value.findIndex((row) => row.id === branch.id);
    if (index !== -1) branches.value[index] = branch;
  }
  onScopeDispose(() => request?.abort());
  return {
    t,
    loading,
    error,
    query,
    rows,
    columns,
    selectedId,
    load,
    updateBranch,
  };
}

import { computed, onBeforeUnmount, onMounted, ref, watch } from "vue";
import type { useQrDesignStore } from "../stores/qrDesigns";
import { useDefaultBranchFilter } from "./useDefaultBranchFilter";

export function useTableManagementList(store: ReturnType<typeof useQrDesignStore>) {
  const query = ref(""), selectedBranchId = useDefaultBranchFilter(), selectedGroupId = ref(""), loadError = ref("");
  let timer: ReturnType<typeof setTimeout> | undefined, version = 0;
  const matchesBranch = (id: string) => !selectedBranchId.value || id === selectedBranchId.value;
  const visibleGroups = computed(() => store.groups.filter(group => matchesBranch(group.branchId)));
  const branchTableCount = computed(() => visibleGroups.value.reduce((sum, group) => sum + group.tableCount, 0));
  const tableCount = computed(() => selectedGroupId.value
    ? store.groups.find(group => group.id === selectedGroupId.value)?.tableCount ?? 0 : branchTableCount.value);
  const filteredTables = computed(() => store.tablePaging ? store.tables : []);
  const page = computed(() => store.tablePaging?.page ?? 1);
  const hasMore = computed(() => store.tablePaging?.hasMore ?? false);
  async function loadPage(next = 1, refreshMetadata = false) {
    clearTimeout(timer);
    const current = ++version;
    loadError.value = "";
    try {
      await store.loadTablePage({ query: query.value.trim(), branchId: selectedBranchId.value, groupId: selectedGroupId.value }, next, refreshMetadata);
    } catch (cause) {
      if (current === version) loadError.value = cause instanceof Error ? cause.message : "Could not load tables";
    }
  }
  const loadTables = () => loadPage(1, true);
  watch(selectedBranchId, () => { selectedGroupId.value = ""; });
  watch([selectedBranchId, selectedGroupId], () => { void loadPage(); });
  watch(query, () => { clearTimeout(timer); timer = setTimeout(() => void loadPage(), 500); });
  onMounted(loadTables);
  onBeforeUnmount(() => { clearTimeout(timer); version++; });
  return { query, selectedBranchId, selectedGroupId, loadError, visibleGroups, branchTableCount, tableCount,
    filteredTables, matchesBranch, page, hasMore, loadPage, loadTables };
}

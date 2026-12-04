import { ref, watch } from "vue";
import { useAdminStore } from "../stores/admin";

// A default is an initial filter, not an access boundary. Page filters may
// explicitly select All branches until the user switches the sidebar default.
export function useDefaultBranchFilter(initial?: string) {
  const store = useAdminStore();
  const branch = ref((initial ?? store.defaultBranchId) || "");
  watch(() => store.defaultBranchId, value => { branch.value = value || ""; });
  return branch;
}

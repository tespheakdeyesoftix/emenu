import { computed, onMounted, onUnmounted, ref, watch, type Ref } from "vue";
import { useRoute } from "vue-router";
import type { WorkspaceHome } from "../../../../shared/workspaceHome";
import { useAdminStore } from "../stores/admin";
import { mobileWorkspaceRoutes } from "../utils/mobileWorkspace";

export function useWorkspaceHome(isMobile: Readonly<Ref<boolean>>) {
  const store = useAdminStore();
  const route = useRoute();
  const branchId = computed(() =>
    store.preferredBranchId(store.workspaceBranches),
  );
  const scope = computed(() =>
    isMobile.value && store.loaded && branchId.value
      ? JSON.stringify([store.business.id, store.user.id, branchId.value, store.accessibleControlPages])
      : "",
  );
  const includeActivity = computed(() => route.name === mobileWorkspaceRoutes.notifications);
  const summary = ref<WorkspaceHome>();
  const loading = ref(false);
  const failed = ref(false);
  const revision = ref(0);
  const total = computed(() =>
    Object.values(summary.value?.counts ?? {}).reduce((sum, count) => sum + count, 0),
  );

  watch(
    [scope, () => route.name, revision],
    async ([currentScope], [previousScope], onCleanup) => {
      if (currentScope !== previousScope) summary.value = undefined;
      failed.value = false;
      loading.value = Boolean(currentScope);
      if (!currentScope) return;

      const branch = branchId.value;
      const request = new AbortController();
      onCleanup(() => request.abort());
      try {
        const query = new URLSearchParams({ branchId: branch });
        if (includeActivity.value) query.set("includeActivity", "1");
        const home: WorkspaceHome = await store.request(
          `/api/admin/workspace-home?${query}`,
          {
            signal: AbortSignal.any([
              request.signal,
              AbortSignal.timeout(12_000),
            ]),
          },
        );
        if (!request.signal.aborted && currentScope === scope.value)
          summary.value = home;
      } catch {
        if (!request.signal.aborted) failed.value = true;
      } finally {
        if (!request.signal.aborted) loading.value = false;
      }
    },
    { immediate: true },
  );

  function retry() {
    revision.value++;
  }

  function refreshVisible() {
    if (scope.value && document.visibilityState === "visible" && !loading.value)
      retry();
  }

  let refreshTimer: number;
  onMounted(() => {
    refreshTimer = window.setInterval(refreshVisible, 45_000);
    document.addEventListener("visibilitychange", refreshVisible);
  });
  onUnmounted(() => {
    window.clearInterval(refreshTimer);
    document.removeEventListener("visibilitychange", refreshVisible);
  });

  return { branchId, summary, loading, failed, total, retry };
}

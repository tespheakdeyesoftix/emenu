import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  useId,
  watch,
} from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../stores/admin";

export function useWorkspaceBranchChooser() {
  const store = useAdminStore();
  const { t } = useI18n();
  const id = useId();
  const triggerId = `branch-chooser-${id}`;
  const panelId = `${triggerId}-panel`;
  const titleId = `${triggerId}-title`;
  const open = ref(false),
    query = ref(""),
    savingId = ref("");
  const media = window.matchMedia("(max-width: 1023px)");
  const mobile = ref(media.matches);
  const canChoose = computed(
    () => store.loaded && store.workspaceBranches.length > 1,
  );
  const selected = computed(
    () =>
      store.workspaceBranches.find(
        (branch) => branch.id === store.defaultBranchId,
      ) || store.workspaceBranches[0],
  );
  const filtered = computed(() => {
    const text = query.value.trim().toLocaleLowerCase();
    return store.workspaceBranches.filter(
      (branch) =>
        !text ||
        `${branch.name} ${branch.address || ""}`
          .toLocaleLowerCase()
          .includes(text),
    );
  });
  function show() {
    query.value = "";
    store.branchPreferenceError = "";
    open.value = true;
  }
  function close() {
    open.value = false;
  }
  function setDesktopOpen(value: boolean) {
    if (!mobile.value) open.value = value;
  }
  async function restoreFocus() {
    await nextTick();
    if (!open.value) document.getElementById(triggerId)?.focus();
  }
  async function select(branchId: string) {
    if (store.branchPreferenceSaving) return;
    if (branchId === store.defaultBranchId) {
      close();
      return;
    }
    savingId.value = branchId;
    try {
      await store.saveDefaultBranch(branchId);
      if (!store.branchPreferenceError) close();
    } finally {
      savingId.value = "";
    }
  }
  function updateLayout(event: MediaQueryListEvent) {
    mobile.value = event.matches;
    close();
  }
  onMounted(() => media.addEventListener("change", updateLayout));
  onBeforeUnmount(() => media.removeEventListener("change", updateLayout));
  watch(canChoose, (value) => {
    if (!value) close();
  });
  return {
    t,
    store,
    canChoose,
    selected,
    filtered,
    open,
    mobile,
    query,
    savingId,
    triggerId,
    panelId,
    titleId,
    show,
    close,
    setDesktopOpen,
    restoreFocus,
    select,
  };
}
export type WorkspaceBranchChooser = ReturnType<
  typeof useWorkspaceBranchChooser
>;

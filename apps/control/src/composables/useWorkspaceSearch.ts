import { computed, nextTick, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import { useRouter } from "vue-router";
import { toast, useKeyboardShortcut } from "frappe-ui";
import {
  readWorkspaceHistory,
  rememberWorkspaceCommand,
  workspaceCommandGroups,
  workspaceHistoryKey,
} from "../commands/workspaceCommandHistory";
import { useAdminStore } from "../stores/admin";
import { useWorkspaceCommandStore } from "../stores/workspaceCommands";
import { isMobileWorkspace, mobileOverviewPath, mobileWorkspaceRoutes } from "../utils/mobileWorkspace";
import {
  buildWorkspaceCommands,
  workspaceSearchText,
  type WorkspaceAction,
} from "../commands/workspaceCommands";

export function useWorkspaceSearch() {
  const store = useAdminStore();
  const dispatcher = useWorkspaceCommandStore();
  const router = useRouter();
  const { t, locale } = useI18n();
  const open = ref(false);
  const query = ref("");
  const history = ref<string[]>([]);
  const historyKey = computed(() =>
    store.business.id && store.user.id
      ? workspaceHistoryKey(store.business.id, store.user.id)
      : "",
  );
  watch(
    historyKey,
    (key) => {
      try {
        history.value = key
          ? readWorkspaceHistory(window.localStorage, key)
          : [];
      } catch {
        history.value = [];
      }
    },
    { immediate: true },
  );
  function remember(id: string) {
    history.value = rememberWorkspaceCommand(history.value, id);
    try {
      if (historyKey.value)
        window.localStorage.setItem(
          historyKey.value,
          JSON.stringify(history.value),
        );
    } catch {
      /* Search still works when browser storage is unavailable. */
    }
  }
  const text = computed(
    () => workspaceSearchText[locale.value === "km" ? "km" : "en"],
  );
  const commands = computed(() =>
    !store.loaded
      ? []
      : buildWorkspaceCommands(
          {
            pages: store.accessibleControlPages,
            readOnly: store.isReadOnly,
            role: store.role,
            canManageBookings: store.workspaceCapabilities.canManageBookings,
          },
          (page) => t(`nav.${page}`),
          locale.value,
        ),
  );
  const groups = computed(() =>
    workspaceCommandGroups(
      commands.value,
      history.value,
      query.value,
      text.value,
    ),
  );
  async function show() {
    if (isMobileWorkspace()) {
      await router.push({ name: mobileWorkspaceRoutes.search });
      return;
    }
    if (!commands.value.length) return;
    query.value = "";
    await nextTick();
    open.value = true;
  }
  useKeyboardShortcut({
    combo: "Mod+K",
    description: "Search workspace",
    allowInInput: true,
    handler: () => {
      void show();
    },
    enabled: () => store.loaded && !open.value,
  });
  watch(
    () => store.loaded,
    (loaded) => {
      if (!loaded) open.value = false;
    },
  );
  async function select(id: unknown) {
    if (typeof id !== "string") return;
    const selected = commands.value.find((command) => command.id === id);
    if (!selected) return;
    const destination = selected.page === "overview" && isMobileWorkspace() ? mobileOverviewPath : selected.path;
    dispatcher.pending = null;
    try {
      const failure = await router.push(destination);
      if (failure && router.currentRoute.value.path !== destination) return;
      // Router guards refresh workspace access. Recheck before opening a form.
      const current = commands.value.find((command) => command.id === id);
      if (!current || router.currentRoute.value.path !== destination) return;
      remember(id);
      if (!current.action) return;
      dispatcher.pending = {
        page: current.page,
        action: current.action as WorkspaceAction,
        businessId: store.business.id,
        userId: store.user.id,
      };
    } catch {
      toast.error(text.value.unavailable);
    }
  }
  watch(() => router.currentRoute.value.name, (name) => {
    if (name === mobileWorkspaceRoutes.search) query.value = "";
  });
  watch(
    () => router.currentRoute.value.path,
    () => {
      dispatcher.pending = null;
    },
  );
  return { open, query, text, groups, commands, show, select };
}

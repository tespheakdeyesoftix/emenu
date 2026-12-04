import { computed, ref, watch, type Ref } from "vue";
import type { WorkspaceCommand } from "../commands/workspaceCommands";
import { useAdminStore } from "../stores/admin";

const shortcutLimit = 10;

export function useWorkspaceHomeShortcuts(
  commands: Readonly<Ref<WorkspaceCommand[]>>,
) {
  const store = useAdminStore();
  const ids = ref<string[]>([]);
  const storageKey = computed(() =>
    store.business.id && store.user.id
      ? `emenu:home-shortcuts:v1:${encodeURIComponent(store.business.id)}:${encodeURIComponent(store.user.id)}`
      : "",
  );
  const pages = computed(
    () =>
      new Map(
        commands.value
          .filter((command) => !command.action)
          .map((command) => [command.id, command]),
      ),
  );
  const pinned = computed(() =>
    ids.value.flatMap((id) => {
      const command = pages.value.get(id);
      return command ? [command] : [];
    }),
  );

  watch(
    storageKey,
    (key) => {
      ids.value = [];
      if (!key) return;
      try {
        const saved: unknown = JSON.parse(localStorage.getItem(key) || "[]");
        if (Array.isArray(saved)) {
          ids.value = [
            ...new Set(
              saved.filter(
                (id): id is string => typeof id === "string" && id.length < 100,
              ),
            ),
          ].slice(0, shortcutLimit);
        }
      } catch {
        // Pinned shortcuts are still available for the current session.
      }
    },
    { immediate: true },
  );

  function isPinned(id: string) {
    return pinned.value.some((command) => command.id === id);
  }

  function toggle(id: string) {
    if (!pages.value.has(id)) return;
    const visibleIds = pinned.value.map((command) => command.id);
    if (visibleIds.includes(id)) {
      ids.value = visibleIds.filter((value) => value !== id);
    } else {
      if (visibleIds.length >= shortcutLimit) return "limit";
      ids.value = [...visibleIds, id];
    }
    try {
      if (storageKey.value)
        localStorage.setItem(storageKey.value, JSON.stringify(ids.value));
    } catch {
      // Keep the change for this session when storage is unavailable.
    }
  }

  return { pinned, isPinned, toggle, limit: shortcutLimit };
}

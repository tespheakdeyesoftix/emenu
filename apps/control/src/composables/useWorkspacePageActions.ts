import { nextTick, onMounted, ref, watch } from "vue";
import { useRoute } from "vue-router";
import { useI18n } from "vue-i18n";
import { toast } from "frappe-ui";
import { useAdminStore } from "../stores/admin";
import { useWorkspaceCommandStore } from "../stores/workspaceCommands";
import {
  workspaceSearchText,
  type WorkspaceAction,
} from "../commands/workspaceCommands";
import type { ControlPage } from "../../../../shared/controlPages";

/** Wait for the destination's data and refs, then consume the action once. */
export function useWorkspacePageActions(
  page: ControlPage,
  actions: Partial<Record<WorkspaceAction, () => unknown | Promise<unknown>>>,
  ready: () => boolean = () => true,
) {
  const commands = useWorkspaceCommandStore();
  const store = useAdminStore();
  const route = useRoute();
  const { locale } = useI18n();
  const mounted = ref(false);
  onMounted(async () => {
    await nextTick();
    mounted.value = true;
  });
  watch(
    () => [commands.pending, ready(), mounted.value] as const,
    async ([pending, isReady, isMounted]) => {
      if (!pending || pending.page !== page || !isReady || !isMounted) return;
      commands.pending = null;
      const readAction =
        pending.action === "sale-columns" || pending.action === "export-sales";
      if (
        !store.canAccessPage(page) ||
        (store.isReadOnly && !readAction) ||
        pending.businessId !== store.business.id ||
        pending.userId !== store.user.id ||
        route.name !== page
      )
        return;
      try {
        const handler = actions[pending.action];
        if (!handler || (await handler()) === false)
          throw new Error("unavailable");
      } catch {
        toast.error(
          workspaceSearchText[locale.value === "km" ? "km" : "en"].unavailable,
        );
      }
    },
    { flush: "post" },
  );
}

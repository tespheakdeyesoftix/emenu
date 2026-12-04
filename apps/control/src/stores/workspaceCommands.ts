import { defineStore } from "pinia";
import type { ControlPage } from "../../../../shared/controlPages";
import type { WorkspaceAction } from "../commands/workspaceCommands";

export const useWorkspaceCommandStore = defineStore("workspaceCommands", {
  state: () => ({
    pending: null as null | {
      page: ControlPage;
      action: WorkspaceAction;
      businessId: string;
      userId: string;
    },
  }),
});

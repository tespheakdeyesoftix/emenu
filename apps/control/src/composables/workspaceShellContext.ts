import { inject, type ComputedRef, type InjectionKey, type Ref } from "vue";
import type { ControlModule } from "../../../../shared/controlNavigation";
import type { useWorkspaceSearch } from "./useWorkspaceSearch";
import type { useWorkspaceHome } from "./useWorkspaceHome";
import type { useWorkspaceHomeShortcuts } from "./useWorkspaceHomeShortcuts";

type AccountDetails = {
  name: string;
  email: string;
  role: string;
  initials: string;
  planName: string;
  expiresOn: string | null;
  signingOut: boolean;
};

type WorkspaceShell = {
  isMobile: Readonly<Ref<boolean>>;
  search: ReturnType<typeof useWorkspaceSearch>;
  home: ReturnType<typeof useWorkspaceHome>;
  shortcuts: ReturnType<typeof useWorkspaceHomeShortcuts>;
  account: ComputedRef<AccountDetails>;
  manageModule: ComputedRef<ControlModule | undefined>;
  openPasswordDialog: () => void;
  signOut: () => Promise<void>;
};

export const workspaceShellKey: InjectionKey<WorkspaceShell> =
  Symbol("workspaceShell");

export function useWorkspaceShell() {
  return inject(workspaceShellKey)!;
}

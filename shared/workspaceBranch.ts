export type WorkspaceBranch = {
  id: string;
  name: string;
  isDefault: number;
  address?: string;
};
export type WorkspaceBranchSelection = {
  branches: WorkspaceBranch[];
  defaultBranchId: string;
};

// Callers pass only branches eligible for their workflow. Never use a saved
// preference to add branches to that set or overwrite a saved transaction.
export function preferredBranchId(
  branches: readonly {
    id: string;
    isDefault?: number | boolean;
    is_default?: number | boolean;
  }[],
  preferred: string,
) {
  return (
    branches.find((branch) => branch.id === preferred)?.id ||
    branches.find((branch) => branch.isDefault || branch.is_default)?.id ||
    branches[0]?.id ||
    ""
  );
}

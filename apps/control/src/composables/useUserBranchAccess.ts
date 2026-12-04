import { computed, ref, type Ref } from "vue";

type BranchDraft = { branch_ids: string[]; profile_ids: string[] };
type BranchChoice = { id: string; name: string; is_active: number };
type ProfileChoice = { id: string; branch_id?: string };

export function useUserBranchAccess<
  T extends BranchDraft,
  P extends ProfileChoice,
>(draft: Ref<T | null>, profiles: Ref<P[]>) {
  const branches = ref<BranchChoice[]>([]);
  const eligibleProfiles = computed(() =>
    profiles.value.filter(
      (profile) =>
        !profile.branch_id ||
        draft.value?.branch_ids.includes(profile.branch_id),
    ),
  );
  const hasActiveBranch = computed(() =>
    branches.value.some(
      (branch) =>
        branch.is_active && draft.value?.branch_ids.includes(branch.id),
    ),
  );
  function initialBranchIds(saved?: string[]) {
    return saved
      ? [...saved]
      : branches.value
          .filter((branch) => branch.is_active)
          .map((branch) => branch.id);
  }
  function toggleBranch(id: string, enabled: boolean) {
    if (!draft.value) return;
    draft.value.branch_ids = enabled
      ? [...new Set([...draft.value.branch_ids, id])]
      : draft.value.branch_ids.filter((value) => value !== id);
    draft.value.profile_ids = draft.value.profile_ids.filter((id) =>
      eligibleProfiles.value.some((profile) => profile.id === id),
    );
  }
  return {
    branches,
    eligibleProfiles,
    hasActiveBranch,
    initialBranchIds,
    toggleBranch,
  };
}

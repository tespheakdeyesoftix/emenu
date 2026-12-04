import { computed, onMounted, onScopeDispose, reactive, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import type {
  EmployeeOptions,
  EmployeeProfile,
  EmployeeReference,
} from "../../../../../shared/employees";
import { compressImageForUpload } from "../../utils/imageCompression";
import {
  employeeEndpoint,
  employeeError,
  jsonRequest,
  useEmployeeClient,
} from "./employeeClient";

export function useEmployeeProfile(
  profile: EmployeeProfile | null,
  options: EmployeeOptions,
  onChange: () => void,
  onClose: () => void,
) {
  const { t, locale } = useI18n();
  const client = useEmployeeClient();
  const id = ref(profile?.id ?? "");
  const revision = ref(profile?.revision ?? "");
  const branchChoices = options.branches.filter(
    (branch) => branch.isActive || profile?.branchIds.includes(branch.id),
  );
  const initialBranches =
    profile?.branchIds ??
    (branchChoices.length === 1 ? [branchChoices[0].id] : []);
  const draft = reactive({
    employeeCode: profile?.employeeCode ?? "",
    employeeName: profile?.employeeName ?? "",
    branchIds: [...initialBranches],
    primaryBranchId: profile
      ? (profile.primaryBranchId ?? "")
      : (initialBranches[0] ?? ""),
    dateOfBirth: profile?.dateOfBirth ?? "",
    gender: profile?.gender ?? "",
    phoneNumber1: profile?.phoneNumber1 ?? "",
    phoneNumber2: profile?.phoneNumber2 ?? "",
    emailAddress: profile?.emailAddress ?? "",
    address: profile?.address ?? "",
    departmentId: profile?.departmentId ?? "",
    positionId: profile?.positionId ?? "",
    employmentTypeId: profile?.employmentTypeId ?? "",
    joinDate: profile?.joinDate ?? "",
    status: profile?.status ?? "active",
    separationDate: profile?.separationDate ?? "",
    separationReasonId: profile?.separationReasonId ?? "",
    separationNote: profile?.separationNote ?? "",
    emergencyContacts: (profile?.emergencyContacts ?? []).map((contact) => ({
      ...contact,
      relationship: contact.relationship ?? "",
      alternatePhone: contact.alternatePhone ?? "",
      email: contact.email ?? "",
      note: contact.note ?? "",
    })),
    note: profile?.note ?? "",
  });
  const canEdit = computed(
    () => !client.store.isReadOnly && (profile?.canEdit ?? true),
  );
  const basicSalary = ref("");
  const basicSalaryCurrency = computed(() => client.store.business.currency);
  const saving = ref(false);
  const formError = ref("");
  const photoError = ref("");
  const selectedManager = ref<EmployeeReference | null>(
    profile?.reportsTo ?? null,
  );
  const managerChanged = ref(false);
  const managerQuery = ref("");
  const managerMatches = ref<EmployeeReference[]>([]);
  const managerLoading = ref(false);
  const photoURL = ref("");
  const hasPhoto = ref(Boolean(profile?.hasPhoto));
  const pendingPhoto = ref<Blob>();
  const removePhoto = ref(false);
  let photoPreview = "";
  let managerRequest: AbortController | undefined;
  const controller = new AbortController();
  const previewURL = computed(() => (removePhoto.value ? "" : photoURL.value));
  const managerOptions = computed(() => {
    const matches = new Map(
      managerMatches.value.map((employee) => [employee.id, employee]),
    );
    if (selectedManager.value)
      matches.set(selectedManager.value.id, selectedManager.value);
    matches.delete(id.value);
    return [
      { label: t("employee.unassigned"), value: "" },
      ...[...matches.values()].map((option) => ({
        value: option.id,
        label: `${option.name} · ${option.code}`,
      })),
    ];
  });

  function setBranch(id: string, checked: boolean) {
    draft.branchIds = checked
      ? [...draft.branchIds, id]
      : draft.branchIds.filter((branch) => branch !== id);
    if (!draft.branchIds.includes(draft.primaryBranchId))
      draft.primaryBranchId =
        draft.branchIds.length === 1 ? draft.branchIds[0] : "";
  }

  function setManager(value: string | number | null | undefined) {
    if (value === selectedManager.value?.id) return;
    selectedManager.value =
      managerMatches.value.find((employee) => employee.id === value) ?? null;
    managerChanged.value = true;
  }

  watch(
    managerQuery,
    (query, _, onCleanup) => {
      managerRequest?.abort();
      const request = new AbortController();
      managerRequest = request;
      managerLoading.value = true;
      const timer = setTimeout(
        async () => {
          try {
            const result = await client.references(query, request.signal);
            if (!request.signal.aborted)
              managerMatches.value = result.employees;
          } catch (error) {
            if (!request.signal.aborted)
              formError.value = employeeError(
                error,
                t("employee.loadFailed"),
                locale.value,
              );
          } finally {
            if (!request.signal.aborted) managerLoading.value = false;
          }
        },
        query ? 200 : 0,
      );
      onCleanup(() => {
        clearTimeout(timer);
        request.abort();
      });
    },
    { immediate: canEdit.value },
  );

  function setPreview(image?: Blob) {
    if (photoPreview) URL.revokeObjectURL(photoPreview);
    photoPreview = image?.size ? URL.createObjectURL(image) : "";
    photoURL.value = photoPreview;
  }

  onMounted(async () => {
    if (!hasPhoto.value) return;
    try {
      const result = await client.photo(id.value, controller.signal);
      if (!controller.signal.aborted && !pendingPhoto.value) setPreview(result);
    } catch (error) {
      if (!controller.signal.aborted)
        photoError.value = employeeError(
          error,
          t("employee.photoLoadFailed"),
          locale.value,
        );
    }
  });
  onScopeDispose(() => {
    controller.abort();
    managerRequest?.abort();
    setPreview();
  });

  async function selectPhoto(event: Event) {
    const input = event.target as HTMLInputElement;
    const file = input.files?.[0];
    input.value = "";
    if (!file || saving.value) return;
    photoError.value = "";
    saving.value = true;
    try {
      const image = await compressImageForUpload(file);
      if (controller.signal.aborted) return;
      pendingPhoto.value = image;
      removePhoto.value = false;
      setPreview(image);
    } catch {
      photoError.value = t("employee.photoInvalid");
    } finally {
      saving.value = false;
    }
  }

  function markPhotoForRemoval() {
    pendingPhoto.value = undefined;
    removePhoto.value = hasPhoto.value;
    setPreview();
  }

  async function save() {
    if (!canEdit.value || saving.value) return;
    formError.value = "";
    photoError.value = "";
    saving.value = true;
    try {
      const endpoint = id.value
        ? `${employeeEndpoint}/${id.value}`
        : employeeEndpoint;
      const result = await client.store.request(
        endpoint,
        jsonRequest(id.value ? "PATCH" : "POST", {
          ...draft,
          ...(!id.value &&
            basicSalary.value !== "" && {
              basicSalary: Number(basicSalary.value),
              basicSalaryCurrency: basicSalaryCurrency.value,
            }),
          revision: revision.value || undefined,
          ...(managerChanged.value && {
            reportsToEmployeeId: selectedManager.value?.id ?? null,
          }),
        }),
      );
      id.value = result.id;
      revision.value = result.revision;
      onChange();
      if (pendingPhoto.value || removePhoto.value) {
        try {
          const photo = pendingPhoto.value;
          await client.store.request(
            `${employeeEndpoint}/${id.value}/photo?revision=${revision.value}`,
            photo
              ? {
                  method: "PUT",
                  body: photo,
                  headers: { "content-type": photo.type },
                }
              : { method: "DELETE" },
          );
        } catch {
          photoError.value = t("employee.photoSaveFailed");
          return;
        }
      }
      onClose();
    } catch (error) {
      formError.value = employeeError(
        error,
        t("employee.saveFailed"),
        locale.value,
      );
    } finally {
      saving.value = false;
    }
  }

  return {
    client,
    draft,
    basicSalary,
    basicSalaryCurrency,
    id,
    branchChoices,
    canEdit,
    saving,
    formError,
    photoError,
    selectedManager,
    managerQuery,
    managerOptions,
    managerLoading,
    previewURL,
    hasPhoto,
    removePhoto,
    setBranch,
    setManager,
    selectPhoto,
    markPhotoForRemoval,
    save,
  };
}

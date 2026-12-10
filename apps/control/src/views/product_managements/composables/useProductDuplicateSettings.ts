import { computed, ref, watch } from "vue";
import { useAdminStore } from "../../../stores/admin";
import {
  defaultProductCopyFields,
  productDuplicateFields,
  readProductCopyFields,
  validProductCopyFields,
} from "../productDuplication";
export function useProductDuplicateSettings() {
  const store = useAdminStore();
  const key = computed(
    () => `product-duplicate-settings-v1:${store.business.id}:${store.user.id}`,
  );
  function read() {
    try {
      return readProductCopyFields(localStorage, key.value);
    } catch {
      return defaultProductCopyFields();
    }
  }
  const copyFields = ref(read()),
    draftFields = ref<string[]>([]),
    open = ref(false),
    storageError = ref(false);
  watch(key, () => {
    copyFields.value = read();
    open.value = false;
  });
  const groups = computed(() =>
    ["details", "prices", "modifiers", "presentation", "pos"].map((id) => ({
      id,
      fields: productDuplicateFields.filter((field) => field.group === id),
    })),
  );
  function show() {
    draftFields.value = [...copyFields.value];
    storageError.value = false;
    open.value = true;
  }
  function toggle(field: string, copy: boolean) {
    draftFields.value = copy
      ? [...new Set([...draftFields.value, field])]
      : draftFields.value.filter((key) => key !== field);
  }
  function save() {
    const selected = validProductCopyFields(draftFields.value) || [];
    try {
      localStorage.setItem(key.value, JSON.stringify(selected));
      copyFields.value = selected;
      storageError.value = false;
      open.value = false;
    } catch {
      storageError.value = true;
    }
  }
  function setAll(copy: boolean) {
    draftFields.value = copy
      ? productDuplicateFields.map((field) => field.key)
      : [];
  }
  return {
    copyFields,
    draftFields,
    open,
    storageError,
    groups,
    show,
    toggle,
    save,
    setAll,
  };
}

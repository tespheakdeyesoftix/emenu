import { computed, ref, watch, type Ref } from "vue";
import { useI18n } from "vue-i18n";
import { useAdminStore } from "../../../stores/admin";
import type { ProductOptions, ProductRow } from "../types";
import type { TreeKey, TreeNode } from "frappe-ui";
import { productBulkFields } from "../../../../../../shared/productBulkEdit";

export type ProductBulkEditRow = {
  key: number;
  field: string;
  value: string | boolean;
};

export function useProductBulkActions(
  products: Ref<ProductRow[]>,
  options: Ref<ProductOptions>,
  reload: () => Promise<void>,
) {
  const store = useAdminStore(),
    { t } = useI18n();
  const selectedIds = ref<string[]>([]),
    action = ref(""),
    targetIds = ref<string[]>([]),
    search = ref(""),
    busy = ref(false),
    error = ref(""),
    message = ref("");
  const expanded = ref<TreeKey[]>([]);

  let nextEditKey = 0;
  const blankEdit = (): ProductBulkEditRow => ({
    key: ++nextEditKey,
    field: "",
    value: "",
  });
  const editRows = ref<ProductBulkEditRow[]>([blankEdit()]);
  function fieldMetadata(row: ProductBulkEditRow) {
    return productBulkFields.find((item) => item.field === row.field);
  }
  function setEditField(row: ProductBulkEditRow, field: string) {
    row.field = field;
    const metadata = fieldMetadata(row);
    row.value =
      metadata?.type === "boolean"
        ? false
        : metadata?.type === "select"
          ? (metadata.options?.[0]?.value ?? "")
          : "";
  }
  function fieldOptions(row: ProductBulkEditRow) {
    return productBulkFields
      .filter(
        (item) =>
          !editRows.value.some(
            (other) => other !== row && other.field === item.field,
          ),
      )
      .map((item) => ({
        value: item.field,
        label: t(item.label ?? "productBulkEdit.fields." + item.field),
      }));
  }
  const categoryLinks = computed(() =>
    options.value.categories.map((category) => {
      const path = [category.nameKm || category.name],
        seen = new Set([category.id]);
      let parent = category.parentId;
      while (parent && !seen.has(parent)) {
        seen.add(parent);
        const next = options.value.categories.find(
          (item) => item.id === parent,
        );
        if (!next) break;
        path.unshift(next.nameKm || next.name);
        parent = next.parentId;
      }
      return { value: category.id, label: path.join(" / ") };
    }),
  );
  const revenueLinks = computed(() =>
    options.value.revenueGroups
      .filter((group) => group.enabled)
      .map((group) => ({ value: group.id, label: group.name })),
  );
  function linkOptions(row: ProductBulkEditRow) {
    return fieldMetadata(row)?.source === "categories"
      ? categoryLinks.value
      : revenueLinks.value;
  }
  function valueOptions(row: ProductBulkEditRow) {
    return (fieldMetadata(row)?.options ?? []).map((option) => ({
      value: option.value,
      label: t(option.label),
    }));
  }
  function validEdit(row: ProductBulkEditRow) {
    const field = fieldMetadata(row);
    if (!field) return false;
    const value = row.value;
    if (field.type === "boolean") return typeof value === "boolean";
    if (field.type === "select")
      return Boolean(field.options?.some((option) => option.value === value));
    if (field.type === "number")
      return value === ""
        ? Boolean(field.nullable)
        : Number.isFinite(Number(value)) &&
            (!field.integer || Number.isSafeInteger(Number(value))) &&
            Number(value) >= (field.min ?? -Infinity) &&
            Number(value) <= (field.max ?? Infinity);
    return (
      (!field.required || String(value).trim().length > 0) &&
      String(value).length <= (field.maxLength ?? 80)
    );
  }
  const canEdit = computed(
    () =>
      editRows.value.length > 0 &&
      editRows.value.every(validEdit) &&
      new Set(editRows.value.map((row) => row.field)).size ===
        editRows.value.length,
  );
  const canAddEdit = computed(
    () => editRows.value.length < productBulkFields.length,
  );
  function addEdit() {
    if (canAddEdit.value) editRows.value.push(blankEdit());
  }
  function removeEdit(key: number) {
    if (editRows.value.length > 1)
      editRows.value = editRows.value.filter((row) => row.key !== key);
  }
  watch(products, () => (selectedIds.value = []));
  const title = computed(() => t("productBulk." + action.value));
  const actionOptions = computed(() =>
    [
      "delete",
      "assign-printer",
      "remove-printer",
      "assign-menu",
      "remove-menu",
      "bulk-edit",
    ].map((value) => ({
      label: t("productBulk." + value),
      icon:
        value === "bulk-edit"
          ? "lucide-square-pen"
          : value === "delete"
            ? "lucide-trash-2"
            : value === "assign-menu" || value === "remove-menu"
              ? "lucide-list-tree"
              : "lucide-printer",
      onClick: () => open(value),
    })),
  );
  function open(value: string) {
    action.value = value;
    targetIds.value = [];
    search.value = "";
    error.value = "";
    message.value = "";
    editRows.value = [blankEdit()];
    expanded.value = options.value.menus.map((m) => m.id);
  }
  function close() {
    if (!busy.value) action.value = "";
  }
  function toggle(id: string, checked: boolean) {
    targetIds.value = checked
      ? [...new Set([...targetIds.value, id])]
      : targetIds.value.filter((value) => value !== id);
  }
  const printers = computed(() =>
    options.value.printers.filter((p) =>
      p.name.toLowerCase().includes(search.value.toLowerCase()),
    ),
  );
  const menuNodes = computed<TreeNode[]>(() => {
    const term = search.value.toLowerCase();
    const visit = (parent: string | null, seen: Set<string>): TreeNode[] =>
      options.value.menus
        .filter((m) => m.parentId === parent && !seen.has(m.id))
        .flatMap((m) => {
          const children = visit(m.id, new Set([...seen, m.id]));
          return !term || m.name.toLowerCase().includes(term) || children.length
            ? [{ key: m.id, label: m.name, children }]
            : [];
        });
    return visit(null, new Set());
  });
  async function submit() {
    if (busy.value || !selectedIds.value.length || store.isReadOnly) return;
    if (action.value === "bulk-edit" && !canEdit.value) return;
    busy.value = true;
    error.value = "";
    try {
      const result = await store.request("/api/admin/products/bulk-actions", {
        method: "POST",
        body: JSON.stringify({
          action: action.value,
          productIds: [...selectedIds.value],
          targetIds: [...targetIds.value],
          ...(action.value === "bulk-edit"
            ? {
                changes: editRows.value.map((row) => ({
                  field: row.field,
                  value:
                    fieldMetadata(row)?.type === "number"
                      ? row.value === ""
                        ? null
                        : Number(row.value)
                      : row.value,
                })),
              }
            : {}),
        }),
      });
      message.value =
        action.value === "delete"
          ? t("productBulk.deleted", {
              hard: result.deletedIds.length,
              soft: result.softDeletedIds.length,
            })
          : t("productBulk.updated", { count: selectedIds.value.length });
      action.value = "";
      selectedIds.value = [];
      await reload();
    } catch (cause) {
      error.value =
        cause instanceof Error
          ? cause.message
          : t("productManagement.loadFailed");
    } finally {
      busy.value = false;
    }
  }
  return {
    editRows,
    setEditField,
    addEdit,
    removeEdit,
    canAddEdit,
    fieldMetadata,
    fieldOptions,
    linkOptions,
    valueOptions,
    canEdit,
    selectedIds,
    action,
    targetIds,
    search,
    busy,
    error,
    message,
    title,
    actionOptions,
    expanded,
    printers,
    menuNodes,
    close,
    toggle,
    submit,
  };
}

import { computed, nextTick, onMounted, onScopeDispose, ref, watch } from "vue";
import { useI18n } from "vue-i18n";
import type { SelectOption } from "frappe-ui";
import {
  employeeListSorts,
  employeeStatuses,
  type EmployeeListRow,
  type EmployeeOptions,
  type EmployeePage,
  type EmployeeProfile,
} from "../../../../../../shared/employees";
import { normalizeListColumns } from "../../../composables/useListColumnPicker";
import { useListRecordNavigation } from "../../../composables/useListRecordNavigation";
import { formatBusinessDate } from "../../../utils/salesTable";
import {
  employeeError,
  settingChoices,
  useEmployeeClient,
} from "./employeeClient";
import {
  defaultEmployeeColumns,
  defaultEmployeeFilters,
  employeeColumnKeys,
  employeeFilterLayout,
  employeeFilterOrder,
  employeeSettingFilters,
  selectedEmployeeColumns,
  type EmployeeColumnKey,
  type EmployeeFilterKey,
  type EmployeeFilters,
} from "../employeeListOptions";
import { useEmployeeExport } from "./useEmployeeExport";

export function useEmployeeList() {
  const { t, locale } = useI18n();
  const client = useEmployeeClient();
  const options = ref<EmployeeOptions>();
  const rows = ref<EmployeeListRow[]>([]);
  const pageSize = 25;
  const page = ref(1);
  const total = ref(0);
  const hasMore = ref(false);
  const appliedQuery = ref("");
  const loading = ref(true);
  const optionsLoading = ref(false);
  const error = ref("");
  const optionsError = ref("");
  const profileError = ref("");
  const opening = ref(false);
  const pendingEditId = ref("");
  const detail = ref<EmployeeProfile | null>(null);
  const editor = ref<{
    id: string;
    profile: EmployeeProfile | null;
    returnToDetail: boolean;
  } | null>(null);
  const canCreate = computed(() =>
    Boolean(options.value?.branches.some((branch) => branch.isActive)),
  );
  const filterValues = ref<EmployeeFilters>({
    ...defaultEmployeeFilters,
    branchId: client.store.defaultBranchId,
  });
  const search = ref("");
  const appliedSearch = ref("");
  let searchTimer: ReturnType<typeof setTimeout> | undefined;
  let listRequest: AbortController | undefined;
  let optionsRequest: AbortController | undefined;
  let ready = false;
  let profileRequest: AbortController | undefined;
  let disposed = false;

  const availableKeys = computed(() =>
    employeeFilterOrder.filter(
      (key) => key !== "branchId" || (options.value?.branches.length ?? 0) > 1,
    ),
  );
  const allOptions = (label: string) => [{ value: "", label: t(label) }];
  const choices = computed<
    Record<Exclude<EmployeeFilterKey, "joinDate">, SelectOption[]>
  >(() => ({
    branchId: [
      ...allOptions("employee.allBranches"),
      ...(options.value?.branches ?? []).map((branch) => ({
        value: branch.id,
        label: branch.name,
      })),
    ],
    status: [
      ...allOptions("pages.orders.allStatuses"),
      ...employeeStatuses.map((value) => ({
        value,
        label: t(`employee.counts.${value}`),
      })),
    ],
    departmentId: [
      ...allOptions("employee.allDepartments"),
      ...settingChoices(options.value?.settings.departments ?? []),
    ],
    positionId: [
      ...allOptions("employee.allPositions"),
      ...settingChoices(options.value?.settings.positions ?? []),
    ],
    employmentTypeId: [
      ...allOptions("employee.allEmploymentTypes"),
      ...settingChoices(options.value?.settings.employmentTypes ?? []),
    ],
    sort: employeeListSorts.map((value) => ({
      value,
      label: t(`employee.sort.${value}`),
    })),
  }));
  const filterRow = ref<HTMLElement | null>(null);
  const filterActions = ref<HTMLElement | null>(null);
  const rowWidth = ref(0);
  const actionWidth = ref(0);
  const media = window.matchMedia("(max-width: 767px)");
  const mobile = ref(media.matches);
  const resize = new ResizeObserver(() => {
    rowWidth.value = filterRow.value?.clientWidth ?? 0;
    actionWidth.value = filterActions.value?.getBoundingClientRect().width ?? 0;
  });
  const updateMobile = (event: MediaQueryListEvent) => {
    mobile.value = event.matches;
  };
  const inlineKeys = computed(() => {
    let remaining = rowWidth.value - actionWidth.value - 186;
    const keys: EmployeeFilterKey[] = [];
    for (const key of availableKeys.value) {
      const required = employeeFilterLayout[key].width + 10;
      if (required > remaining) break;
      keys.push(key);
      remaining -= required;
    }
    return keys;
  });
  const overflowKeys = computed(() =>
    availableKeys.value.filter((key) => !inlineKeys.value.includes(key)),
  );
  const advancedKeys = computed(() =>
    overflowKeys.value.length ? overflowKeys.value : availableKeys.value,
  );
  const activeFilter = (key: EmployeeFilterKey) =>
    key === "joinDate"
      ? filterValues.value.joinDate.length === 2
      : filterValues.value[key] !== defaultEmployeeFilters[key];
  const activeOverflowCount = computed(
    () => overflowKeys.value.filter(activeFilter).length,
  );
  const hasFilters = computed(
    () =>
      Boolean(search.value.trim()) || availableKeys.value.some(activeFilter),
  );
  const advancedOpen = ref(false);
  const advancedDraft = ref<EmployeeFilters>({ ...defaultEmployeeFilters });

  function openAdvanced() {
    advancedDraft.value = {
      ...filterValues.value,
      joinDate: [...filterValues.value.joinDate],
    };
    advancedOpen.value = true;
  }
  function restoreFilterFocus() {
    if (!advancedOpen.value)
      document.getElementById("employee-advanced-filters")?.focus();
  }
  function closeAdvanced() {
    advancedOpen.value = false;
    if (!mobile.value) void nextTick(restoreFilterFocus);
  }
  function applyAdvanced() {
    filterValues.value = advancedDraft.value;
    closeAdvanced();
  }
  function clearFilters() {
    clearTimeout(searchTimer);
    search.value = "";
    appliedSearch.value = "";
    filterValues.value = { ...defaultEmployeeFilters };
  }

  const query = computed(() => {
    const { joinDate, ...filters } = filterValues.value;
    const params = new URLSearchParams({ ...filters, q: appliedSearch.value });
    if (joinDate.length === 2) {
      params.set("joinFrom", joinDate[0]);
      params.set("joinTo", joinDate[1]);
    }
    return params.toString();
  });

  function applyPage(result: EmployeePage, params: URLSearchParams) {
    rows.value = result.employees;
    total.value = result.total;
    page.value = result.page;
    hasMore.value = result.hasMore;
    appliedQuery.value = params.toString();
  }

  const navigation = useListRecordNavigation({
    rows,
    page,
    hasMore,
    viewQuery: appliedQuery,
    loading,
    requestPage: client.directory,
    pageRows: (result) => result.employees,
    applyPage,
    unavailableMessage: () => t("employee.navigationUnavailable"),
  });

  async function loadOptions() {
    optionsRequest?.abort();
    const controller = new AbortController();
    optionsRequest = controller;
    optionsLoading.value = true;
    optionsError.value = "";
    try {
      const result = await client.options(false, controller.signal);
      if (controller.signal.aborted) return;
      options.value = result;
      if (
        result.branches.length <= 1 ||
        !result.branches.some(
          (branch) => branch.id === filterValues.value.branchId,
        )
      )
        filterValues.value.branchId = "";
    } catch (cause) {
      if (!controller.signal.aborted)
        optionsError.value = employeeError(
          cause,
          t("employee.loadFailed"),
          locale.value,
        );
    } finally {
      if (!controller.signal.aborted) optionsLoading.value = false;
    }
  }

  async function load(nextPage: number): Promise<void> {
    listRequest?.abort();
    const controller = new AbortController();
    listRequest = controller;
    const params = new URLSearchParams(query.value);
    params.set("page", String(nextPage));
    params.set("page_size", String(pageSize));
    loading.value = true;
    error.value = "";
    try {
      const result = await client.directory(params, controller.signal);
      if (controller.signal.aborted) return;
      if (result.page > 1 && !result.employees.length)
        return await load(Math.max(1, Math.ceil(result.total / pageSize)));
      applyPage(result, params);
    } catch (cause) {
      if (!controller.signal.aborted)
        error.value = employeeError(
          cause,
          t("employee.loadFailed"),
          locale.value,
        );
    } finally {
      if (!controller.signal.aborted) loading.value = false;
    }
  }

  async function refresh() {
    const currentQuery = query.value;
    await loadOptions();
    if (query.value === currentQuery && !disposed) await load(page.value);
  }

  async function loadDetail() {
    profileRequest?.abort();
    detail.value = null;
    profileError.value = "";
    const id = navigation.selectedId.value;
    const currentEditor = editor.value;
    if (!id || id === currentEditor?.id) {
      pendingEditId.value = "";
      opening.value = false;
      return;
    }
    const controller = new AbortController();
    profileRequest = controller;
    opening.value = true;
    try {
      const profile = await client.profile(id, controller.signal);
      if (controller.signal.aborted) return;
      if (
        currentEditor ||
        (pendingEditId.value === id &&
          profile.canEdit &&
          !client.store.isReadOnly)
      ) {
        editor.value = {
          id,
          profile,
          returnToDetail: currentEditor?.returnToDetail ?? false,
        };
      } else {
        detail.value = profile;
      }
    } catch (cause) {
      if (!controller.signal.aborted) {
        if (currentEditor) navigation.open(currentEditor.id);
        profileError.value = employeeError(
          cause,
          t("employee.loadFailed"),
          locale.value,
        );
      }
    } finally {
      if (!controller.signal.aborted) {
        pendingEditId.value = "";
        opening.value = false;
      }
    }
  }
  watch(navigation.selectedId, loadDetail, { flush: "sync" });

  function openDetail(id: string) {
    if (!options.value) return;
    pendingEditId.value = "";
    navigation.open(id);
  }

  function editFromList(row: EmployeeListRow) {
    if (
      !row.canEdit ||
      !options.value ||
      opening.value ||
      client.store.isReadOnly
    )
      return;
    pendingEditId.value = row.id;
    navigation.open(row.id);
  }

  function editEmployee() {
    if (!detail.value?.canEdit || client.store.isReadOnly) return;
    editor.value = {
      id: detail.value.id,
      profile: detail.value,
      returnToDetail: true,
    };
  }

  function addEmployee() {
    editor.value = { id: "", profile: null, returnToDetail: false };
  }

  function employeeSaved(id: string) {
    if (editor.value && editor.value.id !== id) {
      editor.value.id = id;
      navigation.open(id);
    }
    void refresh();
  }

  function closeEditor() {
    const current = editor.value;
    editor.value = null;
    if (!current?.returnToDetail) navigation.close();
    else if (navigation.selectedId.value === current.id) void loadDetail();
    else openDetail(current.id);
  }

  function employeeDeleted() {
    navigation.close();
    void refresh();
  }

  const rowOptions = {
    selectable: false,
    rowHeight: 64,
    // Keep cell buttons separate from the desktop list's row activation.
    getRowRoute: () => null,
    onRowClick: (row: EmployeeListRow) => openDetail(row.id),
  };
  const columnsOpen = ref(false);
  const preferenceKey = computed(
    () =>
      `employee-columns-v1:${client.store.business.id}:${client.store.user.id}`,
  );
  function readColumns() {
    try {
      return normalizeListColumns(
        JSON.parse(localStorage.getItem(preferenceKey.value) ?? "null"),
        employeeColumnKeys,
        defaultEmployeeColumns,
      );
    } catch {
      return [...defaultEmployeeColumns];
    }
  }
  const visibleColumns = ref(readColumns());
  watch(preferenceKey, () => {
    visibleColumns.value = readColumns();
  });
  watch(visibleColumns, (columns) => {
    try {
      localStorage.setItem(preferenceKey.value, JSON.stringify(columns));
    } catch {
      /* Browser preferences are optional. */
    }
  });
  const editColumnWidth = 56;
  const editColumn = {
    key: "actions",
    label: "",
    width: `${editColumnWidth}px`,
    align: "end",
  } as const;
  const showEditColumn = computed(
    () => !client.store.isReadOnly && rows.value.some((row) => row.canEdit),
  );
  const columns = computed(() => [
    ...selectedEmployeeColumns(visibleColumns.value).map((column) => ({
      key: column.key,
      label: t(column.label),
      width:
        column.key === "employeeName" || column.key === "branchIds"
          ? `minmax(${column.width}px, 1fr)`
          : `${column.width}px`,
    })),
    ...(showEditColumn.value ? [editColumn] : []),
  ]);
  const gridMinWidth = computed(() =>
    selectedEmployeeColumns(visibleColumns.value).reduce(
      (width, column) => width + column.width + 16,
      16 + (showEditColumn.value ? editColumnWidth + 16 : 0),
    ),
  );
  const branchNames = computed(
    () =>
      new Map(
        options.value?.branches.map((branch) => [branch.id, branch.name]),
      ),
  );
  function cell(row: EmployeeListRow, key: EmployeeColumnKey): string {
    if (key === "branchIds")
      return row.branchIds
        .map((id) => branchNames.value.get(id))
        .filter(Boolean)
        .join(", ");
    if (key === "joinDate")
      return row.joinDate ? formatBusinessDate(row.joinDate) : "";
    if (key === "status") return t(`employee.counts.${row.status}`);
    if (key === "employeeName" || key === "employeeCode") return row[key];
    return (
      options.value?.settings[employeeSettingFilters[key].category].find(
        (option) => option.id === row[key],
      )?.name ?? ""
    );
  }
  const exporter = useEmployeeExport(visibleColumns, cell);
  const canExport = computed(() =>
    Boolean(
      options.value &&
      rows.value.length &&
      !loading.value &&
      !error.value &&
      search.value.trim() === appliedSearch.value,
    ),
  );
  const pageActions = computed(() => [
    {
      label: t("sales.showHideColumns"),
      icon: "lucide-columns-3",
      onClick: () => {
        columnsOpen.value = true;
      },
    },
    {
      label: t("employee.exportTitle"),
      icon: "lucide-download",
      disabled: !canExport.value,
      onClick: () => {
        if (canExport.value)
          exporter.open({
            query: appliedQuery.value,
            page: page.value,
            total: total.value,
            pageCount: rows.value.length,
          });
      },
    },
  ]);

  watch(search, (value) => {
    clearTimeout(searchTimer);
    if (!value.trim()) appliedSearch.value = "";
    else
      searchTimer = setTimeout(() => {
        appliedSearch.value = value.trim();
      }, 250);
  });
  watch(query, () => {
    if (ready) void load(1);
  });
  watch(
    () => client.store.defaultBranchId,
    (branchId) => {
      if (
        availableKeys.value.includes("branchId") &&
        options.value?.branches.some((branch) => branch.id === branchId)
      )
        filterValues.value.branchId = branchId;
    },
  );
  onMounted(async () => {
    media.addEventListener("change", updateMobile);
    if (filterRow.value) resize.observe(filterRow.value);
    if (filterActions.value) resize.observe(filterActions.value);
    await loadOptions();
    if (disposed) return;
    ready = true;
    await load(1);
  });
  onScopeDispose(() => {
    disposed = true;
    media.removeEventListener("change", updateMobile);
    resize.disconnect();
    clearTimeout(searchTimer);
    listRequest?.abort();
    optionsRequest?.abort();
    profileRequest?.abort();
  });
  return {
    store: client.store,
    options,
    rows,
    pageSize,
    page,
    total,
    hasMore,
    loading,
    optionsLoading,
    error,
    optionsError,
    profileError,
    opening,
    pendingEditId,
    detail,
    navigation,
    loadDetail,
    editor,
    editEmployee,
    editFromList,
    addEmployee,
    employeeSaved,
    closeEditor,
    employeeDeleted,
    canCreate,
    filterValues,
    search,
    choices,
    filterRow,
    filterActions,
    inlineKeys,
    mobile,
    advancedKeys,
    activeOverflowCount,
    hasFilters,
    advancedOpen,
    advancedDraft,
    openAdvanced,
    closeAdvanced,
    applyAdvanced,
    restoreFilterFocus,
    clearFilters,
    load,
    loadOptions,
    refresh,
    rowOptions,
    columnsOpen,
    visibleColumns,
    columns,
    gridMinWidth,
    cell,
    exporter,
    pageActions,
  };
}

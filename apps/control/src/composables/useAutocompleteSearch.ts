import { computed, ref, watch, onScopeDispose } from "vue";
import type {
  ComboboxProps,
  ComboboxOption,
  ComboboxSimpleOption,
  ComboboxOptionValue,
} from "frappe-ui";
export function useAutocompleteSearch(
  props: Readonly<ComboboxProps & { debounce?: number; filter?: boolean }>,
  callbacks: {
    query: (value: string) => void;
    model: (value: ComboboxOptionValue | null) => void;
    open: (value: boolean) => void;
  },
) {
  const rawQuery = ref(props.query || ""),
    appliedQuery = ref(""),
    isOpen = ref(props.open || false),
    pending = ref(false);
  let timer: ReturnType<typeof setTimeout> | undefined,
    lastEmitted = props.query || "";
  const forwardProps = computed(() => {
    const {
      query,
      open,
      options,
      filterable,
      filter,
      debounce,
      loading,
      modelValue,
      ...rest
    } = props;
    return rest;
  });
  function cancel() {
    clearTimeout(timer);
    pending.value = false;
  }
  function notify(value: string) {
    lastEmitted = value;
    callbacks.query(value);
  }
  function search(value: string) {
    rawQuery.value = value;
    cancel();
    const selected = (props.options || [])
      .flatMap((option) =>
        typeof option === "object" &&
        "group" in option &&
        Array.isArray(option.options)
          ? option.options
          : [option],
      )
      .find((option) =>
        typeof option === "string"
          ? option === props.modelValue
          : option.type !== "custom" && option.value === props.modelValue,
      );
    const label =
      typeof selected === "string"
        ? selected
        : (selected?.label ?? String(props.modelValue ?? ""));
    if (!isOpen.value && value === label) {
      appliedQuery.value = "";
      return;
    }
    pending.value = true;
    timer = setTimeout(() => {
      appliedQuery.value = value;
      pending.value = false;
      notify(value);
    }, props.debounce);
  }
  function select(value: ComboboxOptionValue | null | undefined) {
    cancel();
    appliedQuery.value = "";
    callbacks.model(value ?? null);
  }
  function setOpen(value: boolean) {
    isOpen.value = value;
    cancel();
    appliedQuery.value = "";
    if (value && props.trigger === "button") rawQuery.value = "";
    callbacks.open(value);
  }
  watch(
    () => props.open,
    (value) => {
      if (value !== undefined && value !== isOpen.value) setOpen(value);
    },
  );
  watch(
    () => props.query,
    (value) => {
      if (
        value !== undefined &&
        value !== lastEmitted &&
        value !== rawQuery.value
      ) {
        cancel();
        rawQuery.value = value;
        appliedQuery.value = value;
      }
    },
  );
  watch(
    () => props.modelValue,
    () => {
      cancel();
      appliedQuery.value = "";
    },
  );
  function matches(option: ComboboxSimpleOption, query: string): boolean {
    if (typeof option === "string")
      return (
        option === props.modelValue ||
        option.toLocaleLowerCase().includes(query)
      );
    // Preserve the current option so its label never turns into an ID during search.
    if (option.type !== "custom" && option.value === props.modelValue)
      return true;
    if (option.type === "custom" && option.condition)
      return option.condition({ query: appliedQuery.value });
    return [
      option.label,
      option.description,
      option.type === "custom" ? "" : option.value,
    ]
      .filter((value) => value !== undefined && value !== null)
      .join(" ")
      .toLocaleLowerCase()
      .includes(query);
  }
  const filteredOptions = computed<ComboboxOption[]>(() => {
    const options = props.options || [],
      query = appliedQuery.value.trim().toLocaleLowerCase();
    if (!query || props.filterable === false || props.filter === false)
      return options;
    return options.flatMap((option) => {
      if (
        typeof option === "object" &&
        "group" in option &&
        Array.isArray(option.options)
      ) {
        const items = option.options.filter((item) => matches(item, query));
        return items.length ? [{ ...option, options: items }] : [];
      }
      return matches(option as ComboboxSimpleOption, query) ? [option] : [];
    });
  });
  onScopeDispose(cancel);

  return {
    rawQuery,
    isOpen,
    pending,
    forwardProps,
    filteredOptions,
    search,
    select,
    setOpen,
  };
}

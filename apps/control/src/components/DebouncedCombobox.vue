<template>
  <FrappeCombobox
    ref="control"
    v-bind="{ ...forwardProps, ...$attrs }"
    :model-value="modelValue"
    :open="isOpen"
    :query="rawQuery"
    :options="filteredOptions"
    :filterable="false"
    :loading="loading || pending"
    @update:model-value="select"
    @update:query="search"
    @update:open="setOpen"
    @update:selected-option="emit('update:selectedOption', $event)"
    @focus="emit('focus', $event)"
    @blur="emit('blur', $event)"
  >
    <template v-for="(_, name) in $slots" #[name]="slotProps"
      ><slot :name="name" v-bind="slotProps || {}"
    /></template>
  </FrappeCombobox>
</template>
<script setup lang="ts">
import { ref } from "vue";
import {
  Combobox as FrappeCombobox,
  type ComboboxProps,
  type ComboboxOptionValue,
  type ComboboxSelectableOption,
  type ComboboxCustomOption,
} from "frappe-ui";
import { useAutocompleteSearch } from "../composables/useAutocompleteSearch";
defineOptions({ inheritAttrs: false });
const props = withDefaults(
  defineProps<ComboboxProps & { debounce?: number; filter?: boolean }>(),
  {
    debounce: 1000,
    filter: undefined,
    filterable: true,
    openOnClick: true,
    openOnFocus: false,
  },
);
const emit = defineEmits<{
  "update:modelValue": [value: ComboboxOptionValue | null];
  "update:query": [value: string];
  "update:open": [value: boolean];
  "update:selectedOption": [
    value: ComboboxSelectableOption | ComboboxCustomOption | null,
  ];
  focus: [event: FocusEvent];
  blur: [event: FocusEvent];
}>();
const control = ref<InstanceType<typeof FrappeCombobox>>();
const {
  rawQuery,
  isOpen,
  pending,
  forwardProps,
  filteredOptions,
  search,
  select,
  setOpen,
} = useAutocompleteSearch(props, {
  query: (value) => emit("update:query", value),
  model: (value) => emit("update:modelValue", value),
  open: (value) => emit("update:open", value),
});
defineExpose({
  focus: (options?: FocusOptions) => control.value?.focus(options),
  clear: () => control.value?.clear(),
});
</script>

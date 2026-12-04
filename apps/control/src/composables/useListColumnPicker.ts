import { computed, ref, type Ref } from "vue";

export type ListColumn<Key extends string> = {
  key: Key;
  label: string;
  group: string;
};

export function normalizeListColumns<Key extends string>(
  value: unknown,
  keys: readonly Key[],
  defaults: readonly Key[],
) {
  const known = Array.isArray(value)
    ? [
        ...new Set(
          value.filter(
            (key): key is Key =>
              typeof key === "string" && keys.includes(key as Key),
          ),
        ),
      ]
    : [];
  return known.length ? known : [...defaults];
}

export function moveListColumn<Key extends string>(
  keys: readonly Key[],
  key: Key,
  direction: -1 | 1,
) {
  const ordered = [...keys];
  const index = ordered.indexOf(key);
  const target = index + direction;
  if (index >= 0 && target >= 0 && target < ordered.length)
    [ordered[index], ordered[target]] = [ordered[target], ordered[index]];
  return ordered;
}

export function useListColumnPicker<Key extends string>(
  model: Ref<Key[]>,
  definitions: () => readonly ListColumn<Key>[],
  defaults: () => readonly Key[],
) {
  const view = ref("visibility");
  const keys = computed(() => definitions().map((column) => column.key));
  const lookup = computed(
    () =>
      new Map(
        definitions().map((column) => [
          column.key,
          { ...column, id: column.key },
        ]),
      ),
  );
  const orderedColumns = computed({
    get: () =>
      model.value.flatMap((key) => {
        const column = lookup.value.get(key);
        return column ? [column] : [];
      }),
    set: (columns) => {
      model.value = normalizeListColumns(
        columns.map((column) => column.key),
        keys.value,
        defaults(),
      );
    },
  });
  function toggle(key: Key, checked: boolean) {
    if (checked) {
      if (!model.value.includes(key)) model.value = [...model.value, key];
    } else if (model.value.length > 1) {
      model.value = model.value.filter((column) => column !== key);
    }
  }
  return {
    view,
    orderedColumns,
    toggle,
    move: (key: Key, direction: -1 | 1) => {
      model.value = moveListColumn(model.value, key, direction);
    },
    selectAll: () => {
      model.value = normalizeListColumns(
        [...model.value, ...keys.value],
        keys.value,
        defaults(),
      );
    },
  };
}

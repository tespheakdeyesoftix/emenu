export function serviceDurationMinutes(value: unknown): number | null {
  return typeof value === "number" && Number.isSafeInteger(value) && value > 0
    ? value
    : null;
}

export function saleLineDurationSql(line: string, sale: string) {
  return `json_extract(${sale}.receipt_json,'$.service_durations."' || ${line}.line_key || '"')`;
}

export function saleLineDurations(lines: { line_key: string; service_duration_min?: number | null }[]) {
  const durations = lines.flatMap(({ line_key, service_duration_min }) =>
    service_duration_min == null ? [] : [[line_key, service_duration_min] as const]);
  return durations.length ? Object.fromEntries(durations) : null;
}

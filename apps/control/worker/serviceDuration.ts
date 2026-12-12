export function serviceDurationMinutes(value: unknown): number | null {
  return typeof value === "number" && Number.isSafeInteger(value) && value > 0
    ? value
    : null;
}

export function serviceDurationSql(window = "") {
  return `COALESCE(l.service_duration_min,MAX(CASE WHEN c.rate_type='standard_rate' THEN c.duration_min END)${window},MAX(c.duration_min)${window})`;
}

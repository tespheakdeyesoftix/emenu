export type ReceiptCondition = {
  field: string;
  operator: ">" | ">=" | "<" | "<=" | "==" | "!=";
  value: number | string;
};

export function parseReceiptCondition(input: unknown): ReceiptCondition {
  const match =
    typeof input === "string" && input.length <= 160
      ? /^([a-z_][\w.]*)\s*(>=|<=|==|!=|=|>|<)\s*([+-]?\d+(?:\.\d+)?|"[^"\\\r\n]*"|'[^'\\\r\n]*')$/.exec(
          input.trim(),
        )
      : null;
  if (!match)
    throw new Error(
      'Compare a field to a number or quoted text, for example sale.status == "paid".',
    );
  const [, field, symbol, literal] = match;
  const operator = (
    symbol === "=" ? "==" : symbol
  ) as ReceiptCondition["operator"];
  if (literal.startsWith('"') || literal.startsWith("'")) {
    if (operator !== "==" && operator !== "!=")
      throw new Error("Use == or != to compare text.");
    return { field, operator, value: literal.slice(1, -1) };
  }
  const value = Number(literal);
  if (!Number.isFinite(value))
    throw new Error("Use a finite number in the condition.");
  return { field, operator, value };
}

export function matchesReceiptCondition(
  condition: ReceiptCondition,
  raw: unknown,
): boolean {
  if (typeof condition.value === "string") {
    if (typeof raw !== "string") return false;
    return condition.operator === "=="
      ? raw === condition.value
      : condition.operator === "!=" && raw !== condition.value;
  }
  if (
    typeof raw !== "number" &&
    !(typeof raw === "string" && /^[+-]?\d+(?:\.\d+)?$/.test(raw.trim()))
  )
    return false;
  const actual = Number(raw);
  if (!Number.isFinite(actual)) return false;
  switch (condition.operator) {
    case ">":
      return actual > condition.value;
    case ">=":
      return actual >= condition.value;
    case "<":
      return actual < condition.value;
    case "<=":
      return actual <= condition.value;
    case "==":
      return actual === condition.value;
    case "!=":
      return actual !== condition.value;
  }
}

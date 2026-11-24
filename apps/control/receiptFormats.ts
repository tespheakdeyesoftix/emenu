export type ReceiptFormats = { date_format?: string; currency_format?: string };
export type FormatKey = keyof ReceiptFormats;
export const datePresets = [
  "DD/MM/YYYY",
  "DD/MM/YYYY HH:mm",
  "DD/MM/YYYY HH:mm A",
  "DD/MM/YYYY hh:mm A",
  "YYYY-MM-DD HH:mm:ss",
  "DD MMM YYYY",
];
export const currencyPresets = [
  "USD",
  "KHR",
  "$ #,###,##0.##",
  "#,###,##0 ៛",
  "#,##0.00",
];
const dateTokens =
  /\[[^\[\]]*\]|YYYY|YY|MMMM|MMM|MM|M|DD|D|dddd|ddd|dd|d|HH|H|hh|h|mm|m|ss|s|SSS|ZZ|Z|A|a/g;
const moneyMask =
  /^((?:USD|KHR|\$|៛)? *)([#,0]+)(?:\.([0#]+))?( *(?:USD|KHR|\$|៛)?)$/;

export function currencyMask(format: string) {
  const pattern =
    format === "USD" ? "$#,##0.00" : format === "KHR" ? "#,##0 ៛" : format;
  const match = moneyMask.exec(pattern);
  if (!match)
    throw new Error("Use USD, KHR, or a number pattern such as $ #,##0.##.");
  const [, prefix, integer, fraction = "", suffix] = match;
  if (
    (prefix.trim() && suffix.trim()) ||
    !/^#*0+$/.test(integer.replaceAll(",", "")) ||
    (integer.includes(",") && !/^[#0]{1,3}(?:,[#0]{3})+$/.test(integer)) ||
    !/^0*#*$/.test(fraction) ||
    fraction.length > 6 ||
    integer.replaceAll("#", "").replaceAll(",", "").length > 21
  )
    throw new Error(
      "Use 0 for required digits, # for optional digits, and commas for groups of three.",
    );
  const symbol = (prefix + suffix).trim();
  const currency =
    symbol === "$" || symbol === "USD" ? "USD" : symbol ? "KHR" : undefined;
  return {
    prefix,
    suffix,
    currency,
    options: {
      useGrouping: integer.includes(","),
      minimumIntegerDigits: integer.replace(/[^0]/g, "").length,
      minimumFractionDigits: fraction.replace(/#/g, "").length,
      maximumFractionDigits: fraction.length,
    },
  };
}

export function validateReceiptFormat(key: FormatKey, input: unknown): string {
  if (
    typeof input !== "string" ||
    !input.trim() ||
    input.length > 80 ||
    /[\u0000-\u001f]/.test(input)
  )
    throw new Error(key + " requires a pattern of 1–80 characters.");
  const format = input.trim();
  if (key === "currency_format") currencyMask(format);
  else {
    const rest = format.replace(dateTokens, "");
    if (
      !format.match(dateTokens)?.some((token) => !token.startsWith("[")) ||
      /[A-SU-Za-z\[\]]/.test(rest)
    )
      throw new Error(
        "Use date tokens such as DD/MM/YYYY hh:mm A. Put literal words in [brackets].",
      );
  }
  return format;
}

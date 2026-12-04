// Exchange rates arrive as decimal text in POS snapshots and as numbers in older records.
function parseRate(value: unknown) {
  if (typeof value !== "string" && typeof value !== "number") return null;
  const input = String(value).trim();
  if (input.length > 80) return null;
  const parts = /^(\d+)(?:\.(\d+))?(?:e([+-]?\d+))?$/i.exec(input);
  if (!parts) return null;
  const fraction = parts[2] ?? "";
  const scale = fraction.length - Number(parts[3] ?? 0);
  if (Math.abs(scale) > 308) return null;
  const digits = BigInt(parts[1] + fraction);
  if (!digits) return null;
  const numerator = digits * 10n ** BigInt(Math.max(0, -scale));
  const places = Math.max(0, scale);
  return { numerator, denominator: 10n ** BigInt(places), places };
}

function decimal(digits: bigint, places: number) {
  if (!places) return String(digits);
  const padded = String(digits).padStart(places + 1, "0");
  const fraction = padded.slice(-places).replace(/0+$/, "");
  return padded.slice(0, -places) + (fraction ? "." + fraction : "");
}

function divide(top: bigint, bottom: bigint, places: number) {
  return decimal((top * 10n ** BigInt(places) + bottom / 2n) / bottom, places);
}

export function storedExchangeRate(value: unknown) {
  const parts = parseRate(value);
  if (!parts) return null;
  const { numerator, denominator, places } = parts;
  if (
    numerator * 1000000000n < denominator ||
    numerator > denominator * 1000000000n
  )
    return null;
  const direct = decimal(numerator, places);
  // The sync API accepts up to 80 characters per rate snapshot.
  if (direct.length > 80) return null;
  return { direct, inverse: divide(denominator, numerator, 60) };
}

// Editable controls show a short plain number until the operator starts typing.
export function rateInputText(value: string | undefined) {
  if (!value) return "";
  const rate = parseRate(value);
  return rate && rate.numerator >= rate.denominator
    ? divide(rate.numerator, rate.denominator, 6)
    : value;
}

export function exchangeRateLabel(value: unknown, base: string) {
  const rate = parseRate(value);
  if (!rate || (base !== "USD" && base !== "KHR")) return "";
  const reverse = rate.numerator < rate.denominator;
  const [top, bottom] = reverse
    ? [rate.denominator, rate.numerator]
    : [rate.numerator, rate.denominator];
  const [whole, fraction] = divide(top, bottom, 6).split(".");
  const amount =
    whole.replace(/\B(?=(\d{3})+(?!\d))/g, ",") +
    (fraction ? "." + fraction : "");
  const other = base === "USD" ? "KHR" : "USD";
  return (
    "1 " +
    (reverse ? other : base) +
    " = " +
    amount +
    " " +
    (reverse ? base : other)
  );
}

// The existing users.email column is the account's unique login identifier.
export function normalizeAccountIdentifier(value: string) {
  const identifier = value.trim().toLowerCase();
  if (identifier.includes("@")) return identifier;
  let phone = identifier.replace(/[០-៩]/g, (digit) => String(digit.charCodeAt(0) - 0x17e0));
  if (!/^(?:\+|00)?[\d\s().-]+$/.test(phone)) return identifier;
  phone = phone.replace(/[\s().-]/g, "");
  if (phone.startsWith("00")) phone = "+" + phone.slice(2);
  else if (phone.startsWith("0")) phone = "+855" + phone.slice(1);
  else if (phone.startsWith("855")) phone = "+" + phone;
  return phone;
}

export function isAccountIdentifier(value: string) {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value) || /^\+[1-9]\d{7,14}$/.test(value);
}

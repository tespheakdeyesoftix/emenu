export const taggedDocumentTables = [
  "products",
  "pos_customers",
  "sales",
] as const;
export type TaggedDocumentTable = (typeof taggedDocumentTables)[number];
export type DocumentTag = {
  id: string;
  name: string;
  color: string;
  enabled: boolean;
};
export const maxDocumentTags = 50;
export const maxBusinessTags = 500;
export const tagColorPattern = /^#[0-9a-fA-F]{6}$/;

export function tagChipStyle(color: string) {
  const safe = tagColorPattern.test(color) ? color : "#64748B";
  const channels = [1, 3, 5]
    .map((offset) => parseInt(safe.slice(offset, offset + 2), 16) / 255)
    .map((value) =>
      value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4,
    );
  const luminance =
    channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
  return {
    backgroundColor: safe,
    color: luminance > 0.179 ? "#000000" : "#FFFFFF",
  };
}

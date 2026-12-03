export type CustomerDisplaySettings = {
  schema_version: 1;
  enabled: boolean;
  auto_launch: boolean;
  promotion_mode: "image" | "slideshow" | "video";
  media: { url: string; type: "image" | "video" }[];
  image_fit: "cover" | "contain";
  slide_seconds: number;
  success_seconds: number;
  layout: "automatic" | "orders_only";
  language: "follow_pos" | "en" | "km";
  bank_qr: Record<string, string>;
  appearance?: Record<string, string | number | boolean>;
};

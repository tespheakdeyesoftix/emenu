import { choice, object, PosError, respond } from "./posApiCore";

const platforms = ["windows", "android", "ios"] as const;

export async function readPosAppRelease(kv: KVNamespace, search: URLSearchParams) {
  const platform = choice(search.get("platform"), "platform", platforms);
  const stored = await kv.get(`pos:app-release:v1:${platform}`);
  if (stored === null) return respond({ platform, release: null });

  try {
    const { version, build_number, download_url, published_on, release_notes } = object(JSON.parse(stored));
    if (typeof version !== "string" || !/^(?:0|[1-9]\d{0,5})(?:\.(?:0|[1-9]\d{0,5})){2}$/.test(version) ||
        typeof build_number !== "number" || !Number.isSafeInteger(build_number) || build_number < 1 ||
        typeof download_url !== "string" || download_url.length > 2048) {
      throw new Error("Invalid release fields");
    }
    const url = new URL(download_url);
    if (url.protocol !== "https:" || !url.hostname || url.username || url.password) {
      throw new Error("Invalid download URL");
    }
    if (published_on !== undefined) {
      if (typeof published_on !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(published_on)) {
        throw new Error("Invalid release date");
      }
      const date = new Date(published_on + "T00:00:00Z");
      if (!Number.isFinite(date.getTime()) || date.toISOString().slice(0, 10) !== published_on) {
        throw new Error("Invalid release date");
      }
    }
    if (release_notes !== undefined && (typeof release_notes !== "string" || release_notes.length > 2000)) {
      throw new Error("Invalid release notes");
    }

    return respond({ platform, release: { version, build_number, download_url: url.href, published_on, release_notes } });
  } catch {
    throw new PosError(503, "APP_RELEASE_UNAVAILABLE", "The app release is unavailable.");
  }
}

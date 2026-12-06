export const employeePhotoKey = (
  businessId: string,
  employeeId: string,
  photoId: string,
) => `employee-photos/${businessId}/${employeeId}/${photoId}`;

export async function readEmployeePhoto(
  bucket: R2Bucket,
  businessId: string,
  employeeId: string,
  photoId: string | null,
) {
  const image = photoId && (await bucket.get(employeePhotoKey(businessId, employeeId, photoId)));
  const headers = {
    "cache-control": "private, no-store",
    "x-content-type-options": "nosniff",
  };
  return image
    ? new Response(image.body, {
        headers: {
          ...headers,
          "content-type": image.httpMetadata?.contentType ?? "application/octet-stream",
          "content-length": String(image.size),
        },
      })
    : new Response(null, { status: 204, headers });
}

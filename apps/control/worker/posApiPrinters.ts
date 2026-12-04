import { printerGroupingForType, printerTypes, type Printer } from "../../../shared/printers";
import { cachedJson, catalogKey, publicMenuVersionStatement } from "./catalogCache";
import type { Env } from "./index";
import { bodyOf, choice, conflict, invalid, missing, newId, pageOf, respond, sql, string } from "./posApiCore";

// Logical printer directory. Physical-device assignments remain on each POS installation.
export async function registerPrinters(env: Env, businessId: string, version: number) {
  const key = await catalogKey("printers-v1", [businessId, version]);
  return cachedJson(env.CATALOG_CACHE, key, async () => {
    const { results } = await sql(env.DB,
      "SELECT id,printer_name,printer_type,group_item_by FROM printers WHERE business_id=? ORDER BY printer_name COLLATE NOCASE,id",
      businessId).all<Omit<Printer, "business_id">>();
    return results;
  });
}
export async function managePrinters(
  request: Request, url: URL, db: D1Database, businessId: string, id?: string,
) {
  const select = "SELECT id,business_id,printer_name,printer_type,group_item_by FROM printers WHERE business_id=?";
  const existing = id
    ? await sql(db, select + " AND id=?", businessId, id).first<Printer>()
    : null;
  if (id && !existing) missing("Printer");

  if (request.method === "GET") {
    return respond(id ? existing : await pageOf(db, url, "printers",
      select + " ORDER BY printer_name COLLATE NOCASE,id", [businessId]));
  }
  if (id && request.method === "DELETE") {
    const [result] = await db.batch([sql(db, `DELETE FROM printers WHERE business_id=? AND id=?
      AND NOT EXISTS (SELECT 1 FROM product_printers WHERE business_id=? AND printer_id=?)`,
      businessId,id,businessId,id), publicMenuVersionStatement(db, businessId, true)]);
    if (!result.meta.changes) conflict("This printer is assigned to products. Remove those assignments before deleting it.");
    return respond({ ok: true });
  }
  if ((!id && request.method !== "POST") || (id && request.method !== "PATCH")) {
    return respond({ code: "METHOD_NOT_ALLOWED", error: "Method not allowed" }, 405);
  }

  const body = await bodyOf(request);
  if (body.business_id !== undefined && body.business_id !== businessId)
    invalid("The printer must belong to the current business");
  const name = !id || body.printer_name !== undefined
    ? string(body.printer_name, "printer_name") : existing!.printer_name;
  const type = body.printer_type === undefined ? existing?.printer_type ?? "Receipt Printer"
    : choice(body.printer_type, "printer_type", printerTypes);
  const groupValue = body.group_item_by === undefined ? (type === "Label Printer" ? "Quantity" : existing?.group_item_by ?? "Order") : body.group_item_by;
  if (type === "Label Printer" && groupValue !== "Quantity")
    invalid("Label Printers must group items by Quantity");
  if (type === "KOT Printer" && groupValue === "None")
    invalid("Select Order, Line Item or Quantity for a KOT Printer");
  const group = choice(groupValue, "group_item_by", printerGroupingForType(type));
  const record = id ?? newId("printer");
  if (id) {
    const [result] = await db.batch([sql(db, `UPDATE printers SET printer_name=?,printer_type=?,group_item_by=? WHERE business_id=? AND id=?
      AND (?=printer_type OR NOT EXISTS (SELECT 1 FROM product_printers WHERE business_id=? AND printer_id=?))`,
      name,type,group,businessId,id,type,businessId,id), publicMenuVersionStatement(db, businessId, true)]);
    if (!result.meta.changes) conflict("This printer is assigned to products. Remove those assignments before changing its type.");
  } else {
    await db.batch([sql(db, "INSERT INTO printers(id,business_id,printer_name,printer_type,group_item_by) VALUES (?,?,?,?,?)",
      record, businessId, name, type, group), publicMenuVersionStatement(db, businessId)]);
  }
  return respond(await sql(db, select + " AND id=?", businessId, record).first(), id ? 200 : 201);
}

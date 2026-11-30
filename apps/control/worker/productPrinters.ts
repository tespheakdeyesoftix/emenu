export type ProductPrinter = { id: string; printer_name: string; group_item_by: string };

export async function readProductPrinters(db: D1Database, businessId: string, productIds: string[], type: "KOT Printer" | "Label Printer" = "KOT Printer") {
  const byProduct = new Map<string, ProductPrinter[]>();
  if (!productIds.length) return byProduct;
  const { results } = await db.prepare(`SELECT link.product_id,printer.id,printer.printer_name,printer.group_item_by
    FROM product_printers link JOIN printers printer
      ON printer.business_id=link.business_id AND printer.id=link.printer_id
    WHERE link.business_id=? AND printer.printer_type=?
      AND link.product_id IN (SELECT value FROM json_each(?))
    ORDER BY printer.printer_name COLLATE NOCASE,printer.id`).bind(businessId,type,JSON.stringify(productIds))
    .all<ProductPrinter & { product_id: string }>();
  for (const { product_id, ...printer } of results) {
    const printers = byProduct.get(product_id) ?? [];
    printers.push(printer);
    byProduct.set(product_id,printers);
  }
  return byProduct;
}

// Omitted fields leave existing routing intact. Explicitly disabling clears its links.
export async function productPrinterAssignments(
  db: D1Database, businessId: string, productId: string,
  enabledValue: number | null, printerIdsValue: unknown,
): Promise<{ statements: D1PreparedStatement[] } | { error: string }> {
  if (enabledValue === null && printerIdsValue === undefined) return { statements: [] };
  if (printerIdsValue !== undefined && (!Array.isArray(printerIdsValue) || printerIdsValue.length > 1000 ||
    printerIdsValue.some(id => typeof id !== "string" || !/^[a-zA-Z0-9_-]{1,80}$/.test(id))))
    return { error: "Choose valid kitchen printers" };
  const enabled = enabledValue ?? await db.prepare(
    "SELECT allow_send_to_kitchen FROM products WHERE business_id=? AND id=?",
  ).bind(businessId,productId).first<number>("allow_send_to_kitchen") ?? 0;
  const printerIds = printerIdsValue === undefined
    ? enabled ? [...(await readProductPrinters(db,businessId,[productId])).values()].flat().map(printer => printer.id) : []
    : [...new Set(printerIdsValue as string[])];
  if (!enabled && printerIds.length) return { error: "Enable kitchen orders before selecting printers" };
  if (enabled && !printerIds.length) return { error: "Select at least one KOT Printer for kitchen orders" };
  if (printerIds.length) {
    const count = await db.prepare(`SELECT COUNT(*) AS count FROM printers
      WHERE business_id=? AND printer_type='KOT Printer' AND id IN (SELECT value FROM json_each(?))`)
      .bind(businessId,JSON.stringify(printerIds)).first<number>("count");
    if (count !== printerIds.length) return { error: "Choose KOT Printers belonging to this business" };
  }
  return { statements: [
    db.prepare("DELETE FROM product_printers WHERE business_id=? AND product_id=? AND printer_id IN (SELECT id FROM printers WHERE printer_type='KOT Printer')").bind(businessId,productId),
    ...(printerIds.length ? [db.prepare(`INSERT INTO product_printers(business_id,product_id,printer_id)
      SELECT ?,?,value FROM json_each(?)`).bind(businessId,productId,JSON.stringify(printerIds))] : []),
  ] };
}


// Label routing is independent of kitchen routing. Omission preserves its links.
export async function labelPrinterAssignments(db:D1Database,businessId:string,productId:string,value:unknown):Promise<{statements:D1PreparedStatement[]}|{error:string}> {
  if(value===undefined)return {statements:[]};
  if(!Array.isArray(value)||value.length>1000||value.some(id=>typeof id!=="string"||!/^[a-zA-Z0-9_-]{1,80}$/.test(id)))return {error:"Choose valid label printers"};
  const ids=[...new Set(value as string[])];
  if(ids.length){
    const count=await db.prepare("SELECT count(*) AS count FROM printers WHERE business_id=? AND printer_type='Label Printer' AND id IN (SELECT value FROM json_each(?))").bind(businessId,JSON.stringify(ids)).first<number>('count');
    if(count!==ids.length)return {error:"Choose Label Printers belonging to this business"};
  }
  return {statements:[
    db.prepare("DELETE FROM product_printers WHERE business_id=? AND product_id=? AND printer_id IN (SELECT id FROM printers WHERE business_id=? AND printer_type='Label Printer')").bind(businessId,productId,businessId),
    ...(ids.length?[db.prepare("INSERT INTO product_printers(business_id,product_id,printer_id) SELECT ?,?,value FROM json_each(?) WHERE 1 ON CONFLICT(business_id,product_id,printer_id) DO NOTHING").bind(businessId,productId,JSON.stringify(ids))]:[]),
  ]};
}

import { publicMenuVersionStatement } from "./catalogCache";
import { applyProductBulkEdit } from "./adminProductBulkEdit";

// Every predicate is business-scoped; repeated assignments preserve existing links.
export async function bulkAdminProducts(
  request: Request,
  db: D1Database,
  business: string,
) {
  const bad = (error: string) => Response.json({ error }, { status: 400 });
  const body = (await request.json().catch(() => null)) as Record<
    string,
    unknown
  > | null;
  const ids = (value: unknown, max: number): string[] | null =>
    Array.isArray(value) &&
    value.length > 0 &&
    value.length <= max &&
    value.every(
      (id) => typeof id === "string" && /^[a-zA-Z0-9_-]{1,80}$/.test(id),
    )
      ? ([...new Set(value)] as string[])
      : null;
  const products = ids(body?.productIds, 1000),
    action = body?.action;
  if (
    !products ||
    ![
      "delete",
      "assign-printer",
      "remove-printer",
      "assign-menu",
      "remove-menu",
      "bulk-edit",
    ].includes(String(action))
  )
    return bad("Choose valid products and an action");
  const encoded = JSON.stringify(products);
  const count = await db
    .prepare(
      "SELECT count(*) AS count FROM products WHERE business_id=? AND deleted_at IS NULL AND id IN (SELECT value FROM json_each(?))",
    )
    .bind(business, encoded)
    .first<number>("count");
  if (count !== products.length)
    return bad("Choose products belonging to this business");
  const scope = `business_id=?1 AND id IN (SELECT value FROM json_each(?2)) AND deleted_at IS NULL`;
  if (action === "bulk-edit")
    return applyProductBulkEdit(db, business, products, body!);
  if (action === "delete") {
    const used = `(EXISTS (SELECT 1 FROM sale_products line JOIN sales s ON s.id=line.sale_id WHERE s.business_id=products.business_id AND line.product_id=products.id)
      OR EXISTS (SELECT 1 FROM order_products line JOIN orders o ON o.id=line.order_id WHERE o.business_id=products.business_id AND line.product_id=products.id))`;
    const [soft, hard] = await db.batch<{ id: string }>([
      db
        .prepare(
          `UPDATE products SET deleted_at=CURRENT_TIMESTAMP,is_active=0,allow_sale=0,is_available=0,updated_at=CURRENT_TIMESTAMP WHERE ${scope} AND ${used} RETURNING id`,
        )
        .bind(business, encoded),
      db
        .prepare(
          `DELETE FROM products WHERE ${scope} AND NOT ${used} RETURNING id`,
        )
        .bind(business, encoded),
      publicMenuVersionStatement(db, business),
    ]);
    return Response.json({
      softDeletedIds: soft.results.map((r) => r.id),
      deletedIds: hard.results.map((r) => r.id),
    });
  }
  const targets = ids(body?.targetIds, 1000);
  if (!targets) return bad("Select at least one printer or menu");
  const targetJson = JSON.stringify(targets),
    menu = action === "assign-menu" || action === "remove-menu";
  const valid = await db
    .prepare(
      menu
        ? `SELECT count(*) AS count FROM menus WHERE business_id=? AND deleted_in_admin=0 AND id IN (SELECT value FROM json_each(?))`
        : `SELECT count(*) AS count FROM printers WHERE business_id=? AND printer_type IN ('KOT Printer','Label Printer') AND id IN (SELECT value FROM json_each(?))`,
    )
    .bind(business, targetJson)
    .first<number>("count");
  if (valid !== targets.length)
    return bad(
      "Choose menus or kitchen/label printers belonging to this business",
    );
  const writes: D1PreparedStatement[] = [];
  if (action === "remove-menu") {
    writes.push(
      db
        .prepare(
          `DELETE FROM menu_products WHERE business_id=? AND product_id IN (SELECT value FROM json_each(?)) AND menu_id IN (SELECT value FROM json_each(?))`,
        )
        .bind(business, encoded, targetJson),
    );
  } else if (menu) {
    writes.push(
      db
        .prepare(
          `INSERT INTO menu_products(business_id,menu_id,product_id) SELECT ?1,m.value,p.id FROM products p CROSS JOIN json_each(?3) m WHERE p.business_id=?1 AND p.deleted_at IS NULL AND p.id IN (SELECT value FROM json_each(?2)) ON CONFLICT(business_id,menu_id,product_id) DO NOTHING`,
        )
        .bind(business, encoded, targetJson),
    );
    writes.push(
      db
        .prepare(
          `DELETE FROM menu_product_exclusions WHERE business_id=? AND product_id IN (SELECT value FROM json_each(?)) AND menu_id IN (SELECT value FROM json_each(?))`,
        )
        .bind(business, encoded, targetJson),
    );
  } else if (action === "assign-printer") {
    writes.push(
      db
        .prepare(
          `INSERT INTO product_printers(business_id,product_id,printer_id) SELECT ?1,p.id,pr.value FROM products p CROSS JOIN json_each(?3) pr WHERE p.business_id=?1 AND p.deleted_at IS NULL AND p.id IN (SELECT value FROM json_each(?2)) ON CONFLICT(business_id,product_id,printer_id) DO NOTHING`,
        )
        .bind(business, encoded, targetJson),
    );
  } else {
    writes.push(
      db
        .prepare(
          `DELETE FROM product_printers WHERE business_id=? AND product_id IN (SELECT value FROM json_each(?)) AND printer_id IN (SELECT value FROM json_each(?))`,
        )
        .bind(business, encoded, targetJson),
    );
  }
  // Keep the kitchen switch consistent without changing independent label routing.
  writes.push(
    db
      .prepare(
        `UPDATE products SET ${menu ? "" : `allow_send_to_kitchen=EXISTS (SELECT 1 FROM product_printers pp JOIN printers pr ON pr.business_id=pp.business_id AND pr.id=pp.printer_id WHERE pp.business_id=products.business_id AND pp.product_id=products.id AND pr.printer_type='KOT Printer'),`} updated_at=CURRENT_TIMESTAMP WHERE ${scope}`,
      )
      .bind(business, encoded),
  );
  writes.push(publicMenuVersionStatement(db, business));
  await db.batch(writes);
  return Response.json({ ok: true, matched: products.length });
}

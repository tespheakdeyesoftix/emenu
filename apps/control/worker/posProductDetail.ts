import type { Env } from "./index";
import type { CatalogManagement } from "./posManageProducts";
import { Command, PosError, conflict, digest, integer, invalid, missing, recordId, respond, sql, type PosContext } from "./posApiCore";
import { businessRevenueGroups, productRevenueGroup } from "./posRevenueGroups";
import { productPrinterAssignments, labelPrinterAssignments } from "./productPrinters";

type Fields = Record<string, unknown>;
type Portion = { id: string; priceCents: number | null };
export type ProductEditing = {
  productOptions(body: Fields, db: D1Database, business: string, previousPortions?: Fields[]): Promise<{
    error?: string; portions?: Portion[]; modifierGroups?: unknown[];
  }>;
  productPriceRange(portions: Portion[], fallback: number): { minPrice: number; maxPrice: number };
  productPriceStatements(env: Env, business: string, id: string, base: number, portions: Portion[], entries: undefined):
    Promise<{error?: string; statements?: D1PreparedStatement[]}>;
  mediaUrl(env: Env, key: unknown, fallback: string): string;
  publicMenuVersionStatement(db: D1Database, business: string): D1PreparedStatement;
};

const flags = ["allow_discount","allow_change_price","is_open_product","allow_free","allow_append_quantity","is_open_quantity","is_open_price","require_select_employee","allow_sale"];
const revisionFields = ["updated_at","code","name","name_km","name_en","name_zh","description","category_id","revenue_group",
  "unit","sort_order","rating","price_cents","max_price","portions_json","modifier_groups_json","image_url","primary_media_id",
  "is_available","is_active","is_featured","allow_send_to_kitchen",...flags];
const scope = "business_id=p.business_id AND product_id=p.id";
// Include linked rows because Admin can change a menu, printer, or price without touching products.updated_at.
const revisionSql = `json_array(${revisionFields.map(f => "p."+f).join(",")},
  (SELECT currency FROM businesses WHERE id=p.business_id),
  (SELECT json_group_array(menu_id ORDER BY menu_id) FROM menu_products WHERE ${scope}),
  (SELECT json_group_array(menu_id ORDER BY menu_id) FROM menu_product_exclusions WHERE ${scope}),
  (SELECT json_group_array(printer_id ORDER BY printer_id) FROM product_printers WHERE ${scope}),
  (SELECT json_group_array(json_array(media_id,is_primary,sort_order) ORDER BY media_id) FROM product_images WHERE ${scope}),
  (SELECT json_group_array(json_array(price_list_id,target_key,price_amount) ORDER BY price_list_id,target_key)
    FROM product_prices WHERE ${scope}))`;
const fromProduct = " FROM products p WHERE p.business_id=? AND p.id=?";
const productInUse = `(
  EXISTS (SELECT 1 FROM sales s JOIN sale_products line ON line.sale_id=s.id
    WHERE s.business_id=p.business_id AND line.product_id=p.id)
  OR EXISTS (SELECT 1 FROM orders o JOIN order_products line ON line.order_id=o.id
    WHERE o.business_id=p.business_id AND line.product_id=p.id)
)`;

function flag(value: unknown) {
  if (typeof value !== "boolean") invalid("Choose yes or no");
  return Number(value);
}
function field(value: unknown, limit: number, required = false) {
  if (typeof value !== "string" || value.trim().length > limit || (required && !value.trim())) invalid("Invalid product text");
  return value.trim();
}
export async function productDetail(request: Request, env: Env, ctx: PosContext, id: string, readOnly: boolean, catalog: CatalogManagement) {
  const {db, identity: {business_id: business, currency}} = ctx;
  const edit = catalog.edit;
  const product = sql(db, "SELECT p.*," + revisionSql + " AS state" + fromProduct, business, id);
  if (request.method === "GET") {
    const [result, photos, prices, printers, menus, categories, branches] = await db.batch<Fields>([
      product,
      sql(db, `SELECT m.id,m.filename,m.object_key,i.is_primary FROM product_images i JOIN media m
        ON m.business_id=i.business_id AND m.id=i.media_id WHERE i.business_id=? AND i.product_id=? ORDER BY i.sort_order,m.id`, business,id),
      sql(db, `SELECT pl.name,pl.is_normal,pl.is_archived,pp.target_key,pp.price_amount FROM product_prices pp JOIN price_lists pl
        ON pl.business_id=pp.business_id AND pl.id=pp.price_list_id WHERE pp.business_id=? AND pp.product_id=?
        ORDER BY pl.is_normal DESC,pl.name,pp.target_key`,business,id),
      sql(db, `SELECT pr.id,pr.printer_name AS name,pr.printer_type,EXISTS(SELECT 1 FROM product_printers l
        WHERE l.business_id=pr.business_id AND l.printer_id=pr.id AND l.product_id=?) AS selected FROM printers pr
        WHERE pr.business_id=? AND printer_type IN ('KOT Printer','Label Printer') ORDER BY pr.printer_name,pr.id`,id,business),
      sql(db, `SELECT m.id,m.parent_id,m.name_km,m.name_en,m.name_zh,m.source,m.is_active,
        COALESCE(NULLIF(trim(m.name_km),''),NULLIF(trim(m.name_en),''),NULLIF(trim(m.name_zh),'')) AS name,
        EXISTS(SELECT 1 FROM menu_products l
        WHERE l.business_id=m.business_id AND l.product_id=? AND l.menu_id=m.id AND NOT EXISTS(SELECT 1 FROM menu_product_exclusions x
          WHERE x.business_id=l.business_id AND x.product_id=l.product_id AND x.menu_id=l.menu_id)) AS selected
        FROM menus m WHERE m.business_id=? AND m.deleted_in_admin=0 ORDER BY m.sort_order,m.name_km,m.id`,id,business),
      sql(db,"SELECT id,parent_id,name,name_km,name_en,is_active FROM categories WHERE business_id=? ORDER BY name,id",business),
      sql(db,"SELECT id,name,is_active FROM branches WHERE business_id=? ORDER BY name,id",business),
    ]);
    if (!result.results.length) missing("Product");
    const {business_id, portions_json, modifier_groups_json, state, ...row} = result.results[0];
    return respond({product:{...row, portions:JSON.parse(String(portions_json)), modifierGroups:JSON.parse(String(modifier_groups_json))},
      revision:await digest(String(state)), currency, read_only:readOnly, menus_enabled:await catalog.enabled(db,business,"menus"),
      photos:photos.results.map(({object_key,...photo})=>({...photo,url:edit.mediaUrl(env,object_key,env.PUBLIC_ASSET_BASE.replace(/\/$/,"")+"/"+photo.id)})),
      prices:prices.results, printers:printers.results, menus:menus.results, categories:categories.results, branches:branches.results,
      revenue_groups:(await businessRevenueGroups(db,business)).groups});
  }
  if (request.method !== "PATCH" && request.method !== "DELETE")
    throw new PosError(405,"METHOD_NOT_ALLOWED","Unsupported product operation.");
  if (readOnly) throw new PosError(402,"READ_ONLY","The subscription is read only.");
  const command = await Command.read(request,ctx);
  if (command instanceof Response) return command;
  const row = await product.first<Fields>();
  if (!row) missing("Product");
  const {section, revision, changes} = command.body;
  if (revision !== await digest(String(row.state))) conflict("This product changed. Reload it before saving.", "PRODUCT_CHANGED");
  if (request.method === "DELETE") {
    const inUse = () => sql(db, "SELECT " + productInUse + " AS used" + fromProduct, business, id).first<number>("used");
    const rejectUsed = () => conflict("This product is used in a transaction. Unpublish it to hide it.", "PRODUCT_IN_USE");
    if (await inUse()) rejectUsed();
    try {
      return await command.commit(200, {
        manager: true, allowStoreAuthority: true,
        // Recheck within the same transaction in case a sale was recorded after the first read.
        query: `EXISTS(SELECT 1 ${fromProduct} AND ${revisionSql}=? AND NOT ${productInUse})`,
        params: [business, id, row.state],
      }, [
        sql(db, "DELETE FROM products WHERE business_id=? AND id=?", business, id),
        edit.publicMenuVersionStatement(db, business),
      ], { query: "SELECT json_object('id',?,'deleted',json('true'))", params: [id] });
    } catch (error) {
      if (String(error).includes("POS_STATE_CONFLICT") && await inUse()) rejectUsed();
      throw error;
    }
  }
  if (!changes || typeof changes !== "object" || Array.isArray(changes)) invalid("Missing product changes");
  const draft = changes as Fields;
  const writes:D1PreparedStatement[] = [];
  const updates:Fields = {updated_at:new Date().toISOString()};
  async function prices(portions: Portion[], fallback: number) {
    const range = edit.productPriceRange(portions,fallback);
    const result = await edit.productPriceStatements(env,business,id,range.minPrice,portions,undefined);
    if (!result.statements) invalid(result.error ?? "Invalid prices");
    updates.price_cents=range.minPrice; updates.max_price=range.maxPrice;
    writes.push(...result.statements);
  }
  switch (section) {
    case "unpublish":
      updates.is_available = 0;
      break;
    case "basic": {
      updates.name=updates.name_km=field(draft.name_km,250,true);
      updates.name_en=field(draft.name_en,250)||null; updates.name_zh=field(draft.name_zh,250)||null;
      updates.description=field(draft.description,5000); updates.unit=field(draft.unit,40);
      updates.code=field(draft.code,64)||null;
      if (updates.code && await sql(db,"SELECT 1 FROM products WHERE business_id=? AND id<>? AND code=? COLLATE NOCASE",business,id,updates.code).first())
        conflict("This product code is already in use.");
      updates.is_available=flag(draft.is_available); updates.is_featured=flag(draft.is_featured);
      if (Object.hasOwn(draft, "is_active")) updates.is_active=flag(draft.is_active);
      updates.category_id=recordId(draft.category_id,"category");
      if (!await sql(db,"SELECT 1 FROM categories WHERE business_id=? AND id=? AND (is_active=1 OR id=?)",business,updates.category_id,row.category_id).first()) invalid("Choose an active category");
      updates.revenue_group=await productRevenueGroup(db,business,draft.revenue_group,String(row.revenue_group));
      const minor=integer(draft.price_minor,"price",0), amount=minor/(currency==="USD"?100:1);
      if (amount!==Number(row.price_cents) && !JSON.parse(String(row.portions_json)).length) await prices([],amount);
      break;
    }
    case "portions":
    case "modifiers": {
      const key = section === "portions" ? "portions" : "modifierGroups";
      if (!Array.isArray(draft[key])) invalid("Enter valid product options");
      if(section==="modifiers"){
        const uniqueIds=(items:unknown[])=>{
          const ids=items.map(item=>recordId((item as Fields | null)?.id,"modifier ID"));
          if(new Set(ids).size!==ids.length) invalid("Modifier IDs must be unique");
        };
        uniqueIds(draft[key]);
        for(const group of draft[key]){
          if(!Array.isArray(group?.options)) invalid("Enter modifier choices");
          uniqueIds(group.options);
        }
      }
      const previousPortions: Fields[] = JSON.parse(String(row.portions_json));
      const payload = {portions:previousPortions,modifierGroups:JSON.parse(String(row.modifier_groups_json)),[key]:draft[key]};
      const options = await edit.productOptions(payload,db,business,previousPortions);
      if (!options.portions || !options.modifierGroups) invalid(options.error ?? "Invalid product options");
      if(section==="portions"){
        updates.portions_json=JSON.stringify(options.portions);
        await prices(options.portions,Number(row.price_cents));
      } else {
        updates.modifier_groups_json=JSON.stringify(options.modifierGroups);
      }
      break;
    }
    case "pos":
      for (const key of flags) {
        if ((key === "require_select_employee" || key === "allow_sale") && !Object.hasOwn(draft, key)) continue;
        updates[key]=flag(draft[key]);
      }
      break;
    case "printers": {
      updates.allow_send_to_kitchen=flag(draft.allow_send_to_kitchen);
      if(!Array.isArray(draft.kitchen_ids)||!Array.isArray(draft.label_ids)) invalid("Choose printers");
      const kitchen=await productPrinterAssignments(db,business,id,Number(updates.allow_send_to_kitchen),draft.kitchen_ids);
      const labels=await labelPrinterAssignments(db,business,id,draft.label_ids);
      if ("error" in kitchen) invalid(kitchen.error);
      if ("error" in labels) invalid(labels.error);
      writes.push(...kitchen.statements,...labels.statements); break;
    }
    case "menus": {
      if(!await catalog.enabled(db,business,"menus")) throw new PosError(403,"CONTROL_PAGE_DISABLED","Menus are disabled.");
      if (draft.remove_id !== undefined) {
        if (draft.ids !== undefined) invalid("Choose either assignment or removal");
        const menuId = recordId(draft.remove_id, "menu");
        const link = await sql(db, `SELECT m.source FROM menu_products l JOIN menus m
          ON m.business_id=l.business_id AND m.id=l.menu_id
          WHERE l.business_id=? AND l.product_id=? AND l.menu_id=? AND m.deleted_in_admin=0`,
          business, id, menuId).first<string>("source");
        if (!link) missing("Menu assignment");
        if (link === "pos") {
          writes.push(sql(db, `INSERT OR IGNORE INTO menu_product_exclusions(business_id,product_id,menu_id)
            VALUES(?,?,?)`, business, id, menuId));
        }
        writes.push(sql(db, "DELETE FROM menu_products WHERE business_id=? AND product_id=? AND menu_id=?",
          business, id, menuId));
        break;
      }
      if (!Array.isArray(draft.ids) || draft.ids.length>1000) invalid("Choose submenus");
      const ids=[...new Set(draft.ids.map(value=>recordId(value,"menu")))];
      const selected=JSON.stringify(ids);
      const eligible="business_id=?1 AND parent_id IS NOT NULL AND deleted_in_admin=0";
      const requested="SELECT value FROM json_each(?3)";
      const count=await sql(db,"SELECT count(*) AS n FROM menus WHERE business_id=? AND parent_id IS NOT NULL AND deleted_in_admin=0 AND id IN (SELECT value FROM json_each(?))",business,selected).first<number>("n");
      if(count!==ids.length) invalid("Choose submenus belonging to this business");
      const removed=`SELECT m.id FROM menus m JOIN menu_products l ON l.menu_id=m.id AND l.business_id=m.business_id
        WHERE m.business_id=?1 AND m.parent_id IS NOT NULL AND m.deleted_in_admin=0 AND l.product_id=?2
          AND m.id NOT IN (${requested})`;
      // Mirror menu administration: remember removals from synced menus across future imports.
      writes.push(
        sql(db,`INSERT OR IGNORE INTO menu_product_exclusions(business_id,product_id,menu_id)
          SELECT ?1,?2,id FROM menus WHERE source='pos' AND id IN (${removed})`,business,id,selected),
        sql(db,`DELETE FROM menu_products WHERE business_id=?1 AND product_id=?2
          AND menu_id IN (SELECT id FROM menus WHERE ${eligible}) AND menu_id NOT IN (${requested})`,business,id,selected),
        sql(db,`DELETE FROM menu_product_exclusions WHERE business_id=?1 AND product_id=?2 AND menu_id IN (${requested})`,business,id,selected),
        sql(db,`INSERT INTO menu_products(business_id,product_id,menu_id,assigned_in_admin)
          SELECT ?1,?2,id,source='pos' FROM menus WHERE ${eligible} AND id IN (${requested})
          ON CONFLICT(business_id,menu_id,product_id) DO NOTHING`,business,id,selected));
      break;
    }
    case "photo": {
      const mediaId=recordId(draft.media_id,"photo");
      const media=await sql(db,"SELECT object_key FROM media WHERE business_id=? AND id=? AND content_type LIKE 'image/%'",business,mediaId).first<Fields>();
      if(!media) missing("Photo");
      updates.primary_media_id=mediaId;
      updates.image_url=edit.mediaUrl(env,media.object_key,env.PUBLIC_ASSET_BASE.replace(/\/$/,"")+"/"+mediaId);
      // Replace the cover while preserving secondary photos and their order.
      writes.push(sql(db,"DELETE FROM product_images WHERE business_id=? AND product_id=? AND (is_primary=1 OR media_id=? OR media_id=?)",business,id,row.primary_media_id,mediaId),
        sql(db,"INSERT INTO product_images(business_id,product_id,media_id,is_primary,sort_order) VALUES(?,?,?,1,0)",business,id,mediaId));
      break;
    }
    default: invalid("Unknown product section");
  }
  writes.push(sql(db,`UPDATE products SET ${Object.keys(updates).map(k=>k+"=?").join(",")} WHERE business_id=? AND id=?`,...Object.values(updates),business,id),
    edit.publicMenuVersionStatement(db,business));
  return command.commit(200,{manager:true,allowStoreAuthority:true,
    query:`EXISTS(SELECT 1 ${fromProduct} AND ${revisionSql}=?)`,params:[business,id,row.state]},writes,
    {query:"SELECT json_object('id',id) FROM products WHERE business_id=? AND id=?",params:[business,id]});
}


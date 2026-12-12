import { readProductPrinters } from "./productPrinters";
import { businessRevenueGroups } from "./posRevenueGroups";
import { cachedJson, catalogKey, readCachedText, writeCachedText } from "./catalogCache";
import { requireLinePermissions } from "./posPermissions";
import { serviceDurationMinutes } from "./serviceDuration";
import type { PosTaxRule, ProfileConfig } from "../../../shared/posProfile";
import type { Env } from "./index";
import {
  boolean,
  conflict,
  integer,
  invalid,
  list,
  MAX_AMOUNT,
  missing,
  newId,
  object,
  optionalText,
  pagination,
  recordId,
  sql,
  type PosContext,
  type PosCurrency,
  type PosDependencies,
} from "./posApiCore";

function ratio(value: string | number) {
  const match = String(value).match(/^(-?)(\d+)(?:\.(\d+))?(?:e([+-]?\d+))?$/i);
  if (!match)
    conflict(
      "The configured price or exchange rate is invalid",
      "INVALID_PRICING",
    );
  const [, sign, whole, fraction = "", exponent = "0"] = match;
  const scale = fraction.length - Number(exponent);
  if (Math.abs(scale) > 330)
    conflict(
      "The configured price or exchange rate is invalid",
      "INVALID_PRICING",
    );
  const numerator = BigInt(sign + whole + fraction);
  return scale >= 0
    ? [numerator, 10n ** BigInt(scale)]
    : [numerator * 10n ** BigInt(-scale), 1n];
}

const units = (currency: PosCurrency) => (currency === "USD" ? 100n : 1n);
const rounded = (numerator: bigint, denominator: bigint) =>
  numerator < 0n
    ? -((-2n * numerator + denominator) / (2n * denominator))
    : (2n * numerator + denominator) / (2n * denominator);
function bounded(value: bigint) {
  if (value > BigInt(MAX_AMOUNT) || value < -BigInt(MAX_AMOUNT))
    conflict("The amount exceeds the POS limit", "AMOUNT_LIMIT");
  return Number(value);
}

export function saleQuantity(value: unknown) {
  if (typeof value !== "number" || !Number.isFinite(value) || value <= 0 ||
      value > 999 || Math.round(value * 1000) / 1000 !== value)
    invalid("Enter a quantity from 0.001 to 999 with up to three decimal places");
  return value;
}

export function lineGross(unitPrice: number, quantity: number) {
  return bounded(rounded(BigInt(unitPrice) * BigInt(Math.round(quantity * 1000)), 1000n));
}

export function priceMinor(value: number, currency: PosCurrency) {
  const [numerator, denominator] = ratio(value);
  return bounded(rounded(numerator * units(currency), denominator));
}

export function secondaryToPrimary(
  amount: number,
  primary: PosCurrency,
  rate: string,
) {
  const [numerator, denominator] = ratio(rate);
  if (numerator <= 0n)
    conflict(
      "The configured exchange rate must be positive",
      "INVALID_PRICING",
    );
  const secondary = primary === "USD" ? "KHR" : "USD";
  const [amountNumerator, amountDenominator] = ratio(amount);
  return bounded(
    rounded(
      amountNumerator * units(primary) * denominator,
      amountDenominator * units(secondary) * numerator,
    ),
  );
}

export function primaryToSecondary(amount: number, primary: PosCurrency, rate: string) {
  const [numerator, denominator] = ratio(rate);
  if (numerator <= 0n) conflict("Invalid exchange rate", "INVALID_PRICING");
  const secondary = primary === "USD" ? "KHR" : "USD";
  return bounded(rounded(BigInt(amount) * units(secondary) * numerator, units(primary) * denominator));
}

export function saleLineTotals(
  gross: number,
  mode: string,
  bps: number,
  rule: PosTaxRule | null = null,
  discount = 0,
  discountBps: number | null = null,
) {
  const rates = rule
    ? [rule.tax_1_rate, rule.tax_2_rate, rule.tax_3_rate].map(ratio)
    : [[BigInt(bps), 100n], [0n, 1n], [0n, 1n]];
  const afterDiscount = rule ? [
    rule.calculate_tax_1_after_discount,
    rule.calculate_tax_2_after_discount,
    rule.calculate_tax_3_after_discount,
  ] : [true, true, true];
  const parents = [
    [],
    rule?.calculate_tax_2_after_adding_tax_1 ? [0] : [],
    [
      ...(rule?.calculate_tax_3_after_adding_tax_1 ? [0] : []),
      ...(rule?.calculate_tax_3_after_adding_tax_2 ? [1] : []),
    ],
  ];
  let subtotal = gross;
  let taxes = [0n, 0n, 0n];
  const discountFor = (base: number) => discountBps == null
    ? discount
    : Number(rounded(BigInt(base) * BigInt(discountBps), 10000n));
  let amountOff: number;
  if (mode === "inclusive") {
    // Express each level as a share of the pretax price with a common
    // denominator. This allows exact extraction even with compounded rates.
    const scale = rates.reduce((max, [, d]) => d > max ? d : max, 1n) * 100n;
    const base = scale ** 3n;
    const coefficients = (discounted: boolean) => {
      const parts: bigint[] = [];
      for (const [i, [n, d]] of rates.entries()) {
        const input = !discounted || afterDiscount[i] ? base : 0n;
        const prior = parents[i].reduce((sum, parent) => sum + parts[parent], 0n);
        parts.push((input + prior) * (n * (scale / (d * 100n))) / scale);
      }
      return parts;
    };
    const shares = coefficients(false);
    const denominator = base + shares.reduce((sum, share) => sum + share, 0n);
    const extract = (amounts: bigint[], divisor: bigint) => {
      let running = 0n;
      let prior = 0n;
      return amounts.map((amount) => {
        running += amount;
        const cumulative = rounded(running, divisor);
        const component = cumulative - prior;
        prior = cumulative;
        return component;
      });
    };
    taxes = extract(shares.map((share) => BigInt(gross) * share), denominator);
    subtotal = gross - Number(taxes.reduce((sum, tax) => sum + tax, 0n));
    amountOff = discountFor(subtotal);
    if (amountOff > subtotal) invalid("The discount exceeds the line subtotal");
    if (amountOff) {
      const grossBase = BigInt(gross) * base;
      const discountBase = BigInt(amountOff) * denominator;
      const applied = discountBase > grossBase ? grossBase : discountBase;
      const reductions = coefficients(true);
      taxes = extract(
        shares.map((share, i) => grossBase * share - applied * reductions[i]),
        denominator * base,
      );
    }
  } else {
    amountOff = discountFor(subtotal);
    if (amountOff > subtotal) invalid("The discount exceeds the line subtotal");
    if (mode === "exclusive") {
      for (const [i, [n, d]] of rates.entries()) {
        const net = BigInt(subtotal - (afterDiscount[i] ? amountOff : 0));
        const prior = parents[i].reduce((sum, parent) => sum + taxes[parent], 0n);
        taxes[i] = rounded((net + prior) * n, d * 100n);
      }
    }
  }
  const [tax1, tax2, tax3] = taxes.map(bounded);
  const tax = bounded(taxes.reduce((sum, amount) => sum + amount, 0n));
  return {
    subtotal_minor: subtotal,
    discount_minor: amountOff,
    tax_1_amount: tax1,
    tax_2_amount: tax2,
    tax_3_amount: tax3,
    tax_minor: tax,
    total_minor: subtotal - amountOff + tax,
  };
}

export function activeCatalogNodes(mode: "menu" | "category") {
  const isMenu = mode === "menu";
  const table = isMenu ? "menus" : "categories";
  return `WITH RECURSIVE active_nodes AS (
      SELECT id,parent_id FROM ${table} WHERE business_id=?1 AND is_active=1 AND parent_id IS NULL
        ${isMenu ? "AND deleted_in_admin=0" : ""}
      UNION
      SELECT node.id,node.parent_id FROM ${table} node JOIN active_nodes parent ON parent.id=node.parent_id
      WHERE node.business_id=?1 AND node.is_active=1 ${isMenu ? "AND node.deleted_in_admin=0" : ""}
    )`;
}

export function catalogProductQuery(
  businessId: string,
  config: Pick<PosContext["config"], "catalog_mode" | "selected_ids">,
  { menuId, includeSaleDisabled = false }: { menuId?: string; includeSaleDisabled?: boolean } = {},
) {
  const mode = config.catalog_mode;
  const isMenu = mode === "menu";
  const table = isMenu ? "menus" : "categories";
  const selectedIds = config.selected_ids ?? null;
  const params = [businessId, JSON.stringify(selectedIds)];
  let scope = selectedIds === null
    ? `${activeCatalogNodes(mode)}, selected_nodes(id) AS (SELECT id FROM active_nodes WHERE ?2='null')`
    : `${activeCatalogNodes(mode)}, selected_nodes(id) AS (
      SELECT id FROM active_nodes
      WHERE id IN (SELECT value FROM json_each(?2))
      UNION
      SELECT node.id FROM active_nodes node JOIN selected_nodes parent ON node.parent_id=parent.id
    )`;
  let catalogNodes = "selected_nodes";
  if (menuId) {
    params.push(menuId);
    scope += `, menu_subtree(id) AS (
      SELECT id FROM selected_nodes WHERE id=?3
      UNION
      SELECT node.id FROM active_nodes node JOIN menu_subtree parent ON node.parent_id=parent.id
    )`;
    catalogNodes = "menu_subtree";
  }
  const assignment = `FROM menu_products mp JOIN ${catalogNodes} node ON node.id=mp.menu_id
      WHERE mp.business_id=p.business_id AND mp.product_id=p.id
      AND NOT EXISTS (SELECT 1 FROM menu_product_exclusions x
        WHERE x.business_id=mp.business_id AND x.menu_id=mp.menu_id AND x.product_id=mp.product_id)`;
  const products = `${scope}
    SELECT p.id,p.code,p.sort_order AS sortOrder,p.category_id AS categoryId,p.revenue_group AS revenueGroup,
      ${isMenu ? "(SELECT COALESCE(NULLIF(c.name_km,''),c.name) FROM categories c WHERE c.id=p.category_id AND c.business_id=p.business_id)" : "NULL"} AS categoryName,
      COALESCE(NULLIF(p.name_km,''),p.name) AS name,
      p.name_km AS nameKm,p.name_en AS nameEn,p.name_zh AS nameZh,p.description,p.unit,p.image_url AS imageUrl,
      p.price_cents AS priceCents,p.portions_json AS portionsJson,p.modifier_groups_json AS modifierGroupsJson,
      p.allow_discount AS allowDiscount,p.allow_change_price AS allowChangePrice,
      p.is_open_product AS isOpenProduct,p.allow_free AS allowFree,
      p.allow_append_quantity AS allowAppendQuantity,
      p.is_open_quantity AS isOpenQuantity,p.is_open_price AS isOpenPrice,
      p.require_select_employee AS requireSelectEmployee,
      p.allow_sale AS allowSale,p.is_active AS isActive,
      p.product_type AS productType,p.service_duration_min AS serviceDurationMin,
      p.allow_send_to_kitchen AS allowSendToKitchen,
      ${isMenu ? `(SELECT json_group_array(mp.menu_id) ${assignment})` : "'[]'"} AS menuIds
    FROM products p WHERE p.business_id=?1 AND p.is_active=1
      ${includeSaleDisabled ? "" : "AND p.allow_sale=1"}
      AND ${isMenu ? `EXISTS (SELECT 1 ${assignment})` : "p.category_id IN (SELECT id FROM selected_nodes)"}
      AND (json_array_length(p.portions_json)=0 OR EXISTS (
        SELECT 1 FROM json_each(p.portions_json) WHERE json_extract(value,'$.branchId') IS NULL
          OR json_extract(value,'$.branchId')=?
      ))`;
  const nodes = `${scope}
    SELECT node.id,CASE WHEN node.parent_id IN (SELECT id FROM ${catalogNodes}) THEN node.parent_id END AS parent_id,
      COALESCE(NULLIF(node.name_km,''),${isMenu ? "NULLIF(node.name_en,''),node.name_zh" : "node.name"}) AS name,
      node.name_km,node.name_en,node.name_zh,node.sort_order,
      node.image_url,node.image_media_id,photo.object_key AS image_object_key
    FROM ${table} node JOIN ${catalogNodes} selected ON selected.id=node.id
    LEFT JOIN media photo ON photo.id=node.image_media_id AND photo.business_id=node.business_id
    WHERE node.business_id=?1 ORDER BY node.sort_order,node.id`;
  return { products, nodes, params };
}

function catalogScope(context: PosContext, menuId?: string) {
  return catalogProductQuery(
    context.identity.business_id,
    context.config,
    { menuId },
  );
}

function catalogPricing(env: Env, deps: PosDependencies, context: PosContext) {
  const identity = context.identity;
  return deps.pricing(
    env,
    identity.business_id,
    context.config.default_price_list_id ? "manual" : identity.pricing_mode,
    context.config.default_price_list_id ?? identity.default_price_list_id,
    identity.timezone,
  );
}

async function priced(
  env: Env,
  deps: PosDependencies,
  context: PosContext,
  products: Record<string, unknown>[],
  ruleIds: string[] = [],
  pricing?: Awaited<ReturnType<typeof catalogPricing>>,
) {
  pricing ??= await catalogPricing(env, deps, context);
  const identity = context.identity;
  const prices = await sql(
    context.db,
    `SELECT p.price_list_id AS priceListId,p.product_id AS productId,
      p.target_key AS targetKey,p.price_amount AS priceCents
     FROM json_each(?3) selected CROSS JOIN product_prices p ON p.business_id=?1 AND p.product_id=selected.value
     WHERE p.price_list_id IN (SELECT value FROM json_each(?2))`,
    identity.business_id,
    JSON.stringify([...new Set([pricing.normalId, pricing.activeId, ...ruleIds])]),
    JSON.stringify([...new Set(products.map((product) => product.id))]),
  ).all<Record<string, unknown>>();
  const normal = deps.priceMap(prices.results, pricing.normalId);
  const active = deps.priceMap(prices.results, pricing.activeId);
  const maps = new Map([[pricing.normalId, normal], [pricing.activeId, active]]);
  const pricesFor = (id: string) => {
    let map = maps.get(id);
    if (!map) {
      map = deps.priceMap(prices.results, id);
      maps.set(id, map);
    }
    return map;
  };
  const productAtPrice = (product: Record<string, unknown>, listId: string) =>
    deps.pricedProduct(product, normal, pricesFor(listId), context.profile.branch_id);
  return {
    active,
    priceRows: prices.results,
    pricing,
    pricesFor,
    productAtPrice,
    products: products.flatMap((product) => {
      const entry = productAtPrice(product, pricing.activeId);
      return entry ? [entry] : [];
    }),
  };
}

function registerPriceLists(context: PosContext, ids?: string[]) {
  return sql(context.db,
    `SELECT id,name,is_normal FROM price_lists WHERE business_id=? AND is_archived=0
      ${ids ? "AND id IN (SELECT value FROM json_each(?))" : ""}
      ORDER BY is_normal DESC,name COLLATE NOCASE,id`,
    context.identity.business_id, ...(ids ? [JSON.stringify(ids)] : []),
  ).all<{ id: string; name: string; is_normal: number }>().then(result => result.results);
}

function modifierGroups(value: unknown[], currency: PosCurrency) {
  return (
    value as Array<{
      id: string;
      required: boolean;
      multiple: boolean;
      labelKm: string;
      labelEn: string;
      labelZh: string;
      options: Record<string, unknown>[];
    }>
  ).map((group) => ({
    id: group.id,
    required: Boolean(group.required),
    multiple: Boolean(group.multiple),
    label_km: group.labelKm,
    label_en: group.labelEn,
    label_zh: group.labelZh,
    options: group.options.map((option) => ({
      id: String(option.id),
      label_km: String(option.labelKm ?? ""),
      label_en: String(option.labelEn ?? ""),
      label_zh: String(option.labelZh ?? ""),
      prefix: String(option.prefix ?? ""),
      price_minor: priceMinor(Number(option.priceCents ?? 0), currency),
    })),
  }));
}

export async function getCatalog(
  env: Env,
  deps: PosDependencies,
  context: PosContext,
  url: URL,
  ifNoneMatch: string | null = null,
) {
  const rawMenuId = url.searchParams.get("menu_id");
  const menuId = rawMenuId === null ? undefined : recordId(rawMenuId, "menu_id");
  if (menuId && context.config.catalog_mode !== "menu")
    invalid("menu_id requires a menu-based POS profile");

  const query = optionalText(url.searchParams.get("query"), "product search", 120);
  const productId = url.searchParams.has("product_id") ? recordId(url.searchParams.get("product_id"), "product_id") : null;
  const { limit, offset, page } = pagination(url);
  const { currency, catalog_version, business_id } = context.identity;
  const pricing = await catalogPricing(env, deps, context);
  // Browse pages are shared across authorized operators. Free-text searches
  // and individual product reads can have unbounded cardinality.
  const revision = !productId && !query ? await catalogKey("pos-v9", [
    business_id, catalog_version, context.profile.id, context.profile.version, context.profile.branch_id,
    context.config.catalog_mode, context.config.selected_ids, context.config.default_menu_id, menuId,
    pricing.normalId, pricing.activeId, currency, env.PUBLIC_ASSET_BASE, env.PUBLIC_MEDIA_BASE,
  ]) : null;
  const key = revision && `${revision}:${page}:${limit}`;
  const etag = `W/"${key}"`;
  const headers = { "content-type": "application/json; charset=utf-8", "cache-control": "private, no-store",
    ...(key && revision ? { etag, "x-catalog-revision": revision } : {}),
  };
  if (key && !menuId && ifNoneMatch === etag)
    return new Response(null, { status: 304, headers: { ...headers, "x-catalog-cache": "REVALIDATED" } });
  if (key) {
    const cached = await readCachedText(env.CATALOG_CACHE, key);
    if (cached !== null) {
      const hit = { ...headers, "x-catalog-cache": "HIT" };
      if (ifNoneMatch === etag) return new Response(null, { status: 304, headers: hit });
      return new Response(cached, { headers: hit });
    }
  }
  const { products, nodes, params } = catalogScope(context, menuId);
  const searchParameter = "?" + (params.length + 2);
  // D1's LIKE pattern limit counts UTF-8 bytes; Khmer names can exceed it.
  const productSearch = ["p.code", "p.name", "p.name_km", "p.name_en", "p.name_zh"]
    .map(column => `instr(lower(COALESCE(${column},'')),lower(${searchParameter}))>0`).join(" OR ");
  const searchFilter = productId ? ` AND p.id=${searchParameter}` : query
    ? ` AND (${productSearch})` : "";
  const readNodes = async () => (await sql(context.db, nodes, ...params).all<Record<string, unknown>>()).results;
  const [productRows, nodeRows] = await Promise.all([
    sql(
      context.db,
      products + searchFilter + " ORDER BY p.sort_order,p.id LIMIT ? OFFSET ?",
      ...params,
      context.profile.branch_id,
      ...(productId ? [productId] : query ? [query] : []),
      limit + 1,
      offset,
    ).all<Record<string, unknown>>(),
    menuId ? readNodes() : cachedJson(env.CATALOG_CACHE, await catalogKey("pos-nodes-v1",
      [business_id, catalog_version, context.profile.id, context.profile.version,
        context.config.catalog_mode, context.config.selected_ids]), readNodes),
  ]);
  if (menuId && !nodeRows.length) missing("Menu");
  const publicMediaBase = env.PUBLIC_MEDIA_BASE?.trim().replace(/\/$/, "");
  const publicAssetBase = env.PUBLIC_ASSET_BASE?.trim().replace(/\/$/, "");
  const pageProductIds = productRows.results.slice(0, limit).map(product => String(product.id));
  const [priceLists, revenueGroups, { kitchen: printersByProduct, labels: labelsByProduct }, menuLabels] = await Promise.all([
    registerPriceLists(context),
    businessRevenueGroups(context.db, business_id),
    readProductPrinters(context.db,context.identity.business_id,
      pageProductIds),
    context.config.catalog_mode === "category" && pageProductIds.length
      ? sql(context.db, `${activeCatalogNodes("menu")}
          SELECT mp.product_id,m.id,m.name_km,m.name_en,m.name_zh,
            (WITH RECURSIVE parents(id,parent_id) AS (
              SELECT id,parent_id FROM active_nodes WHERE id=m.id
              UNION ALL
              SELECT n.id,n.parent_id FROM active_nodes n JOIN parents p ON n.id=p.parent_id
            ) SELECT json_group_array(id) FROM parents WHERE id<>m.id) AS ancestor_ids
          FROM menu_products mp JOIN active_nodes n ON n.id=mp.menu_id
          JOIN menus m ON m.business_id=mp.business_id AND m.id=n.id
          WHERE mp.business_id=?1 AND mp.product_id IN (SELECT value FROM json_each(?2))
            AND NOT EXISTS (SELECT 1 FROM menu_product_exclusions x WHERE x.business_id=mp.business_id
              AND x.menu_id=mp.menu_id AND x.product_id=mp.product_id)`,
          context.identity.business_id, JSON.stringify(pageProductIds))
          .all<{ product_id: string; id: string; ancestor_ids: string; name_km: string; name_en: string; name_zh: string }>()
          .then(rows => rows.results)
      : [],
  ]);
  const groupNames = new Map(revenueGroups.groups.map(group => [group.id, group.name]));
  const categoryNames = new Map(nodeRows.map(node => [node.id, node.name]));
  const menusByProduct = new Map<string, { id: string; ancestor_ids: string[]; name: string; name_km: string; name_en: string; name_zh: string }[]>();
  for (const { product_id, ancestor_ids, ...labels } of menuLabels) {
    const assigned = menusByProduct.get(product_id) ?? [];
    assigned.push({ ...labels, ancestor_ids: JSON.parse(ancestor_ids), name: labels.name_km || labels.name_en || labels.name_zh });
    menusByProduct.set(product_id, assigned);
  }
  const result = await priced(
    env,
    deps,
    context,
    productRows.results.slice(0, limit),
    priceLists.map(rule => rule.id),
    pricing,
  );
  const normalProducts = new Map(productRows.results.slice(0, limit).map(product => [
    product.id, result.productAtPrice(product, result.pricing.normalId),
  ]));
  const priceVariants = new Map<string, [string, number][]>();
  for (const row of result.priceRows) {
    const key = `${row.productId}:${row.targetKey}`;
    const variants = priceVariants.get(key) ?? [];
    variants.push([String(row.priceListId), priceMinor(Number(row.priceCents), currency)]);
    priceVariants.set(key, variants);
  }
  const variantsFor = (key: string) => Object.fromEntries(priceVariants.get(key) ?? []);
  const body = JSON.stringify({
    catalog_version,
    currency,
    price_list_id: result.pricing.activeId,
    normal_price_list_id: result.pricing.normalId,
    price_lists: priceLists.map(({ id, name, is_normal }) => ({ id, name, is_normal: Boolean(is_normal) })),
    mode: context.config.catalog_mode,
    selected_ids: context.config.selected_ids ?? null,
    default_menu_id: context.config.catalog_mode === "menu" ? context.config.default_menu_id ?? null : null,
    nodes: nodeRows.map(({ image_media_id, image_object_key, ...node }) => ({
      ...node,
      image_url: publicMediaBase && image_object_key
        ? `${publicMediaBase}/${String(image_object_key).split("/").map(encodeURIComponent).join("/")}`
        : node.image_url || (publicAssetBase && image_media_id
          ? `${publicAssetBase}/${image_media_id}` : null),
    })),
    page,
    page_size: limit,
    has_more: productRows.results.length > limit,
    products: result.products.map((product) => ({
      id: product.id,
      code: product.code,
      sort_order: product.sortOrder,
      name: product.name,
      name_km: product.nameKm,
      name_en: product.nameEn,
      name_zh: product.nameZh,
      description: product.description,
      unit: product.unit,
      allow_discount: Boolean(product.allowDiscount),
      allow_change_price: Boolean(product.allowChangePrice),
      is_open_product: Boolean(product.isOpenProduct),
      allow_free: Boolean(product.allowFree),
      allow_append_quantity: Boolean(product.allowAppendQuantity),
      is_open_quantity: Boolean(product.isOpenQuantity),
      is_open_price: Boolean(product.isOpenPrice),
      require_select_employee: Boolean(product.requireSelectEmployee),
      allow_sale: Boolean(product.allowSale),
      product_type: product.productType,
      service_duration_min: product.serviceDurationMin,
      is_active: Boolean(product.isActive),
      allow_send_to_kitchen: Boolean(product.allowSendToKitchen),
      label_printers: labelsByProduct.get(String(product.id)) ?? [],
      printers: product.allowSendToKitchen ? printersByProduct.get(String(product.id)) ?? [] : [],
      image_url: product.imageUrl,
      category_id: product.categoryId,
      revenue_group: product.revenueGroup,
      revenue_group_name: groupNames.get(String(product.revenueGroup)) ?? (product.revenueGroup === "general" ? "General" : product.revenueGroup),
      category_name: context.config.catalog_mode === "category" ? categoryNames.get(product.categoryId) : product.categoryName,
      menu_ids: JSON.parse(String(product.menuIds)),
      ...(context.config.catalog_mode === "category" && { menu_labels: menusByProduct.get(String(product.id)) ?? [] }),
      price_minor: priceMinor(product.priceCents, currency),
      normal_price_minor: priceMinor(normalProducts.get(product.id)?.priceCents ?? product.priceCents, currency),
      prices_by_list: variantsFor(`${product.id}:base`),
      price_list_id: result.active.has(`${product.id}:base`)
        ? result.pricing.activeId
        : result.pricing.normalId,
      portions: product.portions.map((portion) => ({
        id: portion.id,
        label: [portion.label, portion.labelKm, portion.labelEn, portion.labelZh]
          .map(value => String(value ?? '').trim()).find(Boolean) || 'Normal',
        label_km: portion.labelKm,
        label_en: portion.labelEn,
        label_zh: portion.labelZh,
        duration_min: serviceDurationMinutes(portion.durationMin),
        price_minor: priceMinor(Number(portion.priceCents), currency),
        unit: portion.unit ?? product.unit ?? null,
        normal_price_minor: priceMinor(Number(
          normalProducts.get(product.id)?.portions.find(entry => entry.id === portion.id)?.priceCents ?? portion.priceCents,
        ), currency),
        prices_by_list: variantsFor(`${product.id}:${portion.id}`),
        price_list_id: result.active.has(`${product.id}:${portion.id}`)
          ? result.pricing.activeId
          : result.pricing.normalId,
      })),
      modifier_groups: modifierGroups(product.modifierGroups, currency),
    })),
  });
  if (key && (page === 1 || productRows.results.length))
    await writeCachedText(env.CATALOG_CACHE, key, body);
  return new Response(body, { headers: { ...headers, "x-catalog-cache": key ? "MISS" : "BYPASS" } });
}

export function saleLineEdits(line: Record<string, unknown>) {
  const free = line.is_free === undefined ? false : boolean(line.is_free, "is_free");
  const discount = integer(line.discount_minor ?? 0, "discount_minor", 0);
  const discountBps = line.discount_bps == null
    ? null
    : integer(line.discount_bps, "discount_bps", 1, 10000);
  const discountNote = optionalText(line.discount_note, "discount note", 250);
  const freeReason = optionalText(line.free_reason, "free item reason", 250);
  if (free && (discount !== 0 || discountBps != null)) invalid("A free item cannot have a line discount");
  if (discountNote != null && discount === 0 && discountBps == null)
    invalid("A discount note requires a line discount");
  if (!free && freeReason != null) invalid("A free item reason requires a free item");
  return {
    base_price_override_minor: line.base_price_override_minor == null
      ? null
      : integer(line.base_price_override_minor, "base_price_override_minor", 0),
    is_free: free,
    free_reason: freeReason,
    discount_minor: discount,
    discount_bps: discountBps,
    discount_note: discountNote,
    note: optionalText(line.note, "line note"),
    price_change_reason: optionalText(line.price_change_reason, "price change reason", 250),
  };
}

export async function saleLines(
  env: Env,
  deps: PosDependencies,
  context: PosContext,
  value: unknown,
  currency: PosCurrency,
  taxMode: string,
  taxRate: number,
  taxRule: PosTaxRule | null,
  saved: Record<string, unknown>[] = [],
  bookingPrices?: { unit?: string; modifierPrices?: Map<string, number> }[],
  keepBookingPrices = false,
) {
  const inputs = list(value, "lines", 60).map((entry) => {
    const line = object(entry);
    const previous = saved.find(old => line.line_key != null && old.line_key === line.line_key);
    requireLinePermissions(context, line, previous);
    const modifiers = list(line.modifier_ids ?? [], "modifier_ids", 120).map(
      (id) => recordId(id, "modifier ID"),
    );
    if (new Set(modifiers).size !== modifiers.length)
      invalid("Modifier IDs must be distinct");
    return {
      productId: recordId(line.product_id, "product_id"),
      productName: line.product_name,
      portionId:
        line.portion_id == null
          ? null
          : recordId(line.portion_id, "portion_id"),
      modifiers,
      quantity: saleQuantity(line.quantity),
      edits: saleLineEdits(line),
      priceListId: line.price_list_id == null
        ? undefined
        : line.price_list_id === "" ? "" : recordId(line.price_list_id, "price_list_id"),
      previous,
    };
  });
  if (!inputs.length) invalid("A bill needs at least one line");
  const productIds = [...new Set(inputs.map((line) => line.productId))];
  const readProducts = async (config: Pick<ProfileConfig, "catalog_mode" | "selected_ids">, ids: string[]) => {
    // Pricing also resolves items already saved on bills or imported from bookings.
    const scope = catalogProductQuery(context.identity.business_id, config, { includeSaleDisabled: true });
    const { results } = await sql(
      context.db,
      scope.products + " AND p.id IN (SELECT value FROM json_each(?4))",
      ...scope.params,
      context.profile.branch_id,
      JSON.stringify(ids),
    ).all<Record<string, unknown>>();
    return results;
  };
  const rows = await readProducts(context.config, productIds);
  if (rows.length < productIds.length && context.profile.pending_config_json) {
    const active: ProfileConfig = JSON.parse(context.profile.config_json);
    if (active.catalog_mode !== context.config.catalog_mode ||
        JSON.stringify(active.selected_ids) !== JSON.stringify(context.config.selected_ids)) {
      const found = new Set(rows.map(row => row.id));
      // Keep pricing lines from bills and queued orders made before Reload.
      // The register's catalog response only includes the saved selection.
      rows.push(...await readProducts(active, productIds.filter(id => !found.has(id))));
    }
  }
  // Another profile edit may change the selection again before an existing
  // bill is settled. Resolve retained items even after that intermediate
  // selection is gone, while still checking product and branch availability.
  if (rows.length < productIds.length && (saved.length || bookingPrices != null)) {
    const retained = new Set(bookingPrices != null ? productIds : saved.map(line => line.product_id));
    for (const mode of ["category", "menu"] as const) {
      const found = new Set(rows.map(row => row.id));
      const remaining = productIds.filter(id => retained.has(id) && !found.has(id));
      if (!remaining.length) break;
      rows.push(...await readProducts({ catalog_mode: mode, selected_ids: null }, remaining));
    }
  }
  const ruleIds = [...new Set(inputs.flatMap(input => input.priceListId ? [input.priceListId] : []))];
  if (ruleIds.length > 0) {
    const available = new Set((await registerPriceLists(context, ruleIds)).map(rule => rule.id));
    for (const input of inputs) {
      const id = input.priceListId;
      if (id && !available.has(id) &&
          !(input.previous?.price_list_id === id &&
            input.previous.product_id === input.productId &&
            input.previous.portion_id === input.portionId)) {
        conflict("The selected price list is no longer available", "PRICE_LIST_UNAVAILABLE");
      }
    }
  }
  const result = await priced(env, deps, context, rows, ruleIds);
  const products = new Map(rows.map(product => [product.id, product]));
  return inputs.map((input, index) => {
    const raw = products.get(input.productId);
    const activeId = input.priceListId ?? result.pricing.activeId;
    const product = raw && result.productAtPrice(raw, activeId);
    if (!product)
      conflict(
        "A product is unavailable for this profile",
        "SELECTION_CHANGED",
      );
    let productName = product.name;
    if (product.isOpenProduct) {
      const customName = optionalText(input.productName ?? input.previous?.product_name, "open product name", 250);
      if (!customName || (input.edits.base_price_override_minor == null && !input.previous))
        invalid("An open product needs a name and a price");
      productName = customName;
    }
    const portion = product.portions.find(
      (entry) => entry.id === input.portionId,
    );
    if ((product.portions.length || input.portionId) && !portion) {
      conflict("Choose an available portion", "SELECTION_CHANGED");
    }
    const bookingPrice = bookingPrices?.[index];
    const previousModifiers = input.previous?.modifiers as { id: string; price_minor: number }[] | undefined;
    const keepModifiers = keepBookingPrices && previousModifiers &&
      input.previous?.product_id === input.productId && input.previous?.portion_id === input.portionId &&
      input.previous?.base_price_override_minor != null &&
      input.previous.base_price_override_minor === input.edits.base_price_override_minor &&
      input.modifiers.length === previousModifiers.length && previousModifiers.every(option => input.modifiers.includes(option.id));
    const modifiers = modifierGroups(product.modifierGroups, currency).flatMap(
      (group) => {
        const selected = group.options.filter((option) =>
          input.modifiers.includes(option.id),
        );
        if (
          (group.required && !selected.length) ||
          (!group.multiple && selected.length > 1)
        ) {
          conflict(
            "Modifier selections do not satisfy this product's rules",
            "SELECTION_CHANGED",
          );
        }
        return selected.map(option => ({
          ...option,
          group_id: group.id,
          price_minor: bookingPrice?.modifierPrices?.get(option.id) ??
            (keepModifiers ? previousModifiers?.find(saved => saved.id === option.id)?.price_minor : undefined) ??
            option.price_minor,
        }));
      },
    );
    if (modifiers.length !== input.modifiers.length)
      conflict("A modifier is unavailable", "SELECTION_CHANGED");
    const base = priceMinor(
      Number(portion?.priceCents ?? product.priceCents),
      currency,
    );
    const unitPrice = input.edits.is_free
      ? 0
      : (input.edits.base_price_override_minor ?? base) +
        modifiers.reduce((sum, option) => sum + option.price_minor, 0);
    const gross = lineGross(unitPrice, input.quantity);
    if (unitPrice < 0)
      conflict(
        "The selected options produce a negative line price",
        "INVALID_PRICING",
      );
    if (gross > MAX_AMOUNT)
      conflict("The line amount exceeds the POS limit", "AMOUNT_LIMIT");
    const key = `${input.productId}:${input.portionId ?? "base"}`;
    return {
      id: newId("posl"),
      line_number: index + 1,
      product_id: input.productId,
      product_code: product.code,
      product_name: productName,
      allow_discount: input.previous && input.previous.product_id === input.productId
        ? Number(input.previous.allow_discount) : Number(Boolean(product.allowDiscount)),
      unit: bookingPrice?.unit ?? (keepBookingPrices && input.previous?.product_id === input.productId &&
        input.previous?.portion_id === input.portionId && typeof input.previous.unit === "string"
        ? input.previous.unit : portion?.unit ?? product.unit ?? null),
      portion_id: input.portionId,
      service_duration_min: (input.previous?.product_id === input.productId &&
        input.previous?.portion_id === input.portionId
        ? serviceDurationMinutes(input.previous.service_duration_min) : null)
        ?? serviceDurationMinutes(portion?.durationMin)
        ?? serviceDurationMinutes(product.serviceDurationMin),
      portion_name: portion
        ? [portion.label, portion.labelKm, portion.labelEn, portion.labelZh]
            .map(value => String(value ?? '').trim()).find(Boolean) || 'Normal'
        : null,
      price_list_id: result.pricesFor(activeId).has(key)
        ? activeId
        : result.pricing.normalId,
      modifiers,
      quantity: input.quantity,
      unit_price_minor: unitPrice,
      ...input.edits,
      ...saleLineTotals(gross, taxMode, taxRate, taxRule, input.edits.discount_minor, input.edits.discount_bps),
    };
  });
}

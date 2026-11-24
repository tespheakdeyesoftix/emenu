import {
  compileDesign,
  receiptCopies,
  designTypes,
  type Design,
  type DesignSet,
  type Layout,
} from "../receiptDesign";
import { starterDesigns } from "../receiptStarters";
import { posReceiptLimits } from "../../../shared/posReceipts";
import {
  bodyOf,
  boolean,
  choice,
  conflict,
  integer,
  invalid,
  missing,
  object,
  recordId,
  respond,
  sql,
  string,
} from "./posApiCore";

type Compiled = Design & { layout: Layout };
function compile(template: Design): Compiled {
  try {
    return { ...template, layout: compileDesign(template.yaml, template.type) };
  } catch (cause) {
    return invalid(
      template.name +
        ": " +
        (cause instanceof Error ? cause.message : "Invalid YAML"),
    );
  }
}
const starters = starterDesigns().map(compile);

function storedTemplates(json: string | null): Compiled[] {
  if (!json) return starters;
  return (JSON.parse(json) as Compiled[]).map((template) => ({
    ...template,
    is_default: template.is_default ?? template.enabled,
    ...receiptCopies(template.type, template),
  }));
}

function readCopies(
  row: Record<string, unknown>,
  type: Design["type"],
  previous?: Design,
) {
  const validate = (key: string, value: unknown) =>
    integer(
      value,
      key,
      posReceiptLimits.copies.min,
      posReceiptLimits.copies.max,
    );
  const legacy =
    row.print_copies === undefined
      ? undefined
      : validate("print_copies", row.print_copies);
  if (type !== "pos_receipt")
    return { print_copies: legacy ?? previous?.print_copies ?? 1 };
  const requested =
    row.request_bill_copies === undefined
      ? undefined
      : validate("request_bill_copies", row.request_bill_copies);
  const closed =
    row.close_sale_copies === undefined
      ? undefined
      : validate("close_sale_copies", row.close_sale_copies);
  const changedLegacy = legacy !== previous?.print_copies ? legacy : undefined;
  // An older editor may echo the split fields while editing only its single copy count.
  if (
    changedLegacy !== undefined &&
    (requested === undefined || requested === previous?.request_bill_copies) &&
    (closed === undefined || closed === previous?.close_sale_copies)
  ) {
    return receiptCopies(type, { print_copies: legacy });
  }
  return receiptCopies(type, {
    print_copies: legacy,
    request_bill_copies:
      requested ?? changedLegacy ?? previous?.request_bill_copies,
    close_sale_copies: closed ?? changedLegacy ?? previous?.close_sale_copies,
  });
}

export async function registerReceiptDesigns(
  db: D1Database,
  profileId: string,
) {
  const row = await sql(
    db,
    `SELECT b.name, b.logo_url, b.phone, b.address, branch.phone AS branch_phone,
    branch.address AS branch_address, d.revision, d.templates_json
    FROM pos_profiles p JOIN businesses b ON b.id=p.business_id JOIN branches branch ON branch.id=p.branch_id
    LEFT JOIN pos_receipt_designs d ON d.profile_id=p.id WHERE p.id=?`,
    profileId,
  ).first<{
    name: string;
    logo_url: string | null;
    phone: string;
    address: string;
    branch_phone: string;
    branch_address: string;
    revision: number | null;
    templates_json: string | null;
  }>();
  if (!row) return missing("Profile");
  const templates = storedTemplates(row.templates_json);
  const khmerName = /[\u1780-\u17ff]/u.test(row.name);
  return {
    version: 1,
    revision: row.revision ?? 0,
    business: {
      name_km: khmerName ? row.name : "",
      name_en: khmerName ? "" : row.name,
      contact: [
        row.branch_address || row.address,
        row.branch_phone || row.phone,
      ]
        .filter(Boolean)
        .join(" · "),
      logo_url: row.logo_url,
      vattin: "",
    },
    templates: templates.map(({ yaml, ...template }) => template),
  };
}

export async function adminReceiptDesigns(
  request: Request,
  db: D1Database,
  auth: { userId: string; businessId: string; sessionType: string },
  id: string,
  mediaUrl: (objectKey: string, id: string) => string,
) {
  const membership = await sql(
    db,
    `SELECT m.can_edit_receipt_designs, d.revision, d.templates_json,
     json_extract(p.config_json,'$.assets.print_logo_url') AS print_logo_url
    FROM pos_profiles p JOIN memberships m ON m.business_id=p.business_id
    LEFT JOIN pos_receipt_designs d ON d.profile_id=p.id
    WHERE p.id=? AND p.business_id=? AND m.user_id=?`,
    id,
    auth.businessId,
    auth.userId,
  ).first<{
    can_edit_receipt_designs: number;
    revision: number | null;
    templates_json: string | null;
    print_logo_url: string | null;
  }>();
  if (!membership) return missing("Profile");
  const canEdit =
    auth.sessionType === "support" || membership.can_edit_receipt_designs === 1;
  if (request.method === "GET") {
    return respond({
      revision: membership.revision ?? 0,
      can_edit: canEdit,
      assets: { print_logo_url: membership.print_logo_url },
      templates: storedTemplates(membership.templates_json).map(
        ({ layout, ...design }) => design,
      ),
    } satisfies DesignSet);
  }
  if (request.method !== "PUT")
    return respond({ error: "Method not allowed" }, 405);
  if (!canEdit)
    return respond(
      { error: "Receipt template editing permission required" },
      403,
    );
  const body = await bodyOf(request);
  const revision = integer(body.revision, "revision", 0, 2147483646);
  if (!Array.isArray(body.templates) || body.templates.length > 24)
    invalid("Choose up to 24 templates.");
  const saved = new Map(
    storedTemplates(membership.templates_json).map((t) => [t.id, t]),
  );
  const templates = body.templates.map((value) => {
    const row = object(value);
    const id = recordId(row.id, "template ID");
    const type = choice(row.type, "template type", designTypes);
    const previous = saved.get(id);
    return compile({
      id,
      name: string(row.name, "template name", 100),
      type,
      enabled: boolean(row.enabled, "enabled"),
      ...readCopies(row, type, previous?.type === type ? previous : undefined),
      is_default: boolean(
        row.is_default === undefined ? row.enabled : row.is_default,
        "is_default",
      ),
      yaml:
        typeof row.yaml === "string"
          ? row.yaml
          : invalid("Expected YAML source"),
    });
  });
  if (new Set(templates.map((t) => t.id)).size !== templates.length)
    invalid("Duplicate template IDs.");
  for (const type of designTypes) {
    const group = templates.filter((t) => t.type === type);
    if (!group.length || group.filter((t) => t.is_default).length > 1)
      invalid("Keep at least one template and at most one default per type.");
    if (group.some((t) => t.is_default && !t.enabled))
      invalid("A default template must be active.");
  }
  const writeTemplates = sql(
    db,
    `INSERT INTO pos_receipt_designs(profile_id,revision,templates_json)
    SELECT ?,1,? WHERE ?=0 OR EXISTS(SELECT 1 FROM pos_receipt_designs WHERE profile_id=? AND revision=?)
    ON CONFLICT(profile_id) DO UPDATE SET templates_json=excluded.templates_json,revision=revision+1 WHERE revision=?`,
    id,
    JSON.stringify(templates),
    revision,
    id,
    revision,
    revision,
  );
  const writes = [writeTemplates];
  if ("print_logo_media_id" in body) {
    let logoUrl: string | null = null;
    if (body.print_logo_media_id !== null) {
      const mediaId = recordId(body.print_logo_media_id, "print logo media ID");
      const objectKey = await sql(
        db,
        "SELECT object_key FROM media WHERE business_id=? AND id=? AND content_type IN ('image/png','image/jpeg','image/webp')",
        auth.businessId,
        mediaId,
      ).first<string>("object_key");
      if (!objectKey)
        invalid("Choose an uploaded print logo from this business.");
      logoUrl = mediaUrl(objectKey, mediaId);
    }
    writes.push(
      sql(
        db,
        `UPDATE pos_profiles SET
      config_json=json_set(config_json,'$.assets.print_logo_url',?1),
      pending_config_json=json_set(pending_config_json,'$.assets.print_logo_url',?1), version=version+1
      WHERE id=?2 AND changes()=1 AND json_extract(config_json,'$.assets.print_logo_url') IS NOT ?1`,
        logoUrl,
        id,
      ),
    );
  }
  const [result] = await db.batch(writes);
  if (!result.meta.changes)
    conflict("Receipt designs changed. Reopen the profile and retry.");
  return respond({ revision: revision + 1 });
}

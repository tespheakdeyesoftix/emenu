import {
  branchTaxModes,
  type BranchTaxSettings,
} from "../../../shared/branchTaxSettings";
import { listBranches } from "./catalogScope";
import { hasBusinessClassificationFields } from "../../../shared/businessTypes";
import { readPosFeatureSetting } from "../../../shared/posFeatureSetting";
import {
  bodyOf,
  conflict,
  digest,
  integer,
  invalid,
  missing,
  recordId,
  respond,
  sql,
  string,
} from "./posApiCore";
import { readTaxRules } from "./posApiTaxRules";

type InformationRow = {
  name: string;
  phone: string;
  address: string;
  is_default: number;
  shared_phone: string;
  shared_address: string;
  contact_numbers_json: string;
  locations_json: string;
  map_url: string;
};
async function informationRow(
  db: D1Database,
  businessId: string,
  branchId: string,
) {
  const row = await sql(
    db,
    `SELECT branch.name,branch.phone,branch.address,branch.is_default,
    business.phone AS shared_phone,business.address AS shared_address,
    business.contact_numbers_json,business.locations_json,business.map_url
    FROM branches branch JOIN businesses business ON business.id=branch.business_id
    WHERE branch.business_id=? AND branch.id=?`,
    businessId,
    branchId,
  ).first<InformationRow>();
  if (!row) missing("Branch");
  return row;
}
function informationRevision(row: InformationRow) {
  return digest(
    JSON.stringify(
      row.is_default
        ? row
        : {
            name: row.name,
            phone: row.phone,
            address: row.address,
            is_default: row.is_default,
          },
    ),
  );
}
async function branchRecord(
  db: D1Database,
  businessId: string,
  branchId: string,
  includePosFeatures: boolean,
) {
  const branch = (await listBranches(db, businessId)).results.find(
    (branch) => branch.id === branchId,
  );
  if (!branch) missing("Branch");
  const [info, tax_settings, posFeatures] = await Promise.all([
    informationRow(db, businessId, branchId),
    branchTaxSettings(db, businessId, branchId),
    includePosFeatures
      ? sql(
          db,
          "SELECT pos_feature_setting FROM branches WHERE business_id=? AND id=?",
          businessId,
          branchId,
        ).first<string>("pos_feature_setting")
      : null,
  ]);
  return {
    branch: {
      ...branch,
      name: info.name,
      phone: info.is_default ? info.shared_phone : info.phone,
      address: info.is_default ? info.shared_address : info.address,
    },
    tax_settings,
    information_revision: await informationRevision(info),
    ...(posFeatures !== null && {
      pos_features: readPosFeatureSetting(posFeatures),
    }),
  };
}

export async function branchTaxSettings(
  db: D1Database,
  businessId: string,
  branchId: string,
) {
  const row = await sql(
    db,
    "SELECT tax_settings_json,tax_settings_revision FROM branches WHERE business_id=? AND id=?",
    businessId,
    branchId,
  ).first<{ tax_settings_json: string; tax_settings_revision: number }>();
  if (!row) missing("Branch");
  const settings: BranchTaxSettings = JSON.parse(row.tax_settings_json);
  return { ...settings, revision: row.tax_settings_revision };
}

export async function manageBranchSettings(
  request: Request,
  db: D1Database,
  businessId: string,
  branchId: string,
  taxOnly: boolean,
  includePosFeatures = false,
) {
  recordId(branchId, "branch ID");
  if (!taxOnly && request.method === "GET") {
    return respond(
      await branchRecord(db, businessId, branchId, includePosFeatures),
    );
  }
  if (request.method !== "PATCH")
    return respond({ error: "Method not allowed" }, 405);
  const saved = await branchTaxSettings(db, businessId, branchId);
  const body = await bodyOf(request);
  if (hasBusinessClassificationFields(body))
    return respond(
      { error: "Business type can only be changed in Super Admin Control" },
      403,
    );
  const revision = integer(
    body.revision,
    "revision",
    0,
    Number.MAX_SAFE_INTEGER,
  );
  if (revision !== saved.revision)
    conflict("Branch settings changed. Reopen the branch and try again.");
  if (
    body.tax_rules !== undefined &&
    (!Array.isArray(body.tax_rules) || body.tax_rules.length > 100)
  )
    invalid("Provide at most 100 tax rules");
  const rules =
    body.tax_rules === undefined && !taxOnly
      ? saved.tax_rules
      : readTaxRules(body.tax_rules);
  if (
    body.tax_rules !== undefined &&
    rules.some((rule) => !branchTaxModes.some((mode) => mode === rule.tax_mode))
  )
    invalid("Select Tax included or Add tax for each branch tax rule");
  const defaultId =
    body.default_tax_rule_id === undefined && !taxOnly
      ? saved.default_tax_rule_id
      : body.default_tax_rule_id == null
        ? null
        : recordId(body.default_tax_rule_id, "default tax rule");
  if (defaultId && !rules.some((rule) => rule.id === defaultId))
    invalid("Select a default tax rule from this branch");
  const settings: BranchTaxSettings = {
    tax_rules: rules,
    default_tax_rule_id: defaultId,
  };
  const info =
    !taxOnly && body.information !== undefined
      ? await informationRow(db, businessId, branchId)
      : null;
  let information: { name: string; phone: string; address: string } | null =
    null;
  if (info) {
    if (body.information_revision !== (await informationRevision(info)))
      conflict("Branch information changed. Reopen the branch and try again.");
    const input = body.information as Record<string, unknown>;
    if (!input || typeof input !== "object" || Array.isArray(input))
      invalid("Invalid branch information");
    const text = (value: unknown, field: string, max: number) => {
      if (typeof value !== "string" || value.trim().length > max)
        invalid("Invalid " + field);
      return value.trim();
    };
    information = {
      name: string(input.name, "branch name", 80),
      phone: text(input.phone, "phone", 80),
      address: text(input.address, "address", 500),
    };
  }
  if (info && information) {
    const contacts: Record<string, unknown>[] = JSON.parse(
      info.contact_numbers_json,
    );
    const locations: Record<string, unknown>[] = JSON.parse(
      info.locations_json,
    );
    if (info.is_default) {
      if (contacts.length)
        contacts[0] = { ...contacts[0], number: information.phone };
      else if (information.phone)
        contacts.push({ label: "Main", number: information.phone });
      if (locations.length)
        locations[0] = { ...locations[0], address: information.address };
      else if (information.address)
        locations.push({
          label: "Main branch",
          address: information.address,
          mapUrl: info.map_url,
          showInMenu: true,
        });
    }
    const results = await db.batch([
      sql(
        db,
        `UPDATE branches SET name=?,phone=?,address=?,tax_settings_json=?,tax_settings_revision=tax_settings_revision+1
        WHERE business_id=? AND id=? AND tax_settings_revision=? AND name=? AND phone=? AND address=? AND is_default=?
        AND (?=0 OR EXISTS (SELECT 1 FROM businesses WHERE id=? AND phone=? AND address=? AND contact_numbers_json=? AND locations_json=? AND map_url=?))`,
        information.name,
        information.phone,
        information.address,
        JSON.stringify(settings),
        businessId,
        branchId,
        revision,
        info.name,
        info.phone,
        info.address,
        info.is_default,
        info.is_default,
        businessId,
        info.shared_phone,
        info.shared_address,
        info.contact_numbers_json,
        info.locations_json,
        info.map_url,
      ),
      info.is_default
        ? sql(
            db,
            `UPDATE businesses SET phone=?,address=?,contact_numbers_json=?,locations_json=?,
            menu_cache_version=menu_cache_version+1,updated_at=CURRENT_TIMESTAMP WHERE id=? AND changes()=1`,
            information.phone,
            information.address,
            JSON.stringify(contacts),
            JSON.stringify(locations),
            businessId,
          )
        : sql(
            db,
            `UPDATE businesses SET menu_cache_version=menu_cache_version+1,updated_at=CURRENT_TIMESTAMP WHERE id=? AND changes()=1`,
            businessId,
          ),
    ]);
    if (!results[0].meta.changes)
      conflict("Branch settings changed. Reopen the branch and try again.");
  } else {
    const result = await sql(
      db,
      "UPDATE branches SET tax_settings_json=?,tax_settings_revision=tax_settings_revision+1 WHERE business_id=? AND id=? AND tax_settings_revision=?",
      JSON.stringify(settings),
      businessId,
      branchId,
      revision,
    ).run();
    if (result.meta.changes !== 1)
      conflict("Branch settings changed. Reopen the branch and try again.");
  }
  return respond(
    taxOnly
      ? { tax_settings: { ...settings, revision: revision + 1 } }
      : await branchRecord(db, businessId, branchId, includePosFeatures),
  );
}

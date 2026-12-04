import {
  preferredBranchId,
  type WorkspaceBranch,
  type WorkspaceBranchSelection,
} from "../../../shared/workspaceBranch";
import { bodyOf, errorResponse, invalid, respond, sql } from "./posApiCore";

type Actor = { userId: string; businessId: string };

export async function readWorkspaceBranch(
  db: D1Database,
  actor: Actor,
): Promise<WorkspaceBranchSelection> {
  const { results } = await sql(
    db,
    `SELECT b.id,b.name,b.address,b.is_default AS isDefault,
    m.default_branch_id AS preferred FROM branches b
    JOIN memberships m ON m.business_id=b.business_id AND m.user_id=?
    WHERE b.business_id=? AND b.is_active=1 ORDER BY b.is_default DESC,b.name,b.id`,
    actor.userId,
    actor.businessId,
  ).all<WorkspaceBranch & { preferred: string | null }>();
  const branches = results.map(({ preferred, ...branch }) => branch);
  return {
    branches,
    defaultBranchId: preferredBranchId(branches, results[0]?.preferred || ""),
  };
}

export async function workspaceBranch(
  request: Request,
  db: D1Database,
  actor: Actor,
) {
  try {
    if (request.method === "PATCH") {
      const { branchId } = await bodyOf(request);
      if (
        typeof branchId !== "string" ||
        !/^[a-zA-Z0-9_-]{1,80}$/.test(branchId)
      )
        invalid("Choose an active branch from this business.");
      const updated = await sql(
        db,
        `UPDATE memberships SET default_branch_id=?
        WHERE user_id=? AND business_id=? AND EXISTS (
          SELECT 1 FROM branches WHERE id=? AND business_id=? AND is_active=1
        ) RETURNING default_branch_id`,
        branchId,
        actor.userId,
        actor.businessId,
        branchId,
        actor.businessId,
      ).first();
      if (!updated) invalid("Choose an active branch from this business.");
    } else if (request.method !== "GET") {
      const response = respond({ error: "Method not allowed" }, 405);
      response.headers.set("allow", "GET, PATCH");
      return response;
    }
    return respond(await readWorkspaceBranch(db, actor));
  } catch (error) {
    return errorResponse(error);
  }
}

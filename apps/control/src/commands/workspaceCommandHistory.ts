import { controlModules } from "../../../../shared/controlNavigation";
import type { WorkspaceCommand } from "./workspaceCommands";

export const workspaceHistoryLimit = 8;
export const workspaceSuggestionLimit = 6;
export const workspaceHistoryKey = (businessId: string, userId: string) =>
  `emenu:command-history:v1:${encodeURIComponent(businessId)}:${encodeURIComponent(userId)}`;

export function readWorkspaceHistory(
  storage: Pick<Storage, "getItem">,
  key: string,
): string[] {
  try {
    const value: unknown = JSON.parse(storage.getItem(key) || "[]");
    return Array.isArray(value)
      ? [
          ...new Set(
            value.filter(
              (id): id is string => typeof id === "string" && id.length < 100,
            ),
          ),
        ].slice(0, workspaceHistoryLimit)
      : [];
  } catch {
    return [];
  }
}

export function rememberWorkspaceCommand(
  history: readonly string[],
  id: string,
) {
  return [id, ...history.filter((previous) => previous !== id)].slice(
    0,
    workspaceHistoryLimit,
  );
}

export type WorkspaceCommandGroup = {
  id: string;
  label: string;
  commands: WorkspaceCommand[];
};
export function matchesWorkspaceCommand(
  command: WorkspaceCommand,
  query: string,
) {
  const haystack = [command.label, command.kind, ...command.keywords]
    .join(" ")
    .toLocaleLowerCase();
  return query
    .trim()
    .toLocaleLowerCase()
    .split(/\s+/u)
    .every((term) => haystack.includes(term));
}
export function workspaceCommandGroups(
  commands: WorkspaceCommand[],
  history: readonly string[],
  query: string,
  labels: {
    recent: string;
    suggested: string;
    modules: Record<string, string>;
  },
): WorkspaceCommandGroup[] {
  const byId = new Map(commands.map((command) => [command.id, command]));
  // Re-resolve against current access. Saved IDs never reveal revoked features.
  const recent = history
    .flatMap((id) => (byId.has(id) ? [byId.get(id)!] : []))
    .slice(0, workspaceHistoryLimit);
  if (!query.trim()) {
    if (recent.length)
      return [{ id: "recent", label: labels.recent, commands: recent }];
    const preferred = [
      "products",
      "new-product",
      "salesList",
      "new-sale",
      "bookings-list",
      "sellingOverview",
      "posCustomers",
      "menus",
      "reports",
      "business",
    ];
    const suggested = [
      ...preferred.flatMap((id) => (byId.has(id) ? [byId.get(id)!] : [])),
      ...commands,
    ];
    const unique = [
      ...new Map(suggested.map((command) => [command.id, command])).values(),
    ].slice(0, workspaceSuggestionLimit);
    return unique.length
      ? [{ id: "suggested", label: labels.suggested, commands: unique }]
      : [];
  }
  const recentIds = new Set(recent.map((command) => command.id));
  return [
    ...(recent.length
      ? [
          {
            id: "recent",
            label: labels.recent,
            commands: recent.filter((command) =>
              matchesWorkspaceCommand(command, query),
            ),
          },
        ]
      : []),
    ...controlModules.map((module) => ({
      id: module.id,
      label: labels.modules[module.id],
      commands: commands.filter(
        (command) =>
          command.module === module.id &&
          !recentIds.has(command.id) &&
          matchesWorkspaceCommand(command, query),
      ),
    })),
  ].filter((group) => group.commands.length);
}

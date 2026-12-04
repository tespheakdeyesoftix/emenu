export const desktopWorkspaceQuery = "(min-width: 1024px)";
export const mobileOverviewPath = "/menu/overview";

export const mobileWorkspaceRoutes = {
  home: "mobile-home",
  manage: "mobile-manage",
  search: "mobile-search",
  notifications: "mobile-notifications",
  account: "mobile-account",
} as const;

export function isMobileWorkspaceRoute(name: unknown) {
  return Object.values(mobileWorkspaceRoutes).some((route) => route === name);
}

export function isMobileWorkspace() {
  return !window.matchMedia(desktopWorkspaceQuery).matches;
}

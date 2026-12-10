export type ProductOverviewCounts = {
  total: number;
  active: number;
  inactive: number;
  sellable: number;
  published: number;
  unpublished: number;
  featured: number;
  saleDisabled: number;
  missingPhoto: number;
  missingPrice: number;
  missingMenu: number;
  missingPrinter: number;
  tagged: number;
  requireEmployee: number;
};
export type ProductOverview = {
  counts: ProductOverviewCounts;
  structure: {
    categories: number;
    menus: number;
    priceLists: number;
    printers: number;
    revenueGroups: number;
  };
  categories: { id: string; name: string; count: number }[];
  revenueGroups: { id: string; name: string; count: number }[];
  recent: {
    id: string;
    code: string | null;
    name: string;
    categoryName: string | null;
    imageUrl: string;
    priceCents: number;
    isActive: number;
    updatedAt: string;
  }[];
};

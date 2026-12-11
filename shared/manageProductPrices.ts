export type ManagedPriceProduct = {
  id: string;
  code: string | null;
  name: string;
  categoryId: string;
  priceCents: number;
  portions: { id: string; labelKm: string; priceCents: number }[];
};
export type ManagedPriceEntry = {
  productId: string;
  priceListId: string;
  portionId: string | null;
  priceCents: number;
};
export type ManagedPriceList = {
  id: string;
  name: string;
  isNormal: number | boolean;
};
export type ManagedPriceOptions = {
  categories: { id: string; parentId: string | null; name: string }[];
  priceLists: ManagedPriceList[];
};
export type ManagedPricePage = {
  products: ManagedPriceProduct[];
  priceEntries: ManagedPriceEntry[];
  page: number;
  pageSize: number;
  total: number;
  hasMore: boolean;
};
export type PriceCell = {
  key: string;
  productId: string;
  priceListId: string;
  portionId: string | null;
  isNormal: boolean;
};

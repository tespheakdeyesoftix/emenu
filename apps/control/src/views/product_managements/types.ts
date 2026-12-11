import type { Category, Product } from "../../stores/admin";
import type { DocumentTag } from "../../../../../shared/documentTags";
import type { RevenueGroup } from "../../../../../shared/revenueGroups";

export type ProductRow = Product & {
  categoryName: string;
  tags: DocumentTag[];
};
export type ProductPage = {
  products: ProductRow[];
  total: number;
  page: number;
  page_size: number;
  has_more: boolean;
};
export type ProductOptions = {
  categories: (Category & { productCount: number })[];
  revenueGroups: RevenueGroup[];
  menus: { id: string; parentId: string | null; name: string }[];
  printers: { id: string; name: string; type: string }[];
  productCodeSeries: {
    id: string;
    name: string;
    template: string;
    digits: number;
  }[];
};
export const productColumnKeys = [
  "name",
  "code",
  "categoryName",
  "productType",
  "revenueGroup",
  "unit",
  "priceCents",
  "serviceDurationMin",
  "isActive",
  "allowSale",
  "isAvailable",
  "tags",
  "requireSelectEmployee",
  "isFeatured",
  "createdAt",
  "updatedAt",
] as const;
export type ProductColumn = (typeof productColumnKeys)[number];
export const defaultProductColumns: ProductColumn[] = [
  "name",
  "code",
  "categoryName",
  "revenueGroup",
  "priceCents",
  "isActive",
  "allowSale",
  "updatedAt",
];
export const emptyProductFilters = () => ({
  category_id: "",
  product_type: "",
  revenue_group: "",
  active: "",
  published: "",
  featured: "",
  missing_photo: "",
  missing_price: "",
  allow_sale: "",
  menu_id: "",
  menu_assignment: "",
  printer_id: "",
  printer_assignment: "",
  sort: "name",
  direction: "asc",
  tagIds: [] as string[],
});

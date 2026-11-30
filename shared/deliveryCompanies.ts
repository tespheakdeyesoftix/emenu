export type DeliveryCompany = {
  id: string;
  name: string;
  logo_media_id: string | null;
  enabled: boolean;
};
export type DeliveryCompanyView = DeliveryCompany & { logo_url: string | null };

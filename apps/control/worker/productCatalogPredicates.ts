// Shared by the overview counts and product list drill-downs.
export const missingProductPhoto = `COALESCE(TRIM(p.image_url),'')='' AND NOT EXISTS (SELECT 1 FROM media photo WHERE photo.business_id=p.business_id AND photo.id=p.primary_media_id AND COALESCE(TRIM(photo.object_key),'')<>'') AND NOT EXISTS (SELECT 1 FROM product_images photo WHERE photo.business_id=p.business_id AND photo.product_id=p.id)`;
export const missingProductPrice = `COALESCE(p.price_cents,0)<=0 AND COALESCE(p.max_price,0)<=0 AND NOT EXISTS (SELECT 1 FROM product_prices price WHERE price.business_id=p.business_id AND price.product_id=p.id AND price.price_amount>0)`;
export const assignedProductMenu = `SELECT 1 FROM menu_products mp JOIN menus menu ON menu.business_id=mp.business_id AND menu.id=mp.menu_id
  WHERE mp.business_id=p.business_id AND mp.product_id=p.id AND menu.deleted_in_admin=0
  AND NOT EXISTS (SELECT 1 FROM menu_product_exclusions x WHERE x.business_id=mp.business_id AND x.product_id=mp.product_id AND x.menu_id=mp.menu_id)`;
export const assignedProductPrinter = `SELECT 1 FROM product_printers pp JOIN printers pr ON pr.business_id=pp.business_id AND pr.id=pp.printer_id
  WHERE pp.business_id=p.business_id AND pp.product_id=p.id AND pr.printer_type IN ('KOT Printer','Label Printer')`;

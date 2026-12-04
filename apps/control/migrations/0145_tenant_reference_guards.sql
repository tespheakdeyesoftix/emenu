-- Enforce tenant ownership for legacy single-column foreign keys.
-- Refuse inconsistent existing rows; do not repair or delete customer data.
CREATE TABLE tenant_reference_preflight (valid INTEGER NOT NULL CHECK (valid=1));
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "analytics_events" c JOIN "branches" p ON c."branch_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "bookings" c JOIN "sales" p ON c."sale_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "bookings" c JOIN "restaurant_tables" p ON c."table_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "businesses" c JOIN "media" p ON c."logo_media_id"=p."id" WHERE c."id" IS NOT NULL AND c."id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "categories" c JOIN "document_series" p ON c."product_code_series_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "categories" c JOIN "media" p ON c."image_media_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "categories" c JOIN "categories" p ON c."parent_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "customer_repayment_allocations" c JOIN "sales" p ON c."sale_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "menus" c JOIN "media" p ON c."image_media_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "mini_app_launch_codes" c JOIN "pos_sessions" p ON c."parent_token_hash"=p."token_hash" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "mini_app_sessions" c JOIN "pos_sessions" p ON c."parent_token_hash"=p."token_hash" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "orders" c JOIN "menus" p ON c."menu_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "orders" c JOIN "branches" p ON c."branch_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "orders" c JOIN "restaurant_tables" p ON c."table_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "pos_customers" c JOIN "pos_customer_groups" p ON c."customer_group_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "pos_sessions" c JOIN "pos_device_credentials" p ON c."device_credential_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "product_images" c JOIN "media" p ON c."media_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "product_images" c JOIN "products" p ON c."product_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "product_prices" c JOIN "products" p ON c."product_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "product_prices" c JOIN "price_lists" p ON c."price_list_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "products" c JOIN "media" p ON c."primary_media_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "products" c JOIN "categories" p ON c."category_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "qr_designs" c JOIN "media" p ON c."background_media_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "restaurant_tables" c JOIN "branches" p ON c."branch_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "restaurant_tables" c JOIN "table_groups" p ON c."group_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "sales" c JOIN "cashier_shifts" p ON c."shift_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "sales" c JOIN "document_series" p ON c."document_series_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "table_groups" c JOIN "branches" p ON c."branch_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM "telegram_order_deliveries" c JOIN "orders" p ON c."order_id"=p."id" WHERE c."business_id" IS NOT NULL AND c."business_id"<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM businesses b JOIN price_lists p ON p.id=b.default_price_list_id WHERE b.id<>p.business_id);
INSERT INTO tenant_reference_preflight SELECT 0 WHERE EXISTS (SELECT 1 FROM booking_tables a JOIN bookings b ON b.id=a.booking_id JOIN restaurant_tables t ON t.id=a.table_id WHERE b.business_id<>t.business_id OR b.branch_id<>t.branch_id);
DROP TABLE tenant_reference_preflight;

CREATE TRIGGER tenant_analytics_events_references_insert
BEFORE INSERT ON "analytics_events"
WHEN (NEW."branch_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "branches" p WHERE p."id"=NEW."branch_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_analytics_events_references_update
BEFORE UPDATE OF "business_id","branch_id" ON "analytics_events"
WHEN (NEW."branch_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "branches" p WHERE p."id"=NEW."branch_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_bookings_references_insert
BEFORE INSERT ON "bookings"
WHEN (NEW."sale_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "sales" p WHERE p."id"=NEW."sale_id" AND p.business_id=NEW."business_id"))
  OR (NEW."table_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "restaurant_tables" p WHERE p."id"=NEW."table_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_bookings_references_update
BEFORE UPDATE OF "business_id","sale_id","table_id" ON "bookings"
WHEN (NEW."sale_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "sales" p WHERE p."id"=NEW."sale_id" AND p.business_id=NEW."business_id"))
  OR (NEW."table_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "restaurant_tables" p WHERE p."id"=NEW."table_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_businesses_references_insert
BEFORE INSERT ON "businesses"
WHEN (NEW."logo_media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."logo_media_id" AND p.business_id=NEW."id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_businesses_references_update
BEFORE UPDATE OF "id","logo_media_id" ON "businesses"
WHEN (NEW."logo_media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."logo_media_id" AND p.business_id=NEW."id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_categories_references_insert
BEFORE INSERT ON categories
WHEN NEW.image_media_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM media p WHERE p.id=NEW.image_media_id AND p.business_id=NEW.business_id)
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_categories_references_update
BEFORE UPDATE OF business_id,image_media_id ON categories
WHEN NEW.image_media_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM media p WHERE p.id=NEW.image_media_id AND p.business_id=NEW.business_id)
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Credit allocation ownership is enforced by credit_allocation_guard.

-- Credit allocation ownership is enforced by credit_allocation_guard.

CREATE TRIGGER tenant_menus_references_insert
BEFORE INSERT ON "menus"
WHEN (NEW."image_media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."image_media_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_menus_references_update
BEFORE UPDATE OF "business_id","image_media_id" ON "menus"
WHEN (NEW."image_media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."image_media_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_mini_app_launch_codes_references_insert
BEFORE INSERT ON "mini_app_launch_codes"
WHEN (NEW."parent_token_hash" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "pos_sessions" p WHERE p."token_hash"=NEW."parent_token_hash" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_mini_app_launch_codes_references_update
BEFORE UPDATE OF "business_id","parent_token_hash" ON "mini_app_launch_codes"
WHEN (NEW."parent_token_hash" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "pos_sessions" p WHERE p."token_hash"=NEW."parent_token_hash" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_mini_app_sessions_references_insert
BEFORE INSERT ON "mini_app_sessions"
WHEN (NEW."parent_token_hash" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "pos_sessions" p WHERE p."token_hash"=NEW."parent_token_hash" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_mini_app_sessions_references_update
BEFORE UPDATE OF "business_id","parent_token_hash" ON "mini_app_sessions"
WHEN (NEW."parent_token_hash" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "pos_sessions" p WHERE p."token_hash"=NEW."parent_token_hash" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_orders_references_insert
BEFORE INSERT ON "orders"
WHEN (NEW."menu_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "menus" p WHERE p."id"=NEW."menu_id" AND p.business_id=NEW."business_id"))
  OR (NEW."branch_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "branches" p WHERE p."id"=NEW."branch_id" AND p.business_id=NEW."business_id"))
  OR (NEW."table_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "restaurant_tables" p WHERE p."id"=NEW."table_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_orders_references_update
BEFORE UPDATE OF "business_id","menu_id","branch_id","table_id" ON "orders"
WHEN (NEW."menu_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "menus" p WHERE p."id"=NEW."menu_id" AND p.business_id=NEW."business_id"))
  OR (NEW."branch_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "branches" p WHERE p."id"=NEW."branch_id" AND p.business_id=NEW."business_id"))
  OR (NEW."table_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "restaurant_tables" p WHERE p."id"=NEW."table_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_pos_customers_references_insert
BEFORE INSERT ON "pos_customers"
WHEN (NEW."customer_group_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "pos_customer_groups" p WHERE p."id"=NEW."customer_group_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_pos_customers_references_update
BEFORE UPDATE OF "business_id","customer_group_id" ON "pos_customers"
WHEN (NEW."customer_group_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "pos_customer_groups" p WHERE p."id"=NEW."customer_group_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_pos_sessions_references_insert
BEFORE INSERT ON "pos_sessions"
WHEN (NEW."device_credential_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "pos_device_credentials" p WHERE p."id"=NEW."device_credential_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_pos_sessions_references_update
BEFORE UPDATE OF "business_id","device_credential_id" ON "pos_sessions"
WHEN (NEW."device_credential_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "pos_device_credentials" p WHERE p."id"=NEW."device_credential_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_product_images_references_insert
BEFORE INSERT ON "product_images"
WHEN (NEW."media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."media_id" AND p.business_id=NEW."business_id"))
  OR (NEW."product_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "products" p WHERE p."id"=NEW."product_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_product_images_references_update
BEFORE UPDATE OF "business_id","media_id","product_id" ON "product_images"
WHEN (NEW."media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."media_id" AND p.business_id=NEW."business_id"))
  OR (NEW."product_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "products" p WHERE p."id"=NEW."product_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_product_prices_references_insert
BEFORE INSERT ON "product_prices"
WHEN (NEW."product_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "products" p WHERE p."id"=NEW."product_id" AND p.business_id=NEW."business_id"))
  OR (NEW."price_list_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "price_lists" p WHERE p."id"=NEW."price_list_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_product_prices_references_update
BEFORE UPDATE OF "business_id","product_id","price_list_id" ON "product_prices"
WHEN (NEW."product_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "products" p WHERE p."id"=NEW."product_id" AND p.business_id=NEW."business_id"))
  OR (NEW."price_list_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "price_lists" p WHERE p."id"=NEW."price_list_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_products_references_insert
BEFORE INSERT ON "products"
WHEN (NEW."primary_media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."primary_media_id" AND p.business_id=NEW."business_id"))
  OR (NEW."category_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "categories" p WHERE p."id"=NEW."category_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_products_references_update
BEFORE UPDATE OF "business_id","primary_media_id","category_id" ON "products"
WHEN (NEW."primary_media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."primary_media_id" AND p.business_id=NEW."business_id"))
  OR (NEW."category_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "categories" p WHERE p."id"=NEW."category_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_qr_designs_references_insert
BEFORE INSERT ON "qr_designs"
WHEN (NEW."background_media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."background_media_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_qr_designs_references_update
BEFORE UPDATE OF "business_id","background_media_id" ON "qr_designs"
WHEN (NEW."background_media_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "media" p WHERE p."id"=NEW."background_media_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_restaurant_tables_references_insert
BEFORE INSERT ON "restaurant_tables"
WHEN (NEW."branch_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "branches" p WHERE p."id"=NEW."branch_id" AND p.business_id=NEW."business_id"))
  OR (NEW."group_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "table_groups" p WHERE p."id"=NEW."group_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_restaurant_tables_references_update
BEFORE UPDATE OF "business_id","branch_id","group_id" ON "restaurant_tables"
WHEN (NEW."branch_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "branches" p WHERE p."id"=NEW."branch_id" AND p.business_id=NEW."business_id"))
  OR (NEW."group_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "table_groups" p WHERE p."id"=NEW."group_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_sales_references_insert
BEFORE INSERT ON "sales"
WHEN (NEW."shift_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "cashier_shifts" p WHERE p."id"=NEW."shift_id" AND p.business_id=NEW."business_id"))
  OR (NEW."document_series_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "document_series" p WHERE p."id"=NEW."document_series_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_sales_references_update
BEFORE UPDATE OF "business_id","shift_id","document_series_id" ON "sales"
WHEN (NEW."shift_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "cashier_shifts" p WHERE p."id"=NEW."shift_id" AND p.business_id=NEW."business_id"))
  OR (NEW."document_series_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "document_series" p WHERE p."id"=NEW."document_series_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_table_groups_references_insert
BEFORE INSERT ON "table_groups"
WHEN (NEW."branch_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "branches" p WHERE p."id"=NEW."branch_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_table_groups_references_update
BEFORE UPDATE OF "business_id","branch_id" ON "table_groups"
WHEN (NEW."branch_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "branches" p WHERE p."id"=NEW."branch_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_telegram_order_deliveries_references_insert
BEFORE INSERT ON "telegram_order_deliveries"
WHEN (NEW."order_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "orders" p WHERE p."id"=NEW."order_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_telegram_order_deliveries_references_update
BEFORE UPDATE OF "business_id","order_id" ON "telegram_order_deliveries"
WHEN (NEW."order_id" IS NOT NULL AND NOT EXISTS (SELECT 1 FROM "orders" p WHERE p."id"=NEW."order_id" AND p.business_id=NEW."business_id"))
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_branches_owner_immutable BEFORE UPDATE OF business_id ON "branches"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_cashier_shifts_owner_immutable BEFORE UPDATE OF business_id ON "cashier_shifts"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_document_series_owner_immutable BEFORE UPDATE OF business_id ON "document_series"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_media_owner_immutable BEFORE UPDATE OF business_id ON "media"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_orders_owner_immutable BEFORE UPDATE OF business_id ON "orders"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_pos_customer_groups_owner_immutable BEFORE UPDATE OF business_id ON "pos_customer_groups"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_pos_device_credentials_owner_immutable BEFORE UPDATE OF business_id ON "pos_device_credentials"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_pos_sessions_owner_immutable BEFORE UPDATE OF business_id ON "pos_sessions"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_price_lists_owner_immutable BEFORE UPDATE OF business_id ON "price_lists"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

-- Record identity cannot be transferred between businesses.
CREATE TRIGGER tenant_sales_owner_immutable BEFORE UPDATE OF business_id ON "sales"
WHEN OLD.business_id IS NOT NEW.business_id
BEGIN
  SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID');
END;

CREATE TRIGGER tenant_business_default_price_insert BEFORE INSERT ON businesses
WHEN NEW.default_price_list_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM price_lists p WHERE p.id=NEW.default_price_list_id AND p.business_id=NEW.id)
BEGIN SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID'); END;

CREATE TRIGGER tenant_business_default_price_update BEFORE UPDATE OF id,default_price_list_id ON businesses
WHEN NEW.default_price_list_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM price_lists p WHERE p.id=NEW.default_price_list_id AND p.business_id=NEW.id)
BEGIN SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID'); END;

-- This child inherits its tenant and branch from the booking.
CREATE TRIGGER tenant_booking_tables_references_insert
BEFORE INSERT ON booking_tables
WHEN NOT EXISTS (SELECT 1 FROM bookings b JOIN restaurant_tables t ON t.business_id=b.business_id AND t.branch_id=b.branch_id WHERE b.id=NEW.booking_id AND t.id=NEW.table_id)
BEGIN SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID'); END;

-- This child inherits its tenant and branch from the booking.
CREATE TRIGGER tenant_booking_tables_references_update
BEFORE UPDATE OF booking_id,table_id ON booking_tables
WHEN NOT EXISTS (SELECT 1 FROM bookings b JOIN restaurant_tables t ON t.business_id=b.business_id AND t.branch_id=b.branch_id WHERE b.id=NEW.booking_id AND t.id=NEW.table_id)
BEGIN SELECT RAISE(ABORT,'TENANT_REFERENCE_INVALID'); END;

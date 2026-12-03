-- Shared business tag definitions live in businesses.selling_settings_json.tags.
-- Assignments are isolated by business and document type.
CREATE TABLE document_tags (
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  table_name TEXT NOT NULL CHECK(table_name IN ('products','pos_customers','sales')),
  document_id TEXT NOT NULL,
  tag_id TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (business_id,table_name,document_id,tag_id)
);
CREATE INDEX idx_document_tags_tag ON document_tags(business_id,tag_id,table_name,document_id);

CREATE TRIGGER document_tags_validate_insert BEFORE INSERT ON document_tags
WHEN NOT ((NEW.table_name='products' AND EXISTS(SELECT 1 FROM products WHERE business_id=NEW.business_id AND id=NEW.document_id))
  OR (NEW.table_name='pos_customers' AND EXISTS(SELECT 1 FROM pos_customers WHERE business_id=NEW.business_id AND id=NEW.document_id))
  OR (NEW.table_name='sales' AND EXISTS(SELECT 1 FROM sales WHERE business_id=NEW.business_id AND id=NEW.document_id))) OR NOT EXISTS (
  SELECT 1 FROM businesses business,json_each(business.selling_settings_json,'$.tags') tag
  WHERE business.id=NEW.business_id AND json_extract(tag.value,'$.id')=NEW.tag_id
    AND (json_extract(tag.value,'$.enabled')=1))
BEGIN SELECT RAISE(ABORT,'DOCUMENT_TAG_INVALID'); END;

CREATE TRIGGER document_tags_validate_update BEFORE UPDATE ON document_tags
WHEN NOT ((NEW.table_name='products' AND EXISTS(SELECT 1 FROM products WHERE business_id=NEW.business_id AND id=NEW.document_id))
  OR (NEW.table_name='pos_customers' AND EXISTS(SELECT 1 FROM pos_customers WHERE business_id=NEW.business_id AND id=NEW.document_id))
  OR (NEW.table_name='sales' AND EXISTS(SELECT 1 FROM sales WHERE business_id=NEW.business_id AND id=NEW.document_id))) OR NOT EXISTS (
  SELECT 1 FROM businesses business,json_each(business.selling_settings_json,'$.tags') tag
  WHERE business.id=NEW.business_id AND json_extract(tag.value,'$.id')=NEW.tag_id
    AND (json_extract(tag.value,'$.enabled')=1 OR (NEW.business_id=OLD.business_id AND NEW.table_name=OLD.table_name AND NEW.document_id=OLD.document_id AND NEW.tag_id=OLD.tag_id)))
BEGIN SELECT RAISE(ABORT,'DOCUMENT_TAG_INVALID'); END;

CREATE TRIGGER document_tags_guard_definitions BEFORE UPDATE OF selling_settings_json ON businesses
WHEN EXISTS (SELECT 1 FROM document_tags assignment WHERE assignment.business_id=OLD.id AND NOT EXISTS (
  SELECT 1 FROM json_each(NEW.selling_settings_json,'$.tags') tag WHERE json_extract(tag.value,'$.id')=assignment.tag_id))
BEGIN SELECT RAISE(ABORT,'DOCUMENT_TAG_REFERENCED'); END;

CREATE TRIGGER document_tags_delete_products AFTER DELETE ON products
BEGIN DELETE FROM document_tags WHERE business_id=OLD.business_id AND table_name='products' AND document_id=OLD.id; END;
CREATE TRIGGER document_tags_guard_products BEFORE UPDATE OF business_id,id ON products
WHEN (NEW.business_id IS NOT OLD.business_id OR NEW.id IS NOT OLD.id) AND EXISTS (
  SELECT 1 FROM document_tags WHERE business_id=OLD.business_id AND table_name='products' AND document_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'DOCUMENT_TAG_REFERENCED'); END;

CREATE TRIGGER document_tags_delete_pos_customers AFTER DELETE ON pos_customers
BEGIN DELETE FROM document_tags WHERE business_id=OLD.business_id AND table_name='pos_customers' AND document_id=OLD.id; END;
CREATE TRIGGER document_tags_guard_pos_customers BEFORE UPDATE OF business_id,id ON pos_customers
WHEN (NEW.business_id IS NOT OLD.business_id OR NEW.id IS NOT OLD.id) AND EXISTS (
  SELECT 1 FROM document_tags WHERE business_id=OLD.business_id AND table_name='pos_customers' AND document_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'DOCUMENT_TAG_REFERENCED'); END;

CREATE TRIGGER document_tags_delete_sales AFTER DELETE ON sales
BEGIN DELETE FROM document_tags WHERE business_id=OLD.business_id AND table_name='sales' AND document_id=OLD.id; END;
CREATE TRIGGER document_tags_guard_sales BEFORE UPDATE OF business_id,id ON sales
WHEN (NEW.business_id IS NOT OLD.business_id OR NEW.id IS NOT OLD.id) AND EXISTS (
  SELECT 1 FROM document_tags WHERE business_id=OLD.business_id AND table_name='sales' AND document_id=OLD.id)
BEGIN SELECT RAISE(ABORT,'DOCUMENT_TAG_REFERENCED'); END;

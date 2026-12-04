ALTER TABLE businesses ADD COLUMN customer_directory_version INTEGER NOT NULL DEFAULT 1;

CREATE TRIGGER customer_directory_insert AFTER INSERT ON pos_customers BEGIN
  UPDATE businesses SET customer_directory_version=customer_directory_version+1 WHERE id=NEW.business_id;
END;
CREATE TRIGGER customer_directory_update AFTER UPDATE ON pos_customers BEGIN
  UPDATE businesses SET customer_directory_version=customer_directory_version+1 WHERE id IN (OLD.business_id,NEW.business_id);
END;
CREATE TRIGGER customer_directory_delete AFTER DELETE ON pos_customers BEGIN
  UPDATE businesses SET customer_directory_version=customer_directory_version+1 WHERE id=OLD.business_id;
END;

CREATE TRIGGER customer_directory_group_insert AFTER INSERT ON pos_customer_groups BEGIN
  UPDATE businesses SET customer_directory_version=customer_directory_version+1 WHERE id=NEW.business_id;
END;
CREATE TRIGGER customer_directory_group_update AFTER UPDATE ON pos_customer_groups BEGIN
  UPDATE businesses SET customer_directory_version=customer_directory_version+1 WHERE id IN (OLD.business_id,NEW.business_id);
END;
CREATE TRIGGER customer_directory_group_delete AFTER DELETE ON pos_customer_groups BEGIN
  UPDATE businesses SET customer_directory_version=customer_directory_version+1 WHERE id=OLD.business_id;
END;

-- The directory reports whether a photo exists. Photo contents are read separately.
CREATE TRIGGER customer_directory_photo_insert AFTER INSERT ON pos_customer_photos BEGIN
  UPDATE businesses SET customer_directory_version=customer_directory_version+1
  WHERE id=(SELECT business_id FROM pos_customers WHERE id=NEW.customer_id);
END;
CREATE TRIGGER customer_directory_photo_move AFTER UPDATE OF customer_id ON pos_customer_photos BEGIN
  UPDATE businesses SET customer_directory_version=customer_directory_version+1
  WHERE id IN (SELECT business_id FROM pos_customers WHERE id IN (OLD.customer_id,NEW.customer_id));
END;
CREATE TRIGGER customer_directory_photo_delete AFTER DELETE ON pos_customer_photos BEGIN
  UPDATE businesses SET customer_directory_version=customer_directory_version+1
  WHERE id=(SELECT business_id FROM pos_customers WHERE id=OLD.customer_id);
END;

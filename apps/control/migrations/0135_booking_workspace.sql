CREATE TABLE bookings_new (
  id TEXT PRIMARY KEY NOT NULL,
  business_id TEXT NOT NULL REFERENCES businesses(id) ON DELETE CASCADE,
  branch_id TEXT NOT NULL,
  submission_id TEXT NOT NULL,
  request_hash TEXT NOT NULL,
  arrival_date TEXT NOT NULL,
  arrival_time TEXT NOT NULL,
  arrival_at TEXT NOT NULL,
  timezone TEXT NOT NULL,
  pax INTEGER NOT NULL CHECK (pax BETWEEN 1 AND 1000),
  guest_name TEXT NOT NULL,
  guest_phone TEXT NOT NULL,
  preference TEXT NOT NULL,
  preference_text TEXT NOT NULL,
  note TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'requested' CHECK (status IN ('requested','confirmed','declined','cancelled','checked_in','checked_out','no_show')),
  terms_language TEXT CHECK (terms_language IN ('km','en')),
  terms_version TEXT NOT NULL,
  terms_text TEXT NOT NULL,
  terms_accepted_at TEXT DEFAULT CURRENT_TIMESTAMP,
  created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  table_id TEXT REFERENCES restaurant_tables(id) ON DELETE SET NULL,
  extra_tables_json TEXT NOT NULL DEFAULT '[]' CHECK(json_valid(extra_tables_json)),
  source TEXT NOT NULL DEFAULT 'guest',
  internal_note TEXT NOT NULL DEFAULT '',
  quote_json TEXT NOT NULL DEFAULT '[]' CHECK(json_valid(quote_json)),
  estimate_at TEXT,
  release_at TEXT,
  checked_in_at TEXT,
  checked_out_at TEXT,
  sale_id TEXT UNIQUE REFERENCES sales(id) ON DELETE SET NULL,
  checkin_key TEXT UNIQUE,
  checkin_profile TEXT,
  checkin_operator TEXT,
  checkin_device TEXT,
  revision INTEGER NOT NULL DEFAULT 1,
  editor TEXT NOT NULL DEFAULT 'guest',
  UNIQUE (business_id,submission_id),
  FOREIGN KEY (business_id,branch_id) REFERENCES branches(business_id,id)
);

INSERT INTO bookings_new (id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_language,terms_version,terms_text,terms_accepted_at,created_at,updated_at,table_id) SELECT id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_language,terms_version,terms_text,terms_accepted_at,created_at,updated_at,table_id FROM bookings;

-- Preserve pending and historical deliveries across the parent-table rebuild.
CREATE TABLE booking_delivery_backup AS SELECT * FROM telegram_booking_deliveries;
DROP TABLE bookings;
ALTER TABLE bookings_new RENAME TO bookings;
INSERT OR REPLACE INTO telegram_booking_deliveries SELECT * FROM booking_delivery_backup;
DROP TABLE booking_delivery_backup;
CREATE INDEX idx_bookings_business_arrival ON bookings(business_id,arrival_date,arrival_time,id);
CREATE INDEX idx_bookings_branch_arrival ON bookings(business_id,branch_id,arrival_date,arrival_time,id);

CREATE INDEX idx_bookings_table_arrival ON bookings(business_id,branch_id,table_id,arrival_at)
  WHERE status='confirmed' AND table_id IS NOT NULL;
CREATE TRIGGER enqueue_custom_telegram_booking AFTER INSERT ON bookings
BEGIN
  INSERT INTO telegram_notification_deliveries
    (notification_id,business_id,source,source_id,source_reference,chat_id,history_days)
  SELECT rule.id,NEW.business_id,'Booking',NEW.id,NEW.id,recipient.chat_id,rule.history_days
  FROM telegram_notifications rule
  JOIN telegram_notification_entitlements entitlement ON entitlement.business_id=rule.business_id
  JOIN telegram_notification_recipients recipient ON recipient.notification_id=rule.id
  WHERE rule.business_id=NEW.business_id AND rule.source='Booking' AND rule.enabled=1
    AND (rule.branch_id IS NULL OR rule.branch_id=NEW.branch_id);
END;
CREATE TRIGGER enqueue_telegram_booking AFTER INSERT ON bookings
WHEN NOT EXISTS (
  SELECT 1 FROM telegram_notifications route
  JOIN telegram_notification_entitlements entitlement ON entitlement.business_id=route.business_id
  WHERE route.business_id=NEW.business_id AND route.source='Booking'
    AND (route.branch_id IS NULL OR route.branch_id=NEW.branch_id)
)
BEGIN
  INSERT INTO telegram_booking_deliveries (booking_id,chat_id)
  SELECT NEW.id,branch.chat_id FROM branch_booking_settings branch
  JOIN business_booking_settings settings ON settings.business_id=branch.business_id
  WHERE branch.business_id=NEW.business_id AND branch.branch_id=NEW.branch_id
    AND settings.telegram_enabled=1 AND settings.encrypted_token IS NOT NULL AND branch.chat_id<>'';
END;

ALTER TABLE memberships ADD COLUMN can_manage_bookings INTEGER NOT NULL DEFAULT 0 CHECK(can_manage_bookings IN (0,1));
CREATE TABLE booking_tables (
 booking_id TEXT NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
 table_id TEXT NOT NULL REFERENCES restaurant_tables(id) ON DELETE CASCADE,
 is_primary INTEGER NOT NULL CHECK(is_primary IN (0,1)),
 PRIMARY KEY(booking_id,table_id)
);
CREATE INDEX booking_tables_by_table ON booking_tables(table_id,booking_id);
INSERT INTO booking_tables SELECT id,table_id,1 FROM bookings WHERE table_id IS NOT NULL;

CREATE TABLE booking_history (
 id INTEGER PRIMARY KEY, booking_id TEXT NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
 at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, actor TEXT NOT NULL, source TEXT NOT NULL,
 before_json TEXT, after_json TEXT NOT NULL
);
CREATE INDEX booking_history_document ON booking_history(booking_id,id);

UPDATE bookings SET release_at=(
 SELECT min(strftime('%Y-%m-%dT%H:%M:%fZ',
   date(bookings.arrival_date, '+' || d.n || ' days') || 'T' || json_extract(h.value,'$.open'),
   printf('%d seconds',unixepoch(bookings.arrival_at)-unixepoch(bookings.arrival_date||'T'||bookings.arrival_time))))
 FROM businesses b,json_each(b.business_hours_json) h,
 (SELECT value AS n FROM json_each('[0,1,2,3,4,5,6,7]')) d
 WHERE b.id=bookings.business_id AND json_extract(h.value,'$.enabled')=1
 AND json_extract(h.value,'$.open')<>json_extract(h.value,'$.close')
 AND json_extract(h.value,'$.day')=CAST(strftime('%w',bookings.arrival_date,'+'||d.n||' days') AS INTEGER)
 AND (d.n>0 OR json_extract(h.value,'$.open')>bookings.arrival_time)
) WHERE table_id IS NOT NULL;
CREATE VIEW booking_holds AS
 SELECT a.table_id AS assigned_table,b.* FROM booking_tables a JOIN bookings b ON b.id=a.booking_id
 WHERE b.status IN ('requested','confirmed','checked_in');
INSERT INTO booking_history(booking_id,actor,source,after_json) SELECT b.id,'migration','import',json_object('id',b.id,'branch_id',b.branch_id,'arrival_date',b.arrival_date,'arrival_time',b.arrival_time,'pax',b.pax,'guest_name',b.guest_name,'guest_phone',b.guest_phone,'note',b.note,'internal_note',b.internal_note,'preference',b.preference,'preference_text',b.preference_text,'status',b.status,'table_id',b.table_id,'extra_tables_json',b.extra_tables_json,'quote_json',b.quote_json,'estimate_at',b.estimate_at,'release_at',b.release_at,'checked_in_at',b.checked_in_at,'checked_out_at',b.checked_out_at,'sale_id',b.sale_id,'checkin_key',b.checkin_key,'revision',b.revision) FROM bookings b;
CREATE TRIGGER booking_audit_insert AFTER INSERT ON bookings BEGIN
 INSERT INTO booking_history(booking_id,actor,source,before_json,after_json) VALUES(NEW.id,NEW.editor,CASE WHEN NEW.editor='guest' THEN 'guest' WHEN NEW.editor LIKE 'pos:%' THEN 'pos' ELSE 'control' END,NULL,json_object('id',NEW.id,'branch_id',NEW.branch_id,'arrival_date',NEW.arrival_date,'arrival_time',NEW.arrival_time,'pax',NEW.pax,'guest_name',NEW.guest_name,'guest_phone',NEW.guest_phone,'note',NEW.note,'internal_note',NEW.internal_note,'preference',NEW.preference,'preference_text',NEW.preference_text,'status',NEW.status,'table_id',NEW.table_id,'extra_tables_json',NEW.extra_tables_json,'quote_json',NEW.quote_json,'estimate_at',NEW.estimate_at,'release_at',NEW.release_at,'checked_in_at',NEW.checked_in_at,'checked_out_at',NEW.checked_out_at,'sale_id',NEW.sale_id,'checkin_key',NEW.checkin_key,'revision',NEW.revision));
END;
CREATE TRIGGER booking_assign_insert AFTER INSERT ON bookings BEGIN

 DELETE FROM booking_tables WHERE booking_id=NEW.id;
 INSERT INTO booking_tables SELECT NEW.id,NEW.table_id,1 WHERE NEW.table_id IS NOT NULL;
 INSERT INTO booking_tables SELECT NEW.id,value,0 FROM json_each(NEW.extra_tables_json);
 SELECT CASE WHEN NEW.status IN ('requested','confirmed','checked_in') AND EXISTS (
  SELECT 1 FROM booking_tables a LEFT JOIN restaurant_tables t ON t.id=a.table_id
  LEFT JOIN table_groups g ON g.id=t.group_id
  WHERE a.booking_id=NEW.id AND (NEW.table_id IS NULL OR t.business_id<>NEW.business_id OR t.branch_id<>NEW.branch_id OR t.is_active<>1 OR g.is_active<>1)
 ) THEN RAISE(ABORT,'BOOKING_INVALID_TABLE') END;
 SELECT CASE WHEN NEW.status IN ('requested','confirmed','checked_in') AND EXISTS (
  SELECT 1 FROM booking_tables a JOIN booking_holds h ON h.assigned_table=a.table_id
  WHERE a.booking_id=NEW.id AND h.id<>NEW.id AND h.arrival_at<COALESCE(NEW.release_at,'9999')
  AND NEW.arrival_at<COALESCE(h.release_at,'9999')
 ) THEN RAISE(ABORT,'BOOKING_TABLE_CONFLICT') END;
END;
CREATE TRIGGER booking_audit_update AFTER UPDATE ON bookings BEGIN
 INSERT INTO booking_history(booking_id,actor,source,before_json,after_json) VALUES(NEW.id,NEW.editor,CASE WHEN NEW.editor='guest' THEN 'guest' WHEN NEW.editor LIKE 'pos:%' THEN 'pos' ELSE 'control' END,json_object('id',OLD.id,'branch_id',OLD.branch_id,'arrival_date',OLD.arrival_date,'arrival_time',OLD.arrival_time,'pax',OLD.pax,'guest_name',OLD.guest_name,'guest_phone',OLD.guest_phone,'note',OLD.note,'internal_note',OLD.internal_note,'preference',OLD.preference,'preference_text',OLD.preference_text,'status',OLD.status,'table_id',OLD.table_id,'extra_tables_json',OLD.extra_tables_json,'quote_json',OLD.quote_json,'estimate_at',OLD.estimate_at,'release_at',OLD.release_at,'checked_in_at',OLD.checked_in_at,'checked_out_at',OLD.checked_out_at,'sale_id',OLD.sale_id,'checkin_key',OLD.checkin_key,'revision',OLD.revision),json_object('id',NEW.id,'branch_id',NEW.branch_id,'arrival_date',NEW.arrival_date,'arrival_time',NEW.arrival_time,'pax',NEW.pax,'guest_name',NEW.guest_name,'guest_phone',NEW.guest_phone,'note',NEW.note,'internal_note',NEW.internal_note,'preference',NEW.preference,'preference_text',NEW.preference_text,'status',NEW.status,'table_id',NEW.table_id,'extra_tables_json',NEW.extra_tables_json,'quote_json',NEW.quote_json,'estimate_at',NEW.estimate_at,'release_at',NEW.release_at,'checked_in_at',NEW.checked_in_at,'checked_out_at',NEW.checked_out_at,'sale_id',NEW.sale_id,'checkin_key',NEW.checkin_key,'revision',NEW.revision));
END;
CREATE TRIGGER booking_assign_update AFTER UPDATE OF table_id,extra_tables_json,arrival_at,release_at,status ON bookings BEGIN

 DELETE FROM booking_tables WHERE booking_id=NEW.id;
 INSERT INTO booking_tables SELECT NEW.id,NEW.table_id,1 WHERE NEW.table_id IS NOT NULL;
 INSERT INTO booking_tables SELECT NEW.id,value,0 FROM json_each(NEW.extra_tables_json);
 SELECT CASE WHEN NEW.status IN ('requested','confirmed','checked_in') AND EXISTS (
  SELECT 1 FROM booking_tables a LEFT JOIN restaurant_tables t ON t.id=a.table_id
  LEFT JOIN table_groups g ON g.id=t.group_id
  WHERE a.booking_id=NEW.id AND (NEW.table_id IS NULL OR t.business_id<>NEW.business_id OR t.branch_id<>NEW.branch_id OR t.is_active<>1 OR g.is_active<>1)
 ) THEN RAISE(ABORT,'BOOKING_INVALID_TABLE') END;
 SELECT CASE WHEN NEW.status IN ('requested','confirmed','checked_in') AND EXISTS (
  SELECT 1 FROM booking_tables a JOIN booking_holds h ON h.assigned_table=a.table_id
  WHERE a.booking_id=NEW.id AND h.id<>NEW.id AND h.arrival_at<COALESCE(NEW.release_at,'9999')
  AND NEW.arrival_at<COALESCE(h.release_at,'9999')
 ) THEN RAISE(ABORT,'BOOKING_TABLE_CONFLICT') END;
END;

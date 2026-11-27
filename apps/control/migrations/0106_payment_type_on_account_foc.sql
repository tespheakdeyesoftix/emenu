-- Replace the group column constraint without rebuilding the payment table or its references.
ALTER TABLE pos_payment_types RENAME COLUMN payment_type_group TO payment_type_group_legacy;
ALTER TABLE pos_payment_types ADD COLUMN payment_type_group TEXT CHECK (
  payment_type_group IS NULL OR CASE payment_type_group
    WHEN 'Cash' THEN kind = 'cash'
    WHEN 'Credit Card' THEN kind = 'card'
    WHEN 'Bank' THEN kind = 'other'
    WHEN 'QR Payment' THEN kind = 'qr'
    WHEN 'On Account' THEN kind = 'other'
    WHEN 'FOC' THEN kind = 'other'
    WHEN 'Other' THEN kind = 'other'
    ELSE 0
  END
);
UPDATE pos_payment_types SET payment_type_group = payment_type_group_legacy;
ALTER TABLE pos_payment_types DROP COLUMN payment_type_group_legacy;

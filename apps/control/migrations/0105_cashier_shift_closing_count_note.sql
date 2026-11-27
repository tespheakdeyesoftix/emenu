-- Existing closing history remains valid without a note. New variance reasons are validated by the API.
ALTER TABLE cashier_shift_closing_counts ADD COLUMN note TEXT;

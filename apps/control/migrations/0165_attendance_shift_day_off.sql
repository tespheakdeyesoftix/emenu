-- Preserve existing shift rows and punch references while distinguishing days off from absences.
ALTER TABLE attendance_shift ADD COLUMN day_off INTEGER NOT NULL DEFAULT 0
  CHECK (day_off IN (0,1) AND (day_off=0 OR status='absent'));

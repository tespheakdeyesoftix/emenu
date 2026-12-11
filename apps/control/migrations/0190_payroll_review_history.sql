ALTER TABLE payroll_run ADD COLUMN changes_requested INTEGER NOT NULL DEFAULT 0 CHECK (changes_requested IN (0,1));
ALTER TABLE payroll_run ADD COLUMN history_json TEXT NOT NULL DEFAULT '[]'
  CHECK (json_valid(history_json) AND json_type(history_json)='array');

UPDATE payroll_run AS r
SET history_json=(
  SELECT json_group_array(json_object(
    'action',e.action,'actorId',e.actor,'actorName',u.display_name,'at',e.at,
    'revision',e.revision,'note',NULL,'changes',json('[]')
  ) ORDER BY e.at,e.sequence)
  FROM (
    SELECT 'submit' AS action,r.submitted_at AS at,r.submitted_by AS actor,r.submitted_revision AS revision,1 AS sequence
    UNION ALL SELECT 'approve',r.approved_at,r.approved_by,r.approved_revision,2
    UNION ALL SELECT 'finalize',r.finalized_at,r.finalized_by,r.revision,3
    UNION ALL SELECT 'cancel',r.cancelled_at,r.cancelled_by,r.revision,4
  ) e LEFT JOIN users u ON u.id=e.actor
  WHERE e.at IS NOT NULL
);

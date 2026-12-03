ALTER TABLE ai_findings ADD COLUMN notes_entry text;

WITH approved AS (
    SELECT f.id, i.id AS inspection_id, i.notes, f.angle,
           concat(f.angle, ' — ', f.description, CASE WHEN f.comment <> '' THEN ' ' || f.comment ELSE '' END) AS entry
    FROM inspections i
    JOIN ai_jobs j ON j.inspection_id = i.id
    JOIN ai_findings f ON f.job_id = j.id
    WHERE i.status = 'draft' AND i.kind = 'return'
      AND f.review_status = 'accepted' AND f.status = 'possible_change'
      AND j.pairs = (
          SELECT jsonb_agg(
              jsonb_build_object('angle', after_photo.angle, 'before_id', before_photo.id, 'after_id', after_photo.id)
              ORDER BY after_photo.angle
          )
          FROM photos after_photo
          JOIN photos before_photo ON before_photo.inspection_id = i.before_id AND before_photo.angle = after_photo.angle
          WHERE after_photo.inspection_id = i.id
      )
), tracked AS (
    UPDATE ai_findings f
    SET notes_entry = CASE
        WHEN position(E'\n\n' || approved.entry || E'\n\n' IN E'\n\n' || approved.notes || E'\n\n') > 0 THEN ''
        ELSE approved.entry
    END
    FROM approved
    WHERE f.id = approved.id
    RETURNING approved.inspection_id, f.angle, f.notes_entry
), added AS (
    SELECT inspection_id, string_agg(notes_entry, E'\n\n' ORDER BY angle) AS body
    FROM tracked
    WHERE notes_entry <> ''
    GROUP BY inspection_id
)
UPDATE inspections i
SET notes = concat_ws(E'\n\n', nullif(i.notes, ''), added.body), revision = i.revision + 1
FROM added
WHERE i.id = added.inspection_id;

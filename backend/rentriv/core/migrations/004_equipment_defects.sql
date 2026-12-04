CREATE TABLE equipment_defects (
    id text PRIMARY KEY,
    equipment_id text NOT NULL REFERENCES equipment,
    inspection_id text REFERENCES inspections,
    finding_id text UNIQUE REFERENCES ai_findings,
    description text NOT NULL,
    angle text NOT NULL DEFAULT '',
    status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'in_repair', 'repaired')),
    photo_keys text[] NOT NULL DEFAULT '{}',
    detected_at timestamptz NOT NULL DEFAULT now(),
    repair_started_at timestamptz,
    repaired_at timestamptz
);

CREATE INDEX equipment_defects_history ON equipment_defects(equipment_id, detected_at DESC, id);

INSERT INTO equipment_defects(id,equipment_id,inspection_id,finding_id,description,angle,photo_keys,detected_at)
SELECT DISTINCT ON (f.id) f.id,ri.equipment_id,i.id,f.id,
    concat_ws(' — ', nullif(f.description, ''), nullif(f.comment, '')),f.angle,
    CASE WHEN p.id IS NULL THEN ARRAY[]::text[] ELSE ARRAY[p.object_key] END,i.confirmed_at
FROM inspections i
JOIN rental_items ri ON ri.id=i.item_id
CROSS JOIN LATERAL jsonb_array_elements(i.report->'accepted_findings') entry
JOIN ai_findings f ON f.id=entry->>'id'
LEFT JOIN photos p ON p.id=entry->>'after_id'
WHERE i.status='confirmed'
ORDER BY f.id,i.confirmed_at,i.id;

INSERT INTO equipment_defects(id,equipment_id,inspection_id,description,angle,photo_keys,detected_at)
SELECT DISTINCT ON (ri.id,i.kind,p.angle,p.sha256)
    concat('photo-',ri.id,'-',i.kind,'-',right(p.angle,1),'-',p.sha256),
    ri.equipment_id,i.id,left(coalesce(nullif(i.notes,''),'Повреждение отмечено в осмотре.'),2000),
    p.angle,ARRAY[p.object_key],i.confirmed_at
FROM inspections i
JOIN rental_items ri ON ri.id=i.item_id
JOIN photos p ON p.inspection_id=i.id
WHERE i.status='confirmed' AND p.angle ~ '^Дефект [1-6]$'
AND NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(i.report->'accepted_findings') entry
    WHERE entry->>'angle'=p.angle
)
ORDER BY ri.id,i.kind,p.angle,p.sha256,i.confirmed_at,i.id;

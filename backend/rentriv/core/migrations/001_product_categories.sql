CREATE TABLE product_categories (
 id text PRIMARY KEY,
 org_id text NOT NULL REFERENCES organizations,
 name text NOT NULL,
 fields jsonb NOT NULL DEFAULT '[]',
 UNIQUE (org_id, name)
);

INSERT INTO product_categories (id, org_id, name)
SELECT gen_random_uuid()::text, org_id, category
FROM (SELECT org_id, category FROM equipment UNION SELECT org_id, category FROM templates) AS legacy;

ALTER TABLE equipment
 ADD COLUMN category_id text REFERENCES product_categories,
 ADD COLUMN sku text NOT NULL DEFAULT '',
 ADD COLUMN attributes jsonb NOT NULL DEFAULT '{}';

UPDATE equipment AS e SET category_id=c.id
FROM product_categories AS c WHERE c.org_id=e.org_id AND c.name=e.category;

ALTER TABLE templates
 ADD COLUMN category_id text REFERENCES product_categories,
 ADD COLUMN workflow text NOT NULL DEFAULT 'rental' CHECK (workflow IN ('rental','order_return')),
 DROP CONSTRAINT templates_org_id_category_version_key,
 ADD CONSTRAINT template_workflow_version UNIQUE (org_id, category, workflow, version);

UPDATE templates AS t SET category_id=c.id
FROM product_categories AS c WHERE c.org_id=t.org_id AND c.name=t.category;

ALTER TABLE rentals ADD COLUMN kind text NOT NULL DEFAULT 'rental' CHECK (kind IN ('rental','order_return'));
CREATE INDEX order_return_ref ON rentals(org_id, external_ref) WHERE kind='order_return';

ALTER TABLE rental_items
 ADD COLUMN quantity int NOT NULL DEFAULT 1 CHECK (quantity BETWEEN 1 AND 9999),
 DROP CONSTRAINT rental_items_status_check,
 ADD CHECK (status IN ('issue_draft','issued','return_draft','order_return_draft','returned','cancelled'));

ALTER TABLE inspections
 DROP CONSTRAINT inspections_kind_check,
 ADD CHECK (kind IN ('issue','return','order_return'));

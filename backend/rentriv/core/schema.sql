CREATE TABLE IF NOT EXISTS organizations (
 id text PRIMARY KEY, name text NOT NULL, timezone text NOT NULL DEFAULT 'Europe/Moscow'
);
CREATE TABLE IF NOT EXISTS locations (
 id text PRIMARY KEY, org_id text NOT NULL REFERENCES organizations, name text NOT NULL,
 timezone text NOT NULL, UNIQUE (org_id, name)
);
CREATE TABLE IF NOT EXISTS users (
 id text PRIMARY KEY, email text UNIQUE NOT NULL, name text NOT NULL, password_hash text NOT NULL
);
CREATE TABLE IF NOT EXISTS memberships (
 org_id text REFERENCES organizations, user_id text REFERENCES users,
 role text NOT NULL CHECK (role IN ('owner','manager','operator')),
 location_ids text[] NOT NULL DEFAULT '{}', active boolean NOT NULL DEFAULT true, PRIMARY KEY (org_id, user_id)
);
CREATE TABLE IF NOT EXISTS sessions (
 token_hash text PRIMARY KEY, refresh_hash text UNIQUE NOT NULL, user_id text NOT NULL REFERENCES users,
 expires_at timestamptz NOT NULL, refresh_expires_at timestamptz NOT NULL
);
CREATE TABLE IF NOT EXISTS invitations (
 token_hash text PRIMARY KEY, org_id text NOT NULL REFERENCES organizations, email text NOT NULL,
 role text NOT NULL CHECK (role IN ('manager','operator')), location_ids text[] NOT NULL,
 expires_at timestamptz NOT NULL, consumed_at timestamptz
);
CREATE TABLE IF NOT EXISTS templates (
 id text PRIMARY KEY, org_id text NOT NULL REFERENCES organizations, category text NOT NULL,
 version int NOT NULL, angles text[] NOT NULL, checklist text[] NOT NULL, kit text[] NOT NULL,
 UNIQUE (org_id, category, version)
);
CREATE TABLE IF NOT EXISTS equipment (
 id text PRIMARY KEY, org_id text NOT NULL REFERENCES organizations, location_id text NOT NULL REFERENCES locations,
 name text NOT NULL, category text NOT NULL, model text NOT NULL, inventory_no text NOT NULL, serial_no text NOT NULL,
 kit text[] NOT NULL DEFAULT '{}', qr_token text UNIQUE NOT NULL,
 condition text NOT NULL DEFAULT 'available' CHECK (condition IN ('available','review','unavailable')),
 UNIQUE (org_id, inventory_no)
);
CREATE TABLE IF NOT EXISTS rentals (
 id text PRIMARY KEY, org_id text NOT NULL REFERENCES organizations, location_id text NOT NULL REFERENCES locations,
 external_ref text NOT NULL, customer_ref text NOT NULL, expected_return_at date, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS rental_items (
 id text PRIMARY KEY, rental_id text NOT NULL REFERENCES rentals, equipment_id text NOT NULL REFERENCES equipment,
 status text NOT NULL CHECK (status IN ('issue_draft','issued','return_draft','returned','cancelled')),
 issued_at timestamptz, returned_at timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS one_active_rental ON rental_items(equipment_id)
 WHERE status IN ('issue_draft','issued','return_draft');
CREATE TABLE IF NOT EXISTS inspections (
 id text PRIMARY KEY, item_id text NOT NULL REFERENCES rental_items, kind text NOT NULL CHECK (kind IN ('issue','return')),
 status text NOT NULL CHECK (status IN ('draft','confirmed','cancelled')), revision int NOT NULL DEFAULT 1,
 version int NOT NULL DEFAULT 1, template_id text NOT NULL REFERENCES templates,
 before_id text REFERENCES inspections, previous_id text REFERENCES inspections, reason text,
 operator_id text NOT NULL REFERENCES users, checklist jsonb NOT NULL DEFAULT '{}', kit jsonb NOT NULL DEFAULT '{}',
 notes text NOT NULL DEFAULT '', condition text NOT NULL DEFAULT 'available', confirmed_at timestamptz,
 report jsonb, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS one_draft ON inspections(item_id, kind) WHERE status = 'draft';
CREATE TABLE IF NOT EXISTS blobs (
 object_key text PRIMARY KEY, content bytea NOT NULL
);
CREATE TABLE IF NOT EXISTS photos (
 id text PRIMARY KEY, inspection_id text NOT NULL REFERENCES inspections, angle text NOT NULL,
 object_key text NOT NULL, sha256 text NOT NULL, mime text NOT NULL, size int NOT NULL, source text NOT NULL,
 captured_at timestamptz, received_at timestamptz NOT NULL DEFAULT now(), UNIQUE (inspection_id, angle)
);
CREATE TABLE IF NOT EXISTS ai_jobs (
 id text PRIMARY KEY, inspection_id text NOT NULL REFERENCES inspections, input_hash text NOT NULL,
 pairs jsonb NOT NULL, state text NOT NULL DEFAULT 'queued', model text NOT NULL,
 prompt_version text NOT NULL DEFAULT '1', attempts int NOT NULL DEFAULT 0,
 next_at timestamptz NOT NULL DEFAULT now(), started_at timestamptz, finished_at timestamptz, error text,
 UNIQUE(inspection_id, input_hash)
);
CREATE TABLE IF NOT EXISTS ai_findings (
 id text PRIMARY KEY, job_id text NOT NULL REFERENCES ai_jobs, angle text NOT NULL,
 before_id text NOT NULL, after_id text NOT NULL, status text NOT NULL,
 description text NOT NULL, location text NOT NULL,
 review_status text NOT NULL DEFAULT 'pending', comment text NOT NULL DEFAULT '',
 reviewer_id text REFERENCES users, reviewed_at timestamptz
);
CREATE TABLE IF NOT EXISTS documents (
 inspection_id text PRIMARY KEY REFERENCES inspections, object_key text, state text NOT NULL DEFAULT 'queued',
 attempts int NOT NULL DEFAULT 0, next_at timestamptz NOT NULL DEFAULT now(), started_at timestamptz, generated_at timestamptz
);
CREATE TABLE IF NOT EXISTS document_links (
 token_hash text PRIMARY KEY, inspection_id text NOT NULL REFERENCES documents, creator_id text NOT NULL REFERENCES users,
 expires_at timestamptz NOT NULL, revoked_at timestamptz
);
CREATE TABLE IF NOT EXISTS audit_events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY, org_id text NOT NULL REFERENCES organizations,
 actor_id text NOT NULL REFERENCES users, location_id text REFERENCES locations, action text NOT NULL, entity_id text,
 detail jsonb NOT NULL DEFAULT '{}', created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS request_keys (
 org_id text NOT NULL REFERENCES organizations, user_id text NOT NULL REFERENCES users,
 scope text NOT NULL, key text NOT NULL, input_hash text NOT NULL, result jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(org_id, user_id, scope, key)
);
CREATE TABLE IF NOT EXISTS login_limits (
 key text PRIMARY KEY, attempts int NOT NULL, reset_at timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS equipment_org_location ON equipment(org_id, location_id);
CREATE INDEX IF NOT EXISTS rentals_org_location ON rentals(org_id, location_id, created_at DESC);
CREATE INDEX IF NOT EXISTS audit_org_date ON audit_events(org_id, created_at DESC);
CREATE INDEX IF NOT EXISTS inspection_item_history ON inspections(item_id, kind, version DESC);
CREATE TABLE IF NOT EXISTS password_resets (
 token_hash text PRIMARY KEY, user_id text NOT NULL REFERENCES users, expires_at timestamptz NOT NULL,
 consumed_at timestamptz
);
CREATE INDEX IF NOT EXISTS password_resets_user ON password_resets(user_id);
ALTER TABLE equipment ADD COLUMN IF NOT EXISTS specifications text NOT NULL DEFAULT '';
ALTER TABLE equipment ADD COLUMN IF NOT EXISTS cover_key text;
ALTER TABLE equipment ADD COLUMN IF NOT EXISTS cover_mime text;

import os
from pathlib import Path
from uuid import uuid4

import psycopg
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb


def connect():
    return psycopg.connect(os.environ.get("DATABASE_URL", "postgresql:///rentriv"), row_factory=dict_row)


def initialize_database():
    if os.environ.get("DATABASE_AUTO_MIGRATE", "1") == "1":
        migrate()


def migrate():
    with connect() as db:
        db.execute("SELECT pg_advisory_xact_lock(748001)")
        root = Path(__file__).parent
        db.execute((root / "schema.sql").read_text())
        db.execute("CREATE TABLE IF NOT EXISTS schema_versions (name text PRIMARY KEY)")
        applied = {row["name"] for row in db.execute("SELECT name FROM schema_versions")}
        for migration in sorted((root / "migrations").glob("*.sql")):
            if migration.name not in applied:
                db.execute(migration.read_text())
                db.execute("INSERT INTO schema_versions(name) VALUES (%s)", (migration.name,))


def uid():
    return str(uuid4())


def audit(db, actor, action, entity_id=None, location_id=None, detail=None):
    db.execute(
        """INSERT INTO audit_events(org_id,actor_id,location_id,action,entity_id,detail)
           VALUES (%s,%s,%s,%s,%s,%s)""",
        (actor["org_id"], actor["user_id"], location_id, action, entity_id, Jsonb(detail or {})),
    )

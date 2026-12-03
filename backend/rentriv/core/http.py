import hashlib
import json
from datetime import date, datetime

from fastapi import HTTPException


def fail(status, code, message):
    raise HTTPException(status, {"code": code, "message": message})


def text(value, label, limit=200, required=False):
    if not isinstance(value, str) or len(value.strip()) > limit or (required and not value.strip()):
        fail(422, "validation", f"Проверьте поле «{label}».")
    return value.strip()


def labels(values, label, required=False):
    if not isinstance(values, list) or len(values) > 24 or (required and not values):
        fail(422, "validation", f"Проверьте список «{label}».")
    result = [text(value, label, 100, True) for value in values]
    if len(set(result)) != len(result):
        fail(422, "validation", f"Уберите повторяющиеся пункты в списке «{label}».")
    return result


def json_value(value):
    return json.loads(json.dumps(value, default=encode))


def encode(value):
    if isinstance(value, (date, datetime)):
        return value.isoformat()
    raise TypeError(type(value).__name__)


def digest(value):
    return hashlib.sha256(value).hexdigest()


def fingerprint(value):
    return digest(json.dumps(value, default=encode, sort_keys=True).encode())


def idem(db, request, actor, scope, payload, mutate):
    key = request.headers.get("Idempotency-Key")
    if not key:
        return mutate()
    text(key, "Idempotency-Key", 120)
    user, org = actor["user_id"], actor["org_id"]
    db.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"{org}:{user}:{scope}:{key}",))
    row = db.execute(
        "SELECT input_hash,result FROM request_keys WHERE org_id=%s AND user_id=%s AND scope=%s AND key=%s",
        (org, user, scope, key),
    ).fetchone()
    input_hash = fingerprint(payload)
    if row:
        if row["input_hash"] != input_hash:
            fail(409, "idempotency_conflict", "Этот ключ уже использован для другого запроса.")
        return row["result"]
    result = json_value(mutate())
    from psycopg.types.json import Jsonb

    db.execute(
        "INSERT INTO request_keys(org_id,user_id,scope,key,input_hash,result) VALUES (%s,%s,%s,%s,%s,%s)",
        (org, user, scope, key, input_hash, Jsonb(result)),
    )
    return result

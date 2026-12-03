from math import isfinite

from fastapi import APIRouter, Request
from psycopg.errors import UniqueViolation
from psycopg.types.json import Jsonb

from ..core.database import audit, connect, uid
from ..core.http import fail, idem, text
from ..core.security import actor, require_role

router = APIRouter()


def category_list(db, current):
    return db.execute(
        "SELECT id,name,fields FROM product_categories WHERE org_id=%s ORDER BY name,id",
        (current["org_id"],),
    ).fetchall()


def resolve_category(db, current, category_id=None, legacy_name=None):
    if category_id is not None:
        category = db.execute(
            "SELECT id,name,fields FROM product_categories WHERE org_id=%s AND id=%s FOR SHARE",
            (current["org_id"], text(category_id, "Категория", required=True)),
        ).fetchone()
        if not category:
            fail(404, "category_not_found", "Категория не найдена.")
        return category
    name = text(legacy_name, "Категория", required=True)
    return ensure_category(db, current["org_id"], name)


def ensure_category(db, org_id, name):
    db.execute(
        "INSERT INTO product_categories(id,org_id,name) VALUES (%s,%s,%s) ON CONFLICT(org_id,name) DO NOTHING",
        (uid(), org_id, name),
    )
    return db.execute(
        "SELECT id,name,fields FROM product_categories WHERE org_id=%s AND name=%s FOR SHARE",
        (org_id, name),
    ).fetchone()


def parse_fields(values, existing=()):
    if not isinstance(values, list) or len(values) > 20:
        fail(422, "category_fields", "В категории допустимо не больше 20 полей.")
    definitions = {field["id"]: field for field in existing}
    seen_ids, seen_labels, fields = set(), set(), []
    for value in values:
        if not isinstance(value, dict):
            fail(422, "category_fields", "Проверьте поля категории.")
        field_id = value.get("id")
        label = text(value.get("label"), "Название поля", 80, True)
        kind, required = value.get("kind"), value.get("required", False)
        if kind not in ("text", "number", "boolean") or type(required) is not bool:
            fail(422, "category_fields", "Проверьте тип и обязательность поля.")
        if label.casefold() in seen_labels:
            fail(422, "category_fields", "Названия полей в категории должны различаться.")
        if field_id is None:
            field_id = uid()
        elif not isinstance(field_id, str) or field_id in seen_ids or field_id not in definitions:
            fail(422, "category_fields", "Неизвестный идентификатор поля.")
        elif definitions[field_id]["kind"] != kind:
            fail(409, "category_field_type", "Тип существующего поля изменить нельзя.")
        seen_ids.add(field_id)
        seen_labels.add(label.casefold())
        fields.append({"id": field_id, "label": label, "kind": kind, "required": required})
    return fields


def validate_attributes(definitions, values):
    fields = {field["id"]: field for field in definitions}
    if not isinstance(values, dict) or set(values) - fields.keys():
        fail(422, "product_attributes", "Проверьте характеристики выбранной категории.")
    result = {}
    for field in fields.values():
        value = values.get(field["id"])
        label = field["label"]
        if value is None or value == "":
            if field["required"]:
                fail(422, "product_attributes", f"Заполните поле «{label}».")
            continue
        if field["kind"] == "text":
            value = text(value, label, 400, True)
        elif field["kind"] == "number" and (
            type(value) not in (int, float) or abs(value) > 10**12 or not isfinite(value)
        ):
            fail(422, "product_attributes", f"Укажите число в поле «{label}».")
        elif field["kind"] == "boolean" and type(value) is not bool:
            fail(422, "product_attributes", f"Выберите ответ в поле «{label}».")
        result[field["id"]] = value
    return result


@router.get("/categories")
def list_categories(request: Request):
    with connect() as db:
        return category_list(db, actor(db, request))


@router.post("/categories")
def create_category(request: Request, body: dict):
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner", "manager")

        def create():
            name = text(body.get("name"), "Категория", required=True)
            fields = parse_fields(body.get("fields", []))
            try:
                result = db.execute(
                    "INSERT INTO product_categories VALUES (%s,%s,%s,%s) RETURNING id,name,fields",
                    (uid(), current["org_id"], name, Jsonb(fields)),
                ).fetchone()
            except UniqueViolation:
                fail(409, "category_exists", "Категория с таким названием уже есть.")
            audit(db, current, "category.created", result["id"])
            return result

        return idem(db, request, current, "category.create", body, create)


@router.patch("/categories/{category_id}")
def update_category(request: Request, category_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner", "manager")
        def update():
            row = db.execute(
                "SELECT * FROM product_categories WHERE org_id=%s AND id=%s FOR UPDATE",
                (current["org_id"], category_id),
            ).fetchone()
            if not row:
                fail(404, "category_not_found", "Категория не найдена.")
            name = text(body.get("name", row["name"]), "Категория", required=True)
            existing = row["fields"]
            fields = parse_fields(body["fields"], existing) if "fields" in body else existing
            removed = {field["id"] for field in existing} - {field["id"] for field in fields}
            if removed and db.execute(
                "SELECT 1 FROM equipment WHERE category_id=%s AND attributes ?| %s LIMIT 1",
                (category_id, sorted(removed)),
            ).fetchone():
                fail(409, "category_field_in_use", "У поля уже есть значения в карточках товаров.")
            try:
                result = db.execute(
                    "UPDATE product_categories SET name=%s,fields=%s WHERE id=%s RETURNING id,name,fields",
                    (name, Jsonb(fields), category_id),
                ).fetchone()
            except UniqueViolation:
                fail(409, "category_exists", "Категория с таким названием уже есть.")
            if name != row["name"]:
                db.execute("UPDATE equipment SET category=%s WHERE category_id=%s", (name, category_id))
                db.execute("UPDATE templates SET category=%s WHERE category_id=%s", (name, category_id))
            audit(db, current, "category.updated", category_id)
            return result

        return idem(db, request, current, f"category.update:{category_id}", body, update)

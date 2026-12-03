from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from fastapi import APIRouter, Request
from psycopg.errors import UniqueViolation
from psycopg.types.json import Jsonb

from ..core.database import audit, connect, uid
from ..core.http import fail, idem, labels, text
from ..core.security import actor, require_location, require_role, token
from .categories import resolve_category, validate_attributes

router = APIRouter()

EQUIPMENT = """SELECT e.*,l.name AS location_name,
    CASE WHEN ri.status IN ('issued','return_draft') THEN 'rented'
         WHEN ri.status='issue_draft' THEN 'reserved' ELSE e.condition END AS status,
    ri.rental_id,ri.id AS item_id
    FROM equipment e JOIN locations l ON l.id=e.location_id LEFT JOIN rental_items ri
      ON ri.equipment_id=e.id AND ri.status IN ('issue_draft','issued','return_draft')"""


def equipment_record(db, current, field, value):
    if field not in ("id", "qr_token"):
        raise ValueError(field)
    item = db.execute(
        EQUIPMENT + f" WHERE e.org_id=%s AND e.{field}=%s", (current["org_id"], value)
    ).fetchone()
    if not item:
        fail(404, "not_found", "Оборудование не найдено.")
    require_location(current, item["location_id"])
    item["history"] = db.execute(
        """SELECT i.id,i.kind,i.version,i.confirmed_at,u.name AS operator,d.state AS document_state
           FROM inspections i JOIN rental_items ri ON ri.id=i.item_id JOIN users u ON u.id=i.operator_id
           LEFT JOIN documents d ON d.inspection_id=i.id
           WHERE ri.equipment_id=%s AND i.status='confirmed'
           ORDER BY i.confirmed_at DESC,i.version DESC LIMIT 50""", (item["id"],),
    ).fetchall()
    return item


def equipment_list(db, current, location="", query="", status="", limit=100, offset=0, category=""):
    return db.execute(
        "SELECT * FROM (" + EQUIPMENT + """ WHERE e.org_id=%s AND (%s OR e.location_id=ANY(%s))
        AND (%s='' OR e.location_id=%s)
        AND (%s='' OR e.category_id=%s)
        AND (%s='' OR concat_ws(' ',e.name,e.sku,e.inventory_no,e.serial_no,e.model) ILIKE %s)
        ) AS catalog WHERE (%s='' OR status=%s) ORDER BY inventory_no,id LIMIT %s OFFSET %s""",
        (current["org_id"], current["role"] == "owner", current["location_ids"], location, location,
         category, category, query, f"%{query}%", status, status, limit, offset),
    ).fetchall()


@router.get("/equipment")
def list_equipment(request: Request, location: str = "", q: str = "", status: str = "", limit: int = 100, offset: int = 0, category: str = ""):
    with connect() as db:
        current = actor(db, request)
        return equipment_list(db, current, location, q, status, min(max(1, limit), 200), max(0, offset), category)


@router.get("/equipment/{equipment_id}")
def get_equipment(request: Request, equipment_id: str):
    with connect() as db:
        return equipment_record(db, actor(db, request), "id", equipment_id)


@router.get("/qr/{value}")
def resolve_qr(request: Request, value: str):
    with connect() as db:
        return equipment_record(db, actor(db, request), "qr_token", value)


@router.post("/equipment")
def create_equipment(request: Request, body: dict):
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner", "manager")

        def create():
            location = text(body.get("location_id"), "Точка", required=True)
            require_location(current, location)
            if not db.execute("SELECT 1 FROM locations WHERE org_id=%s AND id=%s", (current["org_id"], location)).fetchone():
                fail(422, "validation", "Выберите точку проката.")
            item_id = uid()
            category = resolve_category(db, current, body.get("category_id"), body.get("category"))
            attributes = validate_attributes(category["fields"], body.get("attributes", {}))
            inventory = text(body.get("inventory_no", ""), "Инвентарный номер").upper()
            if not inventory:
                inventory = "PRD-" + item_id.replace("-", "")[:12].upper()
            try:
                db.execute(
                    """INSERT INTO equipment(id,org_id,location_id,name,category,model,inventory_no,serial_no,kit,qr_token,specifications,category_id,sku,attributes)
                       VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                    (item_id, current["org_id"], location, text(body.get("name"), "Название", required=True),
                     category["name"], text(body.get("model", ""), "Модель"), inventory,
                     text(body.get("serial_no", ""), "Серийный номер"), labels(body.get("kit", []), "Комплектность"), token(),
                     text(body.get("specifications", ""), "Характеристики", 1800), category["id"],
                     text(body.get("sku", ""), "Артикул", 100), Jsonb(attributes)),
                )
            except UniqueViolation:
                fail(409, "inventory_exists", "Такой инвентарный номер уже используется.")
            audit(db, current, "equipment.created", item_id, location)
            return equipment_record(db, current, "id", item_id)

        return idem(db, request, current, "equipment.create", body, create)


@router.patch("/equipment/{equipment_id}")
def update_equipment(request: Request, equipment_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner", "manager")
        item = equipment_record(db, current, "id", equipment_id)
        condition = body.get("condition", item["condition"])
        if condition not in ("available", "review", "unavailable"):
            fail(422, "validation", "Выберите состояние оборудования.")
        category = resolve_category(
            db, current, body.get("category_id", item["category_id"]), item["category"],
        )
        locked = db.execute("SELECT * FROM equipment WHERE id=%s FOR UPDATE", (equipment_id,)).fetchone()
        if locked["condition"] != item["condition"] or locked["category_id"] != item["category_id"]:
            fail(409, "version_conflict", "Состояние изменилось. Обновите карточку.")
        active = db.execute(
            "SELECT 1 FROM rental_items WHERE equipment_id=%s AND status IN ('issue_draft','issued','return_draft')",
            (equipment_id,),
        ).fetchone()
        if active and condition != item["condition"]:
            fail(409, "equipment_busy", "Сначала завершите аренду.")
        changed_category = category["id"] != locked["category_id"]
        attributes = locked["attributes"]
        if "attributes" in body or changed_category:
            attributes = validate_attributes(category["fields"], body.get("attributes", {}))
        db.execute(
            """UPDATE equipment SET name=%s,model=%s,serial_no=%s,kit=%s,condition=%s,specifications=%s,
               category=%s,category_id=%s,sku=%s,attributes=%s WHERE id=%s""",
            (text(body.get("name", locked["name"]), "Название", required=True),
             text(body.get("model", locked["model"]), "Модель"),
             text(body.get("serial_no", locked["serial_no"]), "Серийный номер"),
             labels(body.get("kit", locked["kit"]), "Комплектность"), condition,
             text(body.get("specifications", locked["specifications"]), "Характеристики", 1800),
             category["name"], category["id"], text(body.get("sku", locked["sku"]), "Артикул", 100),
             Jsonb(attributes), equipment_id),
        )
        audit(db, current, "equipment.updated", equipment_id, item["location_id"], {"condition": condition})
        return equipment_record(db, current, "id", equipment_id)


def locations(db, current):
    return db.execute(
        "SELECT id,name,timezone FROM locations WHERE org_id=%s AND (%s OR id=ANY(%s)) ORDER BY name,id",
        (current["org_id"], current["role"] == "owner", current["location_ids"]),
    ).fetchall()


@router.get("/locations")
def list_locations(request: Request):
    with connect() as db:
        return locations(db, actor(db, request))


@router.post("/locations")
def create_location(request: Request, body: dict):
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner")

        def create():
            name = text(body.get("name"), "Название точки", required=True)
            timezone = text(body.get("timezone", current["timezone"]), "Часовой пояс", required=True)
            try:
                ZoneInfo(timezone)
            except (ZoneInfoNotFoundError, ValueError):
                fail(422, "invalid_timezone", "Укажите часовой пояс, например Europe/Moscow.")
            item_id = uid()
            try:
                db.execute("INSERT INTO locations VALUES (%s,%s,%s,%s)", (item_id, current["org_id"], name, timezone))
            except UniqueViolation:
                fail(409, "location_exists", "Точка с таким названием уже есть.")
            audit(db, current, "location.created", item_id, item_id)
            return {"id": item_id, "name": name, "timezone": timezone}

        return idem(db, request, current, "location.create", body, create)


def templates(db, current):
    return db.execute(
        """SELECT DISTINCT ON (category,workflow) id,category,category_id,workflow,version,angles,checklist,kit
           FROM templates WHERE org_id=%s AND version>0 ORDER BY category,workflow,version DESC""",
        (current["org_id"],),
    ).fetchall()


@router.get("/templates")
def list_templates(request: Request):
    with connect() as db:
        return templates(db, actor(db, request))


@router.post("/templates")
def create_template(request: Request, body: dict):
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner", "manager")

        def create():
            category = resolve_category(db, current, body.get("category_id"), body.get("category"))
            workflow = body.get("workflow", "rental")
            if workflow not in ("rental", "order_return"):
                fail(422, "template_workflow", "Выберите операцию для шаблона.")
            angles = labels(body.get("angles"), "Ракурсы", required=True)
            checks, kit = labels(body.get("checklist", []), "Чек-лист"), labels(body.get("kit", []), "Комплектность")
            db.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s,1))", (category["id"] + ":" + workflow,))
            result = db.execute(
                """INSERT INTO templates(id,org_id,category,version,angles,checklist,kit,category_id,workflow)
                   SELECT %s,%s,%s,COALESCE(MAX(version),0)+1,%s,%s,%s,%s,%s FROM templates
                   WHERE category_id=%s AND workflow=%s RETURNING *""",
                (uid(), current["org_id"], category["name"], angles, checks, kit, category["id"], workflow,
                 category["id"], workflow),
            ).fetchone()
            audit(db, current, "template.published", result["id"], detail={"version": result["version"]})
            return result

        return idem(db, request, current, "template.publish", body, create)


@router.get("/equipment/{equipment_id}/cover")
def get_cover(request: Request, equipment_id: str):
    from fastapi import Response
    from ..core import storage

    with connect() as db:
        item = equipment_record(db, actor(db, request), "id", equipment_id)
        if not item["cover_key"]:
            fail(404, "not_found", "Фото оборудования отсутствует.")
        return Response(storage.get(db, item["cover_key"]), media_type=item["cover_mime"],
                        headers={"Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff"})


@router.post("/equipment/{equipment_id}/cover")
def set_cover(request: Request, equipment_id: str, body: dict):
    from ..core import storage
    from ..core.http import digest
    from .inspections import validated_photo

    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner", "manager")
        item = equipment_record(db, current, "id", equipment_id)
        content, mime = validated_photo(body.get("data"))
        key = f"{current['org_id']}/equipment/{equipment_id}/{digest(content)}"
        storage.put(db, key, content, mime)
        db.execute("UPDATE equipment SET cover_key=%s,cover_mime=%s WHERE id=%s", (key, mime, equipment_id))
        audit(db, current, "equipment.cover_changed", equipment_id, item["location_id"])
        return {"ok": True}

from datetime import date

from fastapi import APIRouter, Request
from psycopg.errors import UniqueViolation
from psycopg.types.json import Jsonb

from ..core.database import audit, connect, uid
from ..core.http import fail, idem, text
from ..core.security import actor, require_location
from .catalog import equipment_list, locations, templates
from .categories import category_list, resolve_category

router = APIRouter()


def rental_status(items):
    states = {item["status"] for item in items} - {"cancelled"}
    if not states:
        return "cancelled"
    if states in ({"issue_draft"}, {"order_return_draft"}):
        return "draft"
    if states == {"returned"}:
        return "closed"
    if "returned" in states:
        return "partial"
    return "active"


def rental_record(db, current, rental_id):
    rental = db.execute(
        """SELECT r.*,l.name AS location_name FROM rentals r JOIN locations l ON l.id=r.location_id
           WHERE r.id=%s AND r.org_id=%s""", (rental_id, current["org_id"]),
    ).fetchone()
    if not rental:
        fail(404, "not_found", "Аренда не найдена.")
    require_location(current, rental["location_id"])
    rental["items"] = db.execute(
        """SELECT ri.*,e.name,e.inventory_no,e.sku,e.category,e.model,
           (SELECT i.id FROM inspections i WHERE i.item_id=ri.id AND i.kind='issue' AND i.status<>'cancelled'
            ORDER BY i.version DESC,i.created_at DESC LIMIT 1) AS issue_id,
           (SELECT i.id FROM inspections i WHERE i.item_id=ri.id AND i.kind IN ('return','order_return') AND i.status<>'cancelled'
            ORDER BY i.version DESC,i.created_at DESC LIMIT 1) AS return_id
           FROM rental_items ri JOIN equipment e ON e.id=ri.equipment_id
           WHERE ri.rental_id=%s ORDER BY e.inventory_no,e.id""", (rental_id,),
    ).fetchall()
    rental["status"] = rental_status(rental["items"])
    return rental


def rental_list(db, current, location="", q="", limit=100, offset=0):
    rows = db.execute(
        """SELECT r.id FROM rentals r WHERE r.org_id=%s AND (%s OR r.location_id=ANY(%s))
           AND (%s='' OR location_id=%s) AND (%s='' OR concat_ws(' ',external_ref,customer_ref) ILIKE %s
             OR EXISTS(SELECT 1 FROM rental_items ri JOIN equipment e ON e.id=ri.equipment_id
                       WHERE ri.rental_id=r.id AND concat_ws(' ',e.name,e.sku,e.inventory_no) ILIKE %s))
           ORDER BY r.created_at DESC,r.id LIMIT %s OFFSET %s""",
        (current["org_id"], current["role"] == "owner", current["location_ids"], location, location,
         q, f"%{q}%", f"%{q}%", limit, offset),
    ).fetchall()
    return [rental_record(db, current, row["id"]) for row in rows]


@router.get("/rentals")
def list_rentals(request: Request, location: str = "", q: str = "", limit: int = 100, offset: int = 0):
    with connect() as db:
        return rental_list(db, actor(db, request), location, q, min(max(limit, 1), 200), max(offset, 0))


@router.get("/rentals/{rental_id}")
def get_rental(request: Request, rental_id: str):
    with connect() as db:
        return rental_record(db, actor(db, request), rental_id)


def inspection_template(db, current, item, kind):
    workflow = "order_return" if kind == "order_return" else "rental"
    category = resolve_category(db, current, item.get("category_id"), item["category"])
    query = "SELECT id,kit FROM templates WHERE category_id=%s AND workflow=%s ORDER BY version DESC LIMIT 1"
    template = db.execute(query, (category["id"], workflow)).fetchone()
    if template or workflow == "rental":
        if not template:
            fail(422, "missing_template", f"Создайте шаблон аренды для категории «{category['name']}».")
        return template
    # Version zero is the default until the organization publishes its own template.
    db.execute(
        """INSERT INTO templates(id,org_id,category,version,angles,checklist,kit,category_id,workflow)
           VALUES (%s,%s,%s,0,%s,%s,'{}',%s,'order_return')
           ON CONFLICT (org_id,category,workflow,version) DO NOTHING""",
        (uid(), current["org_id"], category["name"], ["Товар"],
         ["Состояние товара зафиксировано", "Упаковка проверена", "Комплектность сверена"], category["id"]),
    )
    return db.execute(query, (category["id"], workflow)).fetchone()


def insert_draft(db, current, item, kind, before=None):
    if before:
        template = before["template_id"]
        kit = list(before["kit"])
    else:
        latest = inspection_template(db, current, item, kind)
        template = latest["id"]
        kit = list(dict.fromkeys([*latest["kit"], *item["kit"]]))
    inspection_id = uid()
    db.execute(
        """INSERT INTO inspections(id,item_id,kind,status,template_id,before_id,operator_id,kit)
           VALUES (%s,%s,%s,'draft',%s,%s,%s,%s)""",
        (inspection_id, item["id"], kind, template, before["id"] if before else None,
         current["user_id"], Jsonb(dict.fromkeys(kit))),
    )
    return inspection_id


@router.post("/order-returns")
def create_order_return(request: Request, body: dict):
    reference = text(body.get("order_ref"), "Номер заказа", 120, True)
    equipment_id = text(body.get("equipment_id"), "Товар", required=True)
    quantity = body.get("quantity", 1)
    if type(quantity) is not int or not 1 <= quantity <= 9999:
        fail(422, "return_quantity", "Укажите количество от 1 до 9999.")
    with connect() as db:
        current = actor(db, request)
        org = current["org_id"]

        def create():
            item = db.execute("SELECT * FROM equipment WHERE id=%s AND org_id=%s", (equipment_id, org)).fetchone()
            if not item:
                fail(404, "not_found", "Товар не найден.")
            location = item["location_id"]
            require_location(current, location)
            resolve_category(db, current, item["category_id"], item["category"])
            locked = db.execute("SELECT * FROM equipment WHERE id=%s FOR SHARE", (equipment_id,)).fetchone()
            if locked["category_id"] != item["category_id"]:
                fail(409, "category_changed", "Категория позиции изменилась. Выберите товар заново.")
            item = locked
            key = f"{org}:{equipment_id}:{reference.casefold()}"
            db.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s,2))", (key,))
            pending = db.execute(
                """SELECT i.id,ri.quantity FROM rentals r JOIN rental_items ri ON ri.rental_id=r.id
                   JOIN inspections i ON i.item_id=ri.id
                   WHERE r.org_id=%s AND r.kind='order_return' AND r.external_ref=%s AND ri.equipment_id=%s
                     AND i.kind='order_return' AND i.status='draft' AND i.previous_id IS NULL""",
                (org, reference, equipment_id),
            ).fetchone()
            if pending:
                if pending["quantity"] != quantity:
                    fail(409, "return_exists", "Для этого заказа и товара уже есть черновик с другим количеством.")
                return {"id": pending["id"]}
            operation_id, item_id = uid(), uid()
            db.execute(
                """INSERT INTO rentals(id,org_id,location_id,external_ref,customer_ref,kind)
                   VALUES (%s,%s,%s,%s,'','order_return')""", (operation_id, org, location, reference),
            )
            db.execute(
                """INSERT INTO rental_items(id,rental_id,equipment_id,status,quantity)
                   VALUES (%s,%s,%s,'order_return_draft',%s)""", (item_id, operation_id, equipment_id, quantity),
            )
            inspection = insert_draft(db, current, {**item, "id": item_id}, "order_return")
            audit(db, current, "order_return.created", inspection, location, {"quantity": quantity})
            return {"id": inspection}

        return idem(db, request, current, "order_returns.create", body, create)


@router.post("/rentals")
def create_rental(request: Request, body: dict):
    ids = body.get("equipment_ids")
    if not isinstance(ids, list) or not 1 <= len(ids) <= 40 or not all(isinstance(item, str) for item in ids):
        fail(422, "validation", "Выберите от одной до 40 единиц оборудования.")
    if len(set(ids)) != len(ids):
        fail(422, "validation", "Уберите повторяющиеся единицы оборудования.")
    raw_date = text(body.get("expected_return_at") or "", "Плановый возврат")
    try:
        due = date.fromisoformat(raw_date) if raw_date else None
    except ValueError:
        fail(422, "validation", "Укажите дату в формате ГГГГ-ММ-ДД.")
    with connect() as db:
        current = actor(db, request)

        def create():
            inventory = db.execute(
                "SELECT * FROM equipment WHERE org_id=%s AND id=ANY(%s) ORDER BY id",
                (current["org_id"], ids),
            ).fetchall()
            if len(inventory) != len(ids):
                fail(404, "not_found", "Оборудование не найдено.")
            location = inventory[0]["location_id"]
            require_location(current, location)
            if any(row["location_id"] != location for row in inventory):
                fail(422, "mixed_locations", "Добавьте в договор оборудование из одной точки.")
            group = {item["category_id"]: item["category"] for item in inventory}
            for category_id, name in sorted(group.items(), key=lambda entry: entry[0] or entry[1]):
                resolve_category(db, current, category_id, name)
            locked = db.execute(
                "SELECT * FROM equipment WHERE org_id=%s AND id=ANY(%s) ORDER BY id FOR UPDATE",
                (current["org_id"], ids),
            ).fetchall()
            if [r["category_id"] for r in locked] != [r["category_id"] for r in inventory]:
                fail(409, "category_changed", "Категория позиции изменилась. Выберите оборудование заново.")
            inventory = locked
            active = db.execute(
                "SELECT 1 FROM rental_items WHERE equipment_id=ANY(%s) AND status IN ('issue_draft','issued','return_draft')",
                (ids,),
            ).fetchone()
            if active or any(row["condition"] != "available" for row in inventory):
                fail(409, "equipment_busy", "Одна из единиц уже зарезервирована или недоступна.")
            rental_id = uid()
            db.execute(
                "INSERT INTO rentals(id,org_id,location_id,external_ref,customer_ref,expected_return_at) VALUES (%s,%s,%s,%s,%s,%s)",
                (rental_id, current["org_id"], location, text(body.get("external_ref", ""), "Договор"),
                 text(body.get("customer_ref", ""), "Клиент"), due),
            )
            for equipment in inventory:
                item_id = uid()
                try:
                    db.execute("INSERT INTO rental_items(id,rental_id,equipment_id,status) VALUES (%s,%s,%s,'issue_draft')",
                               (item_id, rental_id, equipment["id"]))
                except UniqueViolation:
                    fail(409, "equipment_busy", "Одна из единиц уже зарезервирована.")
                insert_draft(db, current, {**equipment, "id": item_id}, "issue")
            audit(db, current, "rental.created", rental_id, location, {"equipment_ids": ids})
            return rental_record(db, current, rental_id)

        return idem(db, request, current, "rentals.create", body, create)


@router.post("/rentals/{rental_id}/items/{item_id}/inspections")
def begin_inspection(request: Request, rental_id: str, item_id: str, body: dict):
    kind = body.get("kind")
    if kind not in ("return", "issue"):
        fail(422, "validation", "Укажите тип осмотра.")
    with connect() as db:
        current = actor(db, request)
        rental = rental_record(db, current, rental_id)
        if rental["kind"] != "rental":
            fail(409, "invalid_status", "Для этой операции нужен черновик возврата заказа.")

        def create():
            item = db.execute(
                "SELECT * FROM rental_items WHERE id=%s AND rental_id=%s FOR UPDATE", (item_id, rental_id),
            ).fetchone()
            if not item:
                fail(404, "not_found", "Позиция не найдена.")
            draft = db.execute(
                "SELECT id FROM inspections WHERE item_id=%s AND kind=%s AND status='draft'", (item_id, kind),
            ).fetchone()
            if draft:
                return draft
            if kind != "return" or item["status"] != "issued":
                fail(409, "invalid_status", "Для этой позиции сейчас нельзя начать осмотр.")
            before = db.execute(
                """SELECT id,template_id,kit FROM inspections WHERE item_id=%s AND kind='issue' AND status='confirmed'
                   ORDER BY version DESC LIMIT 1""", (item_id,),
            ).fetchone()
            if not before:
                fail(409, "missing_issue", "Подтверждённая выдача не найдена.")
            inspection = insert_draft(db, current, item, kind, before)
            db.execute("UPDATE rental_items SET status='return_draft' WHERE id=%s", (item_id,))
            audit(db, current, "inspection.return_started", inspection, rental["location_id"])
            return {"id": inspection}

        return idem(db, request, current, f"inspection.start:{item_id}", body, create)


@router.get("/workspace")
def workspace(request: Request, location: str = ""):
    with connect() as db:
        current = actor(db, request)
        location_rows = locations(db, current)
        if location:
            require_location(current, location)
        rentals = rental_list(db, current, location)
        counts = db.execute(
            """SELECT COUNT(*) AS total,
               COUNT(*) FILTER(WHERE e.condition='available' AND ri.id IS NULL) AS available,
               COUNT(*) FILTER(WHERE ri.status IN ('issued','return_draft')) AS rented,
               COUNT(*) FILTER(WHERE ri.status='issue_draft') AS reserved,
               COUNT(*) FILTER(WHERE ri.id IS NULL AND e.condition<>'available') AS restricted
               FROM equipment e LEFT JOIN rental_items ri ON ri.equipment_id=e.id
                  AND ri.status IN ('issued','return_draft','issue_draft')
               WHERE e.org_id=%s AND (%s OR e.location_id=ANY(%s)) AND (%s='' OR e.location_id=%s)""",
            (current["org_id"], current["role"] == "owner", current["location_ids"], location, location),
        ).fetchone()
        draft_count = db.execute(
            """SELECT COUNT(*) AS drafts FROM inspections i JOIN rental_items ri ON ri.id=i.item_id
               JOIN rentals r ON r.id=ri.rental_id WHERE i.status='draft' AND r.org_id=%s
               AND (%s OR r.location_id=ANY(%s)) AND (%s='' OR r.location_id=%s)""",
            (current["org_id"], current["role"] == "owner", current["location_ids"], location, location),
        ).fetchone()
        return {
            "profile": {key: current[key] for key in ("user_id", "name", "email", "org_name", "role", "org_id")},
            "locations": location_rows, "equipment": equipment_list(db, current, location),
            "rentals": rentals, "templates": templates(db, current), "categories": category_list(db, current),
            "counts": {**counts, **draft_count},
        }


@router.get("/members")
def list_members(request: Request):
    with connect() as db:
        current = actor(db, request)
        from ..core.security import require_role
        require_role(current, "owner")
        return db.execute(
            """SELECT u.id,u.name,u.email,m.role,m.active,m.location_ids FROM memberships m
               JOIN users u ON u.id=m.user_id WHERE m.org_id=%s ORDER BY u.name""", (current["org_id"],),
        ).fetchall()


@router.get("/audit-events")
def audit_events(request: Request, location: str = "", offset: int = 0):
    with connect() as db:
        current = actor(db, request)
        from ..core.security import require_role
        require_role(current, "owner", "manager")
        return db.execute(
            """SELECT a.id,a.action,a.entity_id,a.detail,a.created_at,u.name AS actor_name,l.name AS location_name
               FROM audit_events a JOIN users u ON u.id=a.actor_id LEFT JOIN locations l ON l.id=a.location_id
               WHERE a.org_id=%s AND (%s OR a.location_id=ANY(%s)) AND (%s='' OR a.location_id=%s)
               ORDER BY a.created_at DESC,a.id DESC LIMIT 100 OFFSET %s""",
            (current["org_id"], current["role"] == "owner", current["location_ids"], location, location, max(offset, 0)),
        ).fetchall()


@router.get("/operations")
def operations(request: Request, location: str = "", q: str = "", kind: str = "", offset: int = 0):
    with connect() as db:
        current = actor(db, request)
        return db.execute(
            """SELECT i.id,i.kind,i.version,i.confirmed_at,e.name,e.inventory_no,r.customer_ref,r.external_ref,
                      l.name AS location_name,d.state AS document_state,u.name AS operator
               FROM inspections i JOIN rental_items ri ON ri.id=i.item_id JOIN rentals r ON r.id=ri.rental_id
               JOIN equipment e ON e.id=ri.equipment_id JOIN locations l ON l.id=r.location_id
               JOIN users u ON u.id=i.operator_id LEFT JOIN documents d ON d.inspection_id=i.id
               WHERE r.org_id=%s AND i.status='confirmed' AND (%s OR r.location_id=ANY(%s))
                 AND (%s='' OR r.location_id=%s) AND (%s='' OR i.kind=%s)
                 AND (%s='' OR concat_ws(' ',e.name,e.sku,e.inventory_no,r.external_ref,r.customer_ref) ILIKE %s)
               ORDER BY i.confirmed_at DESC,i.id DESC LIMIT 100 OFFSET %s""",
            (current["org_id"], current["role"] == "owner", current["location_ids"], location, location,
             kind, kind, q, f"%{q}%", max(offset, 0)),
        ).fetchall()

from fastapi import APIRouter, Request, Response

from ..core import storage
from ..core.database import audit, connect, uid
from ..core.http import fail, idem, text
from ..core.security import actor, require_location, require_role
from .inspections import validated_photo

router = APIRouter()
PATH = "/equipment/{equipment_id}/defects"
PUBLIC_FIELDS = """id,inspection_id,description,angle,status,detected_at,repair_started_at,repaired_at,
                   cardinality(photo_keys) AS photo_count"""
TRANSITIONS = {"open": ("in_repair", "repaired"), "in_repair": ("repaired",), "repaired": ()}


def defect_equipment(db, current, equipment_id):
    row = db.execute("SELECT id,location_id FROM equipment WHERE id=%s AND org_id=%s",
                     (equipment_id, current["org_id"])).fetchone()
    if not row:
        fail(404, "not_found", "Оборудование не найдено.")
    require_location(current, row["location_id"])
    return row


@router.get(PATH)
def defect_history(request: Request, equipment_id: str, offset: int = 0):
    with connect() as db:
        defect_equipment(db, actor(db, request), equipment_id)
        return db.execute(
            "SELECT " + PUBLIC_FIELDS + """ FROM equipment_defects WHERE equipment_id=%s
            ORDER BY detected_at DESC,id LIMIT 50 OFFSET %s""", (equipment_id, max(offset, 0)),
        ).fetchall()


@router.post(PATH)
def add_defect(request: Request, equipment_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        equipment = defect_equipment(db, current, equipment_id)
        description = text(body.get("description"), "Описание повреждения", 2000, True)
        angle = text(body.get("angle", ""), "Место повреждения", 200)
        photos = body.get("photos", [])
        if not isinstance(photos, list) or len(photos) > 5:
            fail(422, "validation", "Добавьте до пяти фотографий.")

        def create():
            images = [validated_photo(value) for value in photos]
            defect_id = uid()
            keys = []
            for index, (data, mime) in enumerate(images):
                key = f"{current['org_id']}/defects/{defect_id}/{index}"
                storage.put(db, key, data, mime)
                keys.append(key)
            row = db.execute(
                """INSERT INTO equipment_defects(id,equipment_id,description,angle,photo_keys)
                   VALUES (%s,%s,%s,%s,%s) RETURNING """ + PUBLIC_FIELDS,
                (defect_id, equipment_id, description, angle, keys),
            ).fetchone()
            audit(db, current, "defect.recorded", defect_id, equipment["location_id"])
            return row

        return idem(db, request, current, f"equipment.defect:{equipment_id}", body, create)


@router.patch(PATH + "/{defect_id}")
def change_repair(request: Request, equipment_id: str, defect_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner", "manager")
        equipment = defect_equipment(db, current, equipment_id)
        row = db.execute(
            "SELECT " + PUBLIC_FIELDS + " FROM equipment_defects WHERE equipment_id=%s AND id=%s FOR UPDATE",
            (equipment_id, defect_id),
        ).fetchone()
        if not row:
            fail(404, "not_found", "Повреждение не найдено.")
        target = body.get("status")
        if target == row["status"]:
            return row
        if target not in TRANSITIONS[row["status"]]:
            fail(409, "repair_status", "Этот переход статуса ремонта недоступен.")
        updated = db.execute(
            """UPDATE equipment_defects SET status=%s,
                   repair_started_at=CASE WHEN %s='in_repair' THEN now() ELSE repair_started_at END,
                   repaired_at=CASE WHEN %s='repaired' THEN now() ELSE repaired_at END
               WHERE id=%s RETURNING """ + PUBLIC_FIELDS, (target, target, target, defect_id),
        ).fetchone()
        audit(db, current, "defect.repair_changed", defect_id, equipment["location_id"], {"status": target})
        return updated


@router.get(PATH + "/{defect_id}/photos/{index}")
def defect_photo(request: Request, equipment_id: str, defect_id: str, index: int):
    with connect() as db:
        defect_equipment(db, actor(db, request), equipment_id)
        row = db.execute("SELECT photo_keys FROM equipment_defects WHERE equipment_id=%s AND id=%s",
                         (equipment_id, defect_id)).fetchone()
        if not row or not 0 <= index < len(row["photo_keys"]):
            fail(404, "not_found", "Фото не найдено.")
        return Response(storage.get(db, row["photo_keys"][index]), media_type="image/jpeg",
                        headers={"Cache-Control": "private, no-store"})

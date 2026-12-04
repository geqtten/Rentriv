import base64
import binascii
from datetime import datetime
from io import BytesIO

from fastapi import APIRouter, Request, Response
from PIL import Image, ImageOps, UnidentifiedImageError
from psycopg.types.json import Jsonb

from ..core import storage
from ..core.database import audit, connect, uid
from ..core.http import digest, fail, fingerprint, idem, text
from ..core.security import actor, require_location, require_role

router = APIRouter()
MAX_PHOTO = 8 * 1024 * 1024
MAX_NOTES = 65536
DEFECT_ANGLES = {f"Дефект {n}" for n in range(1, 7)}

RECORD = """SELECT i.*,ri.status AS item_status,ri.quantity,ri.equipment_id,r.id AS rental_id,r.org_id,
    r.location_id,r.external_ref,r.customer_ref,l.name AS location_name,l.timezone,o.name AS organization,
    e.name AS equipment_name,e.inventory_no,e.serial_no,e.model,e.sku,u.name AS operator,
    t.angles,t.checklist AS checklist_schema,t.version AS template_version,d.state AS document_state
    FROM inspections i JOIN rental_items ri ON ri.id=i.item_id JOIN rentals r ON r.id=ri.rental_id
    JOIN locations l ON l.id=r.location_id JOIN organizations o ON o.id=r.org_id JOIN equipment e ON e.id=ri.equipment_id
    JOIN templates t ON t.id=i.template_id JOIN users u ON u.id=i.operator_id
    LEFT JOIN documents d ON d.inspection_id=i.id"""


def record(db, current, inspection_id, lock=False):
    row = db.execute(RECORD + " WHERE i.id=%s AND r.org_id=%s" + (" FOR UPDATE OF i" if lock else ""),
                     (inspection_id, current["org_id"])).fetchone()
    if not row:
        fail(404, "not_found", "Осмотр не найден.")
    require_location(current, row["location_id"])
    return row


def photo_list(db, inspection_id):
    return db.execute(
        """SELECT id,angle,object_key,sha256,mime,size,source,captured_at,received_at FROM photos
           WHERE inspection_id=%s ORDER BY angle""", (inspection_id,),
    ).fetchall()


def pair_inputs(db, inspection):
    previous = {p["angle"]: p for p in photo_list(db, inspection["before_id"])}
    return [
        {"angle": p["angle"], "before_id": previous[p["angle"]]["id"], "after_id": p["id"]}
        for p in photo_list(db, inspection["id"]) if p["angle"] in previous
    ]


def current_job(db, inspection):
    return db.execute(
        """SELECT id,state,model,prompt_version,attempts,started_at,finished_at,error,
                  jsonb_array_length(pairs) AS pair_count FROM ai_jobs
           WHERE inspection_id=%s AND input_hash=%s""",
        (inspection["id"], fingerprint(pair_inputs(db, inspection))),
    ).fetchone()


def findings(db, job_id):
    return db.execute(
        """SELECT id,angle,status,description,location,review_status,comment,before_id,after_id,reviewed_at,notes_entry
           FROM ai_findings WHERE job_id=%s ORDER BY angle""", (job_id,),
    ).fetchall()



def notes_contain_entry(notes, entry):
    return f"\n\n{entry}\n\n" in f"\n\n{notes}\n\n"


def remove_notes_entry(notes, entry):
    if not entry or not notes_contain_entry(notes, entry):
        return notes
    return f"\n\n{notes}\n\n".replace(f"\n\n{entry}\n\n", "\n\n", 1).strip()

def detail(db, row):
    def public_photos(inspection_id):
        return [{key: value for key, value in photo.items() if key != "object_key"}
                for photo in photo_list(db, inspection_id)]

    result = {key: value for key, value in row.items() if key != "report"}
    result["photos"] = public_photos(row["id"])
    if row["document_state"] == "ready":
        review = db.execute(
            "SELECT decision,remarks,responded_at FROM customer_document_reviews WHERE inspection_id=%s",
            (row["id"],),
        ).fetchone()
        if review is None:
            review = db.execute(
                """SELECT 'pending' AS decision FROM document_links dl
                   JOIN memberships m ON m.org_id=%s AND m.user_id=dl.creator_id
                   WHERE dl.inspection_id=%s AND dl.allows_review AND dl.revoked_at IS NULL
                   AND dl.expires_at>now() AND m.active AND (m.role='owner' OR %s=ANY(m.location_ids))
                   LIMIT 1""",
                (row["org_id"], row["id"], row["location_id"]),
            ).fetchone()
        result["customer_review"] = review
    if row["kind"] == "return":
        result["before_photos"] = public_photos(row["before_id"])
        result["before_kit"] = db.execute("SELECT kit FROM inspections WHERE id=%s", (row["before_id"],)).fetchone()["kit"]
        job = current_job(db, row) if not row["report"] else None
        result["ai"] = {**job, "findings": findings(db, job["id"])} if job else None
        if row["report"]:
            result["accepted_findings"] = row["report"]["accepted_findings"]
    return result


@router.get("/inspections/{inspection_id}")
def get_inspection(request: Request, inspection_id: str):
    with connect() as db:
        return detail(db, record(db, actor(db, request), inspection_id))


def editable(row, revision):
    if row["status"] != "draft":
        fail(409, "locked_inspection", "Этот осмотр уже завершён.")
    if type(revision) is not int or revision != row["revision"]:
        fail(409, "version_conflict", "Осмотр изменился на другом устройстве. Ваш черновик сохранён локально.")


@router.patch("/inspections/{inspection_id}")
def update_inspection(request: Request, inspection_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        row = record(db, current, inspection_id, lock=True)

        def save():
            editable(row, body.get("revision"))
            checks, kit = body.get("checklist", row["checklist"]), body.get("kit", row["kit"])
            if not isinstance(checks, dict) or set(checks) - set(row["checklist_schema"]) or any(
                choice not in ("yes", "no", "na") for choice in checks.values()
            ):
                fail(422, "validation", "Проверьте ответы чек-листа.")
            if not isinstance(kit, dict) or set(kit) != set(row["kit"]) or any(
                value is not None and type(value) is not bool for value in kit.values()
            ):
                fail(422, "validation", "Проверьте комплектность.")
            notes = text(body.get("notes", row["notes"]), "Замечания", MAX_NOTES)
            condition = body.get("condition", row["condition"])
            if condition not in ("available", "review", "unavailable") or (condition != "available" and row["kind"] != "return"):
                fail(422, "validation", "Проверьте состояние оборудования.")
            if condition != row["condition"] and condition != "available":
                require_role(current, "owner", "manager")
            db.execute(
                """UPDATE inspections SET checklist=%s,kit=%s,notes=%s,condition=%s,revision=revision+1
                   WHERE id=%s""", (Jsonb(checks), Jsonb(kit), notes, condition, inspection_id),
            )
            audit(db, current, "inspection.updated", inspection_id, row["location_id"],
                  {"revision": row["revision"] + 1})
            return detail(db, record(db, current, inspection_id))

        return idem(db, request, current, f"inspection.save:{inspection_id}", body, save)


def validated_photo(value):
    if not isinstance(value, str) or len(value) > (MAX_PHOTO * 4 // 3) + 4:
        fail(422, "photo_size", "Максимальный размер фотографии — 8 МБ.")
    try:
        data = base64.b64decode(value, validate=True)
        if len(data) > MAX_PHOTO:
            fail(422, "photo_size", "Максимальный размер фотографии — 8 МБ.")
        with Image.open(BytesIO(data), formats=("JPEG", "PNG", "WEBP")) as img:
            if img.width * img.height > 32000000 or getattr(img, "is_animated", False):
                fail(422, "photo_format", "Загрузите JPEG, PNG или WebP до 32 мегапикселей.")
            normalized = ImageOps.exif_transpose(img).convert("RGB")
            normalized.info.clear()
            output = BytesIO()
            normalized.save(output, format="JPEG", quality=94, subsampling=0)
            if output.tell() > MAX_PHOTO:
                # Large, high-entropy images may grow when re-encoded.
                output = BytesIO()
                normalized.save(output, format="JPEG", quality=88)
            if output.tell() > MAX_PHOTO:
                fail(422, "photo_size", "Максимальный размер фотографии — 8 МБ.")
    except (binascii.Error, UnidentifiedImageError, OSError, Image.DecompressionBombError, ValueError):
        fail(422, "photo_invalid", "Не удалось прочитать фотографию.")
    return output.getvalue(), "image/jpeg"


@router.post("/inspections/{inspection_id}/photos")
def upload_photo(request: Request, inspection_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        row = record(db, current, inspection_id, lock=True)
        angle = text(body.get("angle"), "Ракурс", 100, True)
        if angle not in row["angles"] and angle not in DEFECT_ANGLES:
            fail(422, "photo_angle", "Ракурс не входит в шаблон осмотра.")
        data, mime = validated_photo(body.get("data"))
        sha = digest(data)
        captured_at = body.get("captured_at")
        if captured_at:
            try:
                captured_at = datetime.fromisoformat(captured_at.replace("Z", "+00:00"))
                if not captured_at.tzinfo:
                    raise ValueError()
            except (TypeError, ValueError, AttributeError):
                fail(422, "photo_date", "Не удалось прочитать дату съёмки.")
        source = body.get("source", "gallery")
        if source not in ("camera", "gallery"):
            fail(422, "photo_source", "Неизвестный источник снимка.")

        def save():
            editable(row, body.get("revision"))
            existing = db.execute("SELECT id,sha256 FROM photos WHERE inspection_id=%s AND angle=%s",
                                  (inspection_id, angle)).fetchone()
            if existing and existing["sha256"] == sha:
                return {"id": existing["id"], "revision": row["revision"]}
            photo_id = uid()
            key = f"{current['org_id']}/photos/{inspection_id}/{photo_id}"
            storage.put(db, key, data, mime)
            db.execute(
                """INSERT INTO photos(id,inspection_id,angle,object_key,sha256,mime,size,source,captured_at)
                   VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s)
                   ON CONFLICT(inspection_id,angle) DO UPDATE SET id=excluded.id,object_key=excluded.object_key,
                   sha256=excluded.sha256,mime=excluded.mime,size=excluded.size,source=excluded.source,
                   captured_at=excluded.captured_at,received_at=now()""",
                (photo_id, inspection_id, angle, key, sha, mime, len(data), source, captured_at),
            )
            notes = row["notes"]
            if existing and row["kind"] == "return":
                entries = db.execute(
                    """SELECT f.notes_entry FROM ai_findings f JOIN ai_jobs j ON j.id=f.job_id
                       WHERE j.inspection_id=%s AND f.after_id=%s AND f.review_status='accepted'
                         AND f.notes_entry IS NOT NULL""",
                    (inspection_id, existing["id"]),
                ).fetchall()
                if row["previous_id"]:
                    previous = db.execute(
                        "SELECT report FROM inspections WHERE id=%s", (row["previous_id"],),
                    ).fetchone()["report"]
                    entries += [finding for finding in previous["accepted_findings"] if finding["angle"] == angle]
                for entry in entries:
                    notes = remove_notes_entry(notes, entry.get("notes_entry"))
            db.execute("UPDATE inspections SET notes=%s,revision=revision+1 WHERE id=%s", (notes, inspection_id))
            audit(db, current, "photo.saved", photo_id, row["location_id"], {"angle": angle, "inspection_id": inspection_id})
            result = {"id": photo_id, "revision": row["revision"] + 1}
            if notes != row["notes"]:
                result["notes"] = notes
            return result

        return idem(db, request, current, f"photo.save:{inspection_id}", {
            "angle": angle, "sha": sha, "revision": body.get("revision"), "source": source, "captured_at": captured_at,
        }, save)


@router.get("/photos/{photo_id}")
def photo(request: Request, photo_id: str):
    with connect() as db:
        current = actor(db, request)
        row = db.execute(
            """SELECT p.object_key,p.mime,r.location_id FROM photos p JOIN inspections i ON i.id=p.inspection_id
               JOIN rental_items ri ON ri.id=i.item_id JOIN rentals r ON r.id=ri.rental_id
               WHERE p.id=%s AND r.org_id=%s AND i.status<>'cancelled'""", (photo_id, current["org_id"]),
        ).fetchone()
        if not row:
            fail(404, "not_found", "Фото не найдено.")
        require_location(current, row["location_id"])
        return Response(storage.get(db, row["object_key"]), media_type=row["mime"],
                        headers={"Cache-Control": "private, no-store", "X-Content-Type-Options": "nosniff"})


def validation(row, shots):
    missing = [angle for angle in row["angles"] if angle not in {shot["angle"] for shot in shots}]
    if missing:
        fail(422, "required_photos", "Добавьте обязательные фото. Не хватает: " + ", ".join(missing) + ".")
    if set(row["checklist_schema"]) != set(row["checklist"]):
        fail(422, "required_checklist", "Ответьте на все пункты чек-листа.")
    if None in row["kit"].values():
        fail(422, "required_kit", "Укажите наличие всех комплектующих.")


def register_report_defects(db, row, photos, findings):
    shots = {photo["angle"]: photo for photo in photos}
    for finding in findings:
        shot = shots.get(finding["angle"])
        db.execute(
            """INSERT INTO equipment_defects(
                   id,equipment_id,inspection_id,finding_id,description,angle,photo_keys)
               VALUES (%s,%s,%s,%s,%s,%s,%s) ON CONFLICT (finding_id) DO NOTHING""",
            (finding["id"], row["equipment_id"], row["id"], finding["id"],
             " — ".join(filter(None, (finding["description"], finding["comment"]))),
             finding["angle"], [shot["object_key"]] if shot else []),
        )
    ai_angles = {finding["angle"] for finding in findings}
    for angle in (shots.keys() & DEFECT_ANGLES) - ai_angles:
        shot = shots[angle]
        defect_id = f"photo-{row['item_id']}-{row['kind']}-{angle[-1]}-{shot['sha256']}"
        db.execute(
            """INSERT INTO equipment_defects(id,equipment_id,inspection_id,description,angle,photo_keys)
               VALUES (%s,%s,%s,%s,%s,%s) ON CONFLICT (id) DO NOTHING""",
            (defect_id, row["equipment_id"], row["id"],
             row["notes"][:2000] or "Повреждение отмечено в осмотре.", angle, [shot["object_key"]]),
        )


@router.post("/inspections/{inspection_id}/confirm")
def confirm(request: Request, inspection_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        row = record(db, current, inspection_id)
        item = db.execute("SELECT status FROM rental_items WHERE id=%s FOR UPDATE", (row["item_id"],)).fetchone()
        row = record(db, current, inspection_id, lock=True)

        def save():
            if row["status"] == "confirmed":
                return detail(db, row)
            editable(row, body.get("revision"))
            photos = photo_list(db, inspection_id)
            validation(row, photos)
            correction = row["previous_id"] is not None
            expected = {"issue": "issue_draft", "return": "return_draft", "order_return": "order_return_draft"}[row["kind"]]
            if not correction and item["status"] != expected:
                fail(409, "invalid_status", "Статус аренды изменился.")
            job = current_job(db, row) if row["kind"] == "return" else None
            accepted = [item for item in findings(db, job["id"]) if item["review_status"] == "accepted"] if job else []
            if correction and row["kind"] == "return" and not job:
                previous = db.execute("SELECT report FROM inspections WHERE id=%s", (row["previous_id"],)).fetchone()["report"]
                original = {p["angle"]: p["sha256"] for p in previous["photos"]}
                unchanged = {p["angle"] for p in photos if original.get(p["angle"]) == p["sha256"]}
                accepted = [entry for entry in previous["accepted_findings"] if entry["angle"] in unchanged]
            from ..core.http import json_value
            report = json_value({
                "equipment_name": row["equipment_name"], "inventory_no": row["inventory_no"], "serial_no": row["serial_no"],
                "model": row["model"], "organization": row["organization"], "location_name": row["location_name"],
                "timezone": row["timezone"], "external_ref": row["external_ref"], "photos": photos,
                "sku": row["sku"], "quantity": row["quantity"],
                "before_photos": photo_list(db, row["before_id"]), "accepted_findings": accepted,
            })
            db.execute(
                """UPDATE inspections SET status='confirmed',confirmed_at=now(),operator_id=%s,
                   revision=revision+1,report=%s WHERE id=%s""",
                (current["user_id"], Jsonb(report), inspection_id),
            )
            register_report_defects(db, row, photos, accepted)
            if not correction:
                if row["kind"] == "issue":
                    db.execute("UPDATE rental_items SET status='issued',issued_at=now() WHERE id=%s", (row["item_id"],))
                else:
                    db.execute("UPDATE rental_items SET status='returned',returned_at=now() WHERE id=%s", (row["item_id"],))
                    if row["kind"] == "return":
                        db.execute("UPDATE equipment SET condition=%s WHERE id=%s", (row["condition"], row["equipment_id"]))
            db.execute("INSERT INTO documents(inspection_id) VALUES (%s)", (inspection_id,))
            audit(db, current, "inspection.corrected" if correction else "inspection.confirmed",
                  inspection_id, row["location_id"], {"kind": row["kind"], "version": row["version"], "reason": row["reason"]})
            return detail(db, record(db, current, inspection_id))

        return idem(db, request, current, f"inspection.confirm:{inspection_id}", body, save)


@router.post("/inspections/{inspection_id}/cancel")
def cancel(request: Request, inspection_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        row = record(db, current, inspection_id)
        db.execute("SELECT id FROM rental_items WHERE id=%s FOR UPDATE", (row["item_id"],))
        row = record(db, current, inspection_id, lock=True)
        if row["status"] == "cancelled":
            return {"id": inspection_id}
        editable(row, body.get("revision"))
        db.execute("UPDATE inspections SET status='cancelled',revision=revision+1 WHERE id=%s", (inspection_id,))
        if not row["previous_id"]:
            state = "issued" if row["kind"] == "return" else "cancelled"
            db.execute("UPDATE rental_items SET status=%s WHERE id=%s", (state, row["item_id"]))
        audit(db, current, "inspection.cancelled", inspection_id, row["location_id"])
        return {"id": inspection_id}


@router.post("/inspections/{inspection_id}/corrections")
def correct(request: Request, inspection_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner", "manager")
        row = record(db, current, inspection_id)
        db.execute("SELECT id FROM rental_items WHERE id=%s FOR UPDATE", (row["item_id"],))
        reason = text(body.get("reason"), "Причина исправления", 1000, True)

        def create():
            latest = db.execute(
                """SELECT id,status FROM inspections WHERE item_id=%s AND kind=%s AND status<>'cancelled'
                   ORDER BY version DESC LIMIT 1""", (row["item_id"], row["kind"]),
            ).fetchone()
            if row["status"] != "confirmed" or not latest or latest["id"] != inspection_id:
                fail(409, "correction_conflict", "Исправлять можно только последнюю подтверждённую версию без черновика.")
            new_id = uid()
            db.execute(
                """INSERT INTO inspections(id,item_id,kind,status,version,template_id,before_id,previous_id,reason,
                   operator_id,checklist,kit,notes,condition)
                   SELECT %s,item_id,kind,'draft',version+1,template_id,before_id,id,%s,%s,checklist,kit,notes,condition
                   FROM inspections WHERE id=%s""", (new_id, reason, current["user_id"], inspection_id),
            )
            for photo in photo_list(db, inspection_id):
                db.execute(
                    """INSERT INTO photos(id,inspection_id,angle,object_key,sha256,mime,size,source,captured_at,received_at)
                       VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                    (uid(), new_id, photo["angle"], photo["object_key"], photo["sha256"], photo["mime"], photo["size"],
                     photo["source"], photo["captured_at"], photo["received_at"]),
                )
            audit(db, current, "correction.started", new_id, row["location_id"], {"previous_id": inspection_id})
            return {"id": new_id}

        return idem(db, request, current, f"inspection.correct:{inspection_id}", body, create)

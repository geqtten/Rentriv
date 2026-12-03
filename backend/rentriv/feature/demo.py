import os
from uuid import uuid4
from pathlib import Path

from fastapi import APIRouter, Request
from psycopg.types.json import Jsonb

from ..core.database import audit, connect, uid
from ..core.http import fail, digest
from ..core import storage
from ..core.security import token
from .rentals import insert_draft
from .categories import ensure_category
from .session import limit, session_response

router = APIRouter()


@router.get("/demo")
def demo_available():
    return {"enabled": os.environ.get("ENABLE_DEMO") == "1"}


@router.post("/demo")
def demo(request: Request, body: dict):
    if not demo_available()["enabled"]:
        fail(404, "demo_disabled", "Демонстрационный режим выключен.")
    limit(request, "demo", 25)
    role = "operator" if body.get("entry_role") == "employee" else "owner"
    user, org, location, second = [uid() for _ in range(4)]
    current = {"user_id": user, "org_id": org}
    with connect() as db:
        db.execute("INSERT INTO users VALUES (%s,%s,%s,%s)", (user, f"{uuid4().hex}@demo.invalid", "Александр Смирнов", "0" * 32 + "$" + "0" * 64))
        db.execute("INSERT INTO organizations(id,name) VALUES (%s,%s)", (org, "ТехноПрокат"))
        db.execute("INSERT INTO locations VALUES (%s,%s,'Москва · Центральная','Europe/Moscow'),(%s,%s,'Склад Север','Europe/Moscow')", (location, org, second, org))
        db.execute("INSERT INTO memberships(org_id,user_id,role,location_ids) VALUES (%s,%s,%s,%s)", (org, user, role, [location]))
        categories = {}
        for category, angles, checks, kit in (
            ("Электроинструмент", ["Общий вид", "Шильдик"], ["Корпус без трещин", "Кабель и вилка целы"], ["Кейс", "Оснастка"]),
            ("Строительная техника", ["Общий вид", "Панель управления"], ["Корпус без повреждений", "Органы управления целы"], ["Ключ", "Инструкция"]),
            ("Измерительные приборы", ["Общий вид", "Шильдик"], ["Дисплей и корпус целы"], ["Кейс", "Батареи"]),
        ):
            info = ensure_category(db, org, category)
            categories[category] = info["id"]
            db.execute(
                """INSERT INTO templates(id,org_id,category,version,angles,checklist,kit,category_id)
                   VALUES (%s,%s,%s,1,%s,%s,%s,%s)""", (uid(), org, category, angles, checks, kit, info["id"]),
            )
        inventory = (
            ("Makita DHR242", "Электроинструмент", "Makita DHR242", "EQ-001", location, "available"),
            ("Fubag BS 5500", "Строительная техника", "Fubag BS 5500", "EQ-002", location, "available"),
            ("ADA CUBE 3D", "Измерительные приборы", "ADA CUBE 3D", "EQ-003", location, "available"),
            ("Makita DHR242 № 2", "Электроинструмент", "Makita DHR242", "EQ-004", location, "available"),
            ("Шлифмашина DeWalt", "Электроинструмент", "DeWalt DWE4257", "ИНВ-005", location, "review"),
            ("Отбойный молоток Hilti", "Электроинструмент", "Hilti TE 1000", "ИНВ-006", second, "available"),
            ("Пылесос Kärcher", "Строительная техника", "Kärcher NT 30/1", "ИНВ-007", second, "available"),
            ("Тепловая пушка Ballu", "Строительная техника", "Ballu BHP-P2", "ИНВ-008", location, "available"),
        )
        for index, (name, category, model, number, point, condition) in enumerate(inventory):
            equipment = uid()
            db.execute(
                """INSERT INTO equipment(id,org_id,location_id,name,category,model,inventory_no,serial_no,qr_token,condition,category_id,sku)
                   VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                (equipment, org, point, name, category, model, number, f"SN-2026-{index+1:04}", token(), condition, categories[category], f"ART-{index+1:04}"),
            )
            cover = None
            if index in (0, 3):
                content = (Path(__file__).with_name("demo_assets") / "makita-issue.jpg").read_bytes()
                cover = f"{org}/equipment/{equipment}/{digest(content)}"
                storage.put(db, cover, content, "image/jpeg")
                db.execute("UPDATE equipment SET cover_key=%s,cover_mime='image/jpeg',specifications=%s WHERE id=%s",
                           (cover, "Аккумулятор · 18 В\nЭнергия удара · 2,0 Дж", equipment))
            if index not in (0, 1, 3):
                continue
            rental, item = uid(), uid()
            state = "issue_draft" if index == 3 else "issued"
            db.execute("INSERT INTO rentals(id,org_id,location_id,external_ref,customer_ref,expected_return_at,created_at) "
                       "VALUES (%s,%s,%s,%s,%s,current_date+%s,now()-(%s*interval '1 hour'))",
                       (rental, org, point, f"ПР-{1048-index}", ("Иван Петров", "ООО СтройСервис", "", "Дмитрий Волков")[index], (0 if index == 0 else -2 if index == 1 else 3), index))
            db.execute("INSERT INTO rental_items(id,rental_id,equipment_id,status,issued_at) "
                       "VALUES (%s,%s,%s,%s,CASE WHEN %s='issued' THEN now() END)", (item, rental, equipment, state, state))
            inspection = insert_draft(db, current, {"id": item, "category": category, "category_id": categories[category], "kit": []}, "issue")
            if state == "issued":
                template = db.execute("SELECT checklist,kit FROM templates WHERE org_id=%s AND category=%s", (org, category)).fetchone()
                if cover:
                    db.execute("""INSERT INTO photos(id,inspection_id,angle,object_key,sha256,mime,size,source)
                                  VALUES (%s,%s,'Общий вид',%s,%s,'image/jpeg',%s,'gallery')""",
                               (uid(), inspection, cover, digest(content), len(content)))
                db.execute(
                    """UPDATE inspections SET status='confirmed',confirmed_at=now(),checklist=%s,kit=%s,notes=%s
                       WHERE id=%s""",
                    (Jsonb(dict.fromkeys(template["checklist"], "yes")), Jsonb(dict.fromkeys(template["kit"], True)),
                     "Демонстрационная выдача. Некоторые исходные ракурсы отсутствуют.", inspection),
                )
        audit(db, current, "organization.created", org)
        return {**session_response(db, user), "organization": org}

from fastapi import APIRouter, BackgroundTasks, Request
from psycopg.errors import UniqueViolation

from ..core.database import audit, connect, uid
from ..core.http import digest, fail, text
from ..core.security import (
    PASSWORD_VERSION, actor, email_address, issue_session, new_password, password_hash,
    password_matches, require_role, token, upgrade_password, user,
)

router = APIRouter()
DUMMY = PASSWORD_VERSION + "$e9c418f965de699508dbb067e96fc152$" + "0" * 64


def limit(request, scope, maximum=20):
    address = request.client.host if request.client else "unknown"
    key = digest(f"{scope}:{address}".encode())
    with connect() as db:
        row = db.execute(
            """INSERT INTO login_limits VALUES (%s,1,now()+interval '10 minutes')
               ON CONFLICT(key) DO UPDATE SET
                 attempts=CASE WHEN login_limits.reset_at<now() THEN 1 ELSE login_limits.attempts+1 END,
                 reset_at=CASE WHEN login_limits.reset_at<now() THEN excluded.reset_at ELSE login_limits.reset_at END
               RETURNING attempts""", (key,),
        ).fetchone()
    if row["attempts"] > maximum:
        fail(429, "rate_limit", "Слишком много попыток. Попробуйте через несколько минут.")


def session_response(db, user_id):
    return {**issue_session(db, user_id), "user_id": user_id}


@router.post("/auth/register")
def register(request: Request, body: dict):
    limit(request, "register", 8)
    email = email_address(body.get("email"))
    name = text(body.get("name"), "Имя", required=True)
    organization = text(body.get("organization"), "Организация", required=True)
    password = new_password(body.get("password"))
    user_id, org_id, location = uid(), uid(), uid()
    try:
        with connect() as db:
            db.execute("INSERT INTO users VALUES (%s,%s,%s,%s)", (user_id, email, name, password_hash(password)))
            db.execute("INSERT INTO organizations(id,name) VALUES (%s,%s)", (org_id, organization))
            db.execute("INSERT INTO locations VALUES (%s,%s,%s,'Europe/Moscow')", (location, org_id, "Основная точка"))
            db.execute("INSERT INTO memberships(org_id,user_id,role) VALUES (%s,%s,'owner')", (org_id, user_id))
            audit(db, {"org_id": org_id, "user_id": user_id}, "organization.created", org_id)
            return {**session_response(db, user_id), "organization": org_id}
    except UniqueViolation:
        fail(409, "email_in_use", "Этот адрес уже зарегистрирован.")


@router.post("/auth/login")
def login(request: Request, body: dict):
    limit(request, "login")
    email = email_address(body.get("email"))
    password = text(body.get("password"), "Пароль", required=True)
    with connect() as db:
        record = db.execute(
            "SELECT id,password_hash FROM users WHERE email=%s FOR NO KEY UPDATE", (email,),
        ).fetchone()
        valid = password_matches(password, record["password_hash"] if record else DUMMY)
        if not valid or not record:
            fail(401, "invalid_credentials", "Неверная почта или пароль.")
        entry_role = body.get("entry_role")
        if entry_role not in (None, "owner", "employee"):
            fail(422, "validation", "Выберите роль для входа.")
        memberships = db.execute(
            """SELECT m.org_id,m.user_id,m.role FROM memberships m JOIN organizations o ON o.id=m.org_id
               WHERE m.user_id=%s AND m.active ORDER BY o.name,o.id""", (record["id"],),
        ).fetchall()
        allowed = [m for m in memberships if entry_role is None or (m["role"] == "owner") == (entry_role == "owner")]
        if not allowed:
            fail(403, "role_access", "Для этого аккаунта нет доступа по выбранной роли.")
        upgrade_password(db, record, password)
        for membership in allowed:
            audit(db, membership, "session.login", record["id"])
        return {**session_response(db, record["id"]), "organization": allowed[0]["org_id"]}


@router.post("/auth/refresh")
def refresh(body: dict):
    supplied = text(body.get("refresh"), "Сессия", required=True)
    key = digest(supplied.encode())
    with connect() as db:
        account = db.execute(
            """SELECT u.id FROM users u JOIN sessions s ON s.user_id=u.id
               WHERE s.refresh_hash=%s AND s.refresh_expires_at>now()
               AND EXISTS (SELECT 1 FROM memberships m WHERE m.user_id=u.id AND m.active)
               FOR NO KEY UPDATE OF u""", (key,),
        ).fetchone()
        if not account:
            fail(401, "session_expired", "Сессия истекла. Войдите снова.")
        session = db.execute(
            "DELETE FROM sessions WHERE refresh_hash=%s AND refresh_expires_at>now() RETURNING user_id",
            (key,),
        ).fetchone()
        if not session:
            fail(401, "session_expired", "Сессия истекла. Войдите снова.")
        return session_response(db, session["user_id"])


@router.post("/auth/logout")
def logout(body: dict):
    supplied = text(body.get("refresh"), "Сессия", required=True)
    with connect() as db:
        db.execute("DELETE FROM sessions WHERE refresh_hash=%s", (digest(supplied.encode()),))
    return {"ok": True}


@router.get("/auth/me")
def me(request: Request):
    with connect() as db:
        current = user(db, request)
        current["organizations"] = db.execute(
            """SELECT o.id,o.name,m.role FROM organizations o JOIN memberships m ON m.org_id=o.id
               WHERE m.user_id=%s AND m.active ORDER BY o.name,o.id""", (current["id"],),
        ).fetchall()
        return current


@router.post("/invitations")
def invite(request: Request, body: dict):
    email = email_address(body.get("email"))
    role = body.get("role")
    locations = body.get("location_ids")
    if role not in ("manager", "operator") or not isinstance(locations, list) or not locations or not all(
        isinstance(value, str) for value in locations
    ):
        fail(422, "validation", "Выберите роль и точки сотрудника.")
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner")
        found = db.execute("SELECT id FROM locations WHERE org_id=%s AND id=ANY(%s)", (current["org_id"], locations))
        if {row["id"] for row in found} != set(locations):
            fail(422, "validation", "Выберите точки вашей организации.")
        value = token()
        db.execute(
            """INSERT INTO invitations(token_hash,org_id,email,role,location_ids,expires_at)
               VALUES (%s,%s,%s,%s,%s,now()+interval '48 hours')""",
            (digest(value.encode()), current["org_id"], email, role, locations),
        )
        audit(db, current, "invitation.created", detail={"role": role, "locations": locations})
        return {"token": value}


@router.post("/auth/accept-invitation")
def accept(request: Request, body: dict):
    limit(request, "invitation")
    supplied = text(body.get("token"), "Приглашение", required=True)
    password = text(body.get("password"), "Пароль", required=True)
    with connect() as db:
        record = db.execute(
            """SELECT * FROM invitations WHERE token_hash=%s AND consumed_at IS NULL
               AND expires_at>now() FOR UPDATE""", (digest(supplied.encode()),),
        ).fetchone()
        if not record:
            fail(404, "invitation_expired", "Приглашение истекло или уже использовано.")
        existing = db.execute(
            "SELECT id,password_hash FROM users WHERE email=%s FOR NO KEY UPDATE", (record["email"],),
        ).fetchone()
        current_id = existing["id"] if existing else uid()
        if existing:
            if not password_matches(password, existing["password_hash"]):
                fail(401, "invalid_credentials", "Укажите пароль существующего аккаунта.")
            upgrade_password(db, existing, password)
        else:
            name = text(body.get("name"), "Имя", required=True)
            db.execute(
                "INSERT INTO users VALUES (%s,%s,%s,%s)",
                (current_id, record["email"], name, password_hash(new_password(password))),
            )
        db.execute(
            """INSERT INTO memberships VALUES (%s,%s,%s,%s,true)
               ON CONFLICT(org_id,user_id) DO UPDATE SET active=true,role=excluded.role,
                 location_ids=excluded.location_ids WHERE memberships.role<>'owner'""",
            (record["org_id"], current_id, record["role"], record["location_ids"]),
        )
        db.execute("UPDATE invitations SET consumed_at=now() WHERE token_hash=%s", (record["token_hash"],))
        audit(db, {"org_id": record["org_id"], "user_id": current_id}, "invitation.accepted", current_id)
        return {**session_response(db, current_id), "organization": record["org_id"]}


@router.patch("/members/{member_id}")
def update_membership(request: Request, member_id: str, body: dict):
    with connect() as db:
        current = actor(db, request)
        require_role(current, "owner")
        active = body.get("active")
        if not isinstance(active, bool):
            fail(422, "validation", "Укажите состояние доступа.")
        if not active:
            db.execute(
                """UPDATE invitations i SET consumed_at=now() FROM memberships m JOIN users u ON u.id=m.user_id
                   WHERE m.org_id=%s AND m.user_id=%s AND m.role<>'owner'
                   AND i.org_id=m.org_id AND i.email=u.email AND i.consumed_at IS NULL""",
                (current["org_id"], member_id),
            )
            # Serialize revocation with password-based sign-in and token rotation.
            db.execute(
                """SELECT u.id FROM users u JOIN memberships m ON m.user_id=u.id
                   WHERE m.org_id=%s AND m.user_id=%s AND m.role<>'owner' FOR NO KEY UPDATE OF u""",
                (current["org_id"], member_id),
            )
        row = db.execute(
            """UPDATE memberships SET active=%s WHERE org_id=%s AND user_id=%s AND role<>'owner'
               RETURNING user_id,active""", (active, current["org_id"], member_id),
        ).fetchone()
        if not row:
            fail(404, "not_found", "Сотрудник не найден.")
        if not active:
            db.execute("UPDATE document_links SET revoked_at=now() WHERE creator_id=%s AND inspection_id IN "
                       "(SELECT i.id FROM inspections i JOIN rental_items ri ON ri.id=i.item_id "
                       "JOIN rentals r ON r.id=ri.rental_id WHERE r.org_id=%s)", (member_id, current["org_id"]))
            db.execute("DELETE FROM sessions WHERE user_id=%s AND NOT EXISTS "
                       "(SELECT 1 FROM memberships WHERE user_id=%s AND active)", (member_id, member_id))
        audit(db, current, "membership.access_changed", member_id, detail={"active": active})
        return row


@router.get("/auth/recovery")
def recovery_available():
    import os
    return {"enabled": bool(os.environ.get("SMTP_HOST") and os.environ.get("SMTP_FROM"))}


@router.post("/auth/recovery")
def recover(request: Request, body: dict, background_tasks: BackgroundTasks):
    if not recovery_available()["enabled"]:
        fail(503, "mail_unavailable", "Восстановление по почте ещё не настроено.")
    limit(request, "recovery", 6)
    email = email_address(body.get("email"))
    with connect() as db:
        record = db.execute("SELECT id FROM users WHERE email=%s FOR NO KEY UPDATE", (email,)).fetchone()
        if not record:
            return {"ok": True}
        value = token()
        db.execute("UPDATE password_resets SET consumed_at=now() WHERE user_id=%s AND consumed_at IS NULL", (record["id"],))
        db.execute("INSERT INTO password_resets(token_hash,user_id,expires_at) VALUES (%s,%s,now()+interval '20 minutes')",
                   (digest(value.encode()), record["id"]))
    background_tasks.add_task(send_recovery_email, email, value)
    return {"ok": True}


def send_recovery_email(email, value):
    import logging
    import os
    import smtplib
    import ssl
    from email.message import EmailMessage

    message = EmailMessage()
    message["Subject"], message["To"], message["From"] = "Восстановление пароля Rentriv", email, os.environ["SMTP_FROM"]
    message.set_content(f"Код восстановления Rentriv действует 20 минут.\n\n{value}")
    try:
        with smtplib.SMTP_SSL(
            os.environ["SMTP_HOST"], int(os.environ.get("SMTP_PORT", "465")),
            timeout=8, context=ssl.create_default_context(),
        ) as smtp:
            if os.environ.get("SMTP_USER"):
                smtp.login(os.environ["SMTP_USER"], os.environ.get("SMTP_PASSWORD", ""))
            smtp.send_message(message)
    except (OSError, smtplib.SMTPException) as error:
        logging.getLogger("rentriv").warning("recovery_mail_failed failure=%s", type(error).__name__)


@router.post("/auth/reset-password")
def reset_password(request: Request, body: dict):
    limit(request, "reset", 10)
    supplied = text(body.get("token"), "Код", required=True)
    password = new_password(body.get("password"))
    key = digest(supplied.encode())
    with connect() as db:
        user_row = db.execute(
            "SELECT u.id FROM users u JOIN password_resets p ON p.user_id=u.id WHERE p.token_hash=%s FOR NO KEY UPDATE OF u",
            (key,),
        ).fetchone()
        if not user_row:
            fail(404, "reset_expired", "Код истёк или уже использован.")
        reset = db.execute(
            """UPDATE password_resets SET consumed_at=now() WHERE token_hash=%s AND consumed_at IS NULL
               AND expires_at>now() RETURNING user_id""", (key,),
        ).fetchone()
        if not reset:
            fail(404, "reset_expired", "Код истёк или уже использован.")
        db.execute("UPDATE users SET password_hash=%s WHERE id=%s", (password_hash(password), reset["user_id"]))
        db.execute("DELETE FROM sessions WHERE user_id=%s", (reset["user_id"],))
    return {"ok": True}

import hashlib
import hmac
import re
import secrets
from unicodedata import category

from .http import digest, fail, text

PASSWORD_ROUNDS = 600000
LEGACY_PASSWORD_ROUNDS = 320000
PASSWORD_VERSION = f"pbkdf2_sha256${PASSWORD_ROUNDS}"


def password_hash(password):
    salt = secrets.token_hex(16)
    hashed = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), PASSWORD_ROUNDS).hex()
    return f"{PASSWORD_VERSION}${salt}${hashed}"


def password_matches(password, stored):
    if stored.startswith(PASSWORD_VERSION + "$"):
        salt, expected = stored[len(PASSWORD_VERSION) + 1:].split("$", 1)
        rounds = PASSWORD_ROUNDS
    else:
        salt, expected = stored.split("$", 1)
        rounds = LEGACY_PASSWORD_ROUNDS
    actual = hashlib.pbkdf2_hmac("sha256", password.encode(), salt.encode(), rounds).hex()
    return hmac.compare_digest(actual, expected)


def upgrade_password(db, record, password):
    if not record["password_hash"].startswith(PASSWORD_VERSION + "$"):
        db.execute("UPDATE users SET password_hash=%s WHERE id=%s", (password_hash(password), record["id"]))


def new_password(value):
    value = text(value, "Пароль", 200, True)
    if len(value) < 8 or not any(char.isdecimal() for char in value) or not any(
        category(char).startswith(("P", "S")) for char in value
    ):
        fail(422, "weak_password", "Пароль должен быть не короче 8 символов и содержать цифру и спецсимвол.")
    return value


def email_address(value):
    value = text(value, "Электронная почта", 254, True).lower()
    if not re.fullmatch(r"[^\s@]+@[^\s@]+\.[^\s@]+", value):
        fail(422, "invalid_email", "Укажите электронную почту.")
    return value


def token():
    return secrets.token_urlsafe(32)


def issue_session(db, user_id):
    access, refresh = token(), token()
    db.execute(
        """INSERT INTO sessions VALUES (%s,%s,%s,now()+interval '30 minutes',now()+interval '30 days')""",
        (digest(access.encode()), digest(refresh.encode()), user_id),
    )
    return {"access": access, "refresh": refresh}


def user(db, request):
    auth = request.headers.get("Authorization", "")
    if not auth.startswith("Bearer ") or len(auth) > 200:
        fail(401, "unauthenticated", "Войдите в аккаунт.")
    row = db.execute(
        """SELECT u.id,u.name,u.email FROM sessions s JOIN users u ON u.id=s.user_id
           WHERE s.token_hash=%s AND s.expires_at>now()""",
        (digest(auth[7:].encode()),),
    ).fetchone()
    if not row:
        fail(401, "session_expired", "Сессия истекла. Войдите снова.")
    return row


def actor(db, request):
    current = user(db, request)
    record = db.execute(
        """SELECT m.*,o.name AS org_name,o.timezone FROM memberships m JOIN organizations o ON o.id=m.org_id
           WHERE m.user_id=%s AND m.active AND (%s='' OR m.org_id=%s) ORDER BY o.name,o.id LIMIT 1 FOR SHARE OF m""",
        (current["id"], request.headers.get("X-Organization", ""), request.headers.get("X-Organization", "")),
    ).fetchone()
    if not record:
        fail(403, "organization_access", "Доступ к организации закрыт.")
    return {**record, "name": current["name"], "email": current["email"]}


def location_access(current, location):
    return current["role"] == "owner" or location in current["location_ids"]


def require_location(current, location):
    if not location_access(current, location):
        fail(404, "not_found", "Запись не найдена.")


def require_role(current, *roles):
    if current["role"] not in roles:
        fail(403, "permission", "У вашей роли нет доступа к этой операции.")

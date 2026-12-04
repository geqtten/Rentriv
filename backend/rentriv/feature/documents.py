import os
from io import BytesIO
from pathlib import Path
from xml.sax.saxutils import escape
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Request, Response
from PIL import Image, ImageOps
from reportlab.lib import colors
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.utils import ImageReader
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen.canvas import Canvas
from reportlab.platypus import Paragraph

from ..core import storage
from ..core.database import audit, connect
from ..core.http import digest, fail
from ..core.security import actor, token
from .inspections import record

router = APIRouter()


def document_number(row):
    suffix = {"issue": "I", "return": "R", "order_return": "OR"}[row["kind"]]
    return f"FX-{row['item_id'][:8].upper()}-{suffix}"


def generate_pdf(db, row):
    regular = next((p for p in (
        os.getenv("PDF_FONT"), "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "/System/Library/Fonts/Supplemental/Arial.ttf",
    ) if p and Path(p).is_file()), None)
    if not regular:
        raise RuntimeError("Cyrillic font for act is missing (set PDF_FONT)")
    pdfmetrics.registerFont(TTFont("Rentriv", regular))
    output = BytesIO()
    pdf = Canvas(output, pagesize=(595, 842))
    info = row["report"]
    number = document_number(row)
    title = {"issue": "Акт выдачи", "return": "Акт возврата", "order_return": "Акт возврата заказа"}[row["kind"]]
    pdf.setTitle(f"{title} {number}")
    pdf.setAuthor(row["operator"])
    navy, muted, line = [colors.HexColor(c) for c in ("#102735", "#48616e", "#dce7ea")]
    y = 0

    def page(first=False):
        nonlocal y
        pdf.setFillColor(navy)
        pdf.rect(0, 770, 595, 72, fill=1, stroke=0)
        pdf.setFillColor(colors.HexColor("#80dfc5"))
        pdf.setFont("Rentriv", 13)
        pdf.drawString(42, 807, "RENTRIV")
        pdf.setFillColor(colors.white)
        pdf.drawRightString(553, 807, f"{number}  /  ВЕРСИЯ {row['version']}")
        pdf.setFillColor(muted)
        pdf.setFont("Rentriv", 9)
        pdf.drawRightString(553, 28, f"Страница {pdf.getPageNumber()}")
        y = 736 if first else 737

    def room(height):
        if y - height < 55:
            pdf.showPage()
            page()

    def paragraph(value, size=11, color=navy, gap=8):
        nonlocal y
        style = ParagraphStyle("act", fontName="Rentriv", fontSize=size, leading=size * 1.4, textColor=color)
        p = Paragraph(escape(str(value)).replace("\n", "<br/>"), style)
        for part in p.split(511, max(20, y - 60)) or [p]:
            _, h = part.wrap(511, 2000)
            if h > 678:
                for chunk in part.split(511, 650):
                    _, segment = chunk.wrap(511, 2000)
                    room(segment + gap)
                    chunk.drawOn(pdf, 42, y - segment)
                    y -= segment + gap
            else:
                room(h + gap)
                part.drawOn(pdf, 42, y - h)
                y -= h + gap

    page(True)
    paragraph(title, 27, gap=12)
    confirmed = row["confirmed_at"].astimezone(ZoneInfo(info["timezone"]))
    paragraph(f"{info['organization']} · {info['location_name']} · {confirmed:%d.%m.%Y %H:%M %Z}", color=muted)
    paragraph(f"Сотрудник — {row['operator']}")
    if info["external_ref"]:
        label = "Заказ" if row["kind"] == "order_return" else "Договор"
        paragraph(f"{label} — {info['external_ref']}")
    if row["kind"] == "order_return":
        paragraph(f"Количество — {info['quantity']}")
        if info["sku"]:
            paragraph(f"Артикул — {info['sku']}")
    paragraph(f"{info['equipment_name']} · {info['inventory_no']}", 17)
    if info["model"] or info["serial_no"]:
        paragraph(" · ".join(filter(None, (info["model"], info["serial_no"]))), color=muted)
    if row["reason"]:
        paragraph(f"Причина корректировки — {row['reason']}")
    for heading, values in (
        ("Чек-лист", [(label, {"yes": "Да", "no": "Нет", "na": "Неприменимо"}[value])
                      for label, value in row["checklist"].items()]),
        ("Комплектность", [(label, "В наличии" if value else "Отсутствует") for label, value in row["kit"].items()]),
    ):
        if values:
            room(65)
            paragraph(heading, 14)
            for label, value in values:
                paragraph(f"{label} — {value}", gap=3)
    unmerged_findings = [finding for finding in info["accepted_findings"] if finding.get("notes_entry") is None]
    if row["notes"] or unmerged_findings:
        room(65)
        paragraph("Замечания", 14)
        if row["notes"]:
            paragraph(row["notes"])
        for finding in unmerged_findings:
            paragraph(f"{finding['angle']} — {finding['description']} {finding['comment']}".strip())

    before = {item["angle"]: item for item in info["before_photos"]}
    after = {item["angle"]: item for item in info["photos"]}
    is_return = row["kind"] == "return"
    for angle in dict.fromkeys([*row["angles"], *before, *after]):
        room(189)
        paragraph(angle, 13)
        frames = [("При выдаче", before.get(angle)), ("При возврате", after.get(angle))] if is_return else [("Фото", after.get(angle))]
        for index, (caption, photo) in enumerate(frames):
            x = 42 + 259 * index
            pdf.setFillColor(line)
            pdf.rect(x, y - 140, 250, 140, fill=1, stroke=0)
            if photo:
                with Image.open(BytesIO(storage.get(db, photo["object_key"]))) as original:
                    image = ImageOps.exif_transpose(original).convert("RGB")
                    image.thumbnail((950, 650))
                    pdf.drawImage(ImageReader(image), x, y - 140, width=250, height=140, preserveAspectRatio=True)
            else:
                pdf.setFillColor(muted)
                pdf.setFont("Rentriv", 10)
                pdf.drawCentredString(x + 125, y - 72, "Снимок отсутствует")
            pdf.setFillColor(muted)
            pdf.setFont("Rentriv", 9)
            pdf.drawString(x, y - 154, caption)
        y -= 172
    room(95)
    paragraph("Подписи сторон", 14)
    paragraph("Представитель проката __________________________")
    paragraph("Клиент ________________________________________")
    pdf.save()
    return output.getvalue()


def download(content, name="rentriv-act"):
    return Response(content, media_type="application/pdf", headers={
        "Content-Disposition": f'attachment; filename="{name}.pdf"', "Cache-Control": "private, no-store",
        "Referrer-Policy": "no-referrer", "X-Content-Type-Options": "nosniff",
    })


def ready_document(db, row):
    document = db.execute("SELECT state,object_key FROM documents WHERE inspection_id=%s", (row["id"],)).fetchone()
    if not document or document["state"] != "ready":
        fail(409, "document_pending", "Акт ещё не готов.")
    return document


@router.get("/inspections/{inspection_id}/document")
def document(request: Request, inspection_id: str):
    with connect() as db:
        row = record(db, actor(db, request), inspection_id)
        stored = ready_document(db, row)
        return download(storage.get(db, stored["object_key"]), f"{document_number(row)}-v{row['version']}")


@router.post("/inspections/{inspection_id}/document/retry")
def retry(request: Request, inspection_id: str):
    with connect() as db:
        current = actor(db, request)
        row = record(db, current, inspection_id)
        db.execute("""UPDATE documents SET state='queued',attempts=0,next_at=now()
                      WHERE inspection_id=%s AND state='failed'""", (row["id"],))
        return {"ok": True}


@router.post("/inspections/{inspection_id}/document/links")
def share(request: Request, inspection_id: str):
    return create_link(request, inspection_id, allows_review=False)


@router.post("/inspections/{inspection_id}/document/review-links")
def share_for_review(request: Request, inspection_id: str):
    return create_link(request, inspection_id, allows_review=True)


def create_link(request, inspection_id, *, allows_review):
    with connect() as db:
        current = actor(db, request)
        row = record(db, current, inspection_id)
        ready_document(db, row)
        value = token()
        db.execute(
            """INSERT INTO document_links(token_hash,inspection_id,creator_id,expires_at,allows_review)
               VALUES (%s,%s,%s,now()+interval '24 hours',%s)""",
            (digest(value.encode()), row["id"], current["user_id"], allows_review),
        )
        action = "document.review_requested" if allows_review else "document.shared"
        audit(db, current, action, row["id"], row["location_id"])
        suffix = "/review" if allows_review else ""
        return {"path": "/api/document-links/" + value + suffix}


@router.delete("/inspections/{inspection_id}/document/links")
def revoke(request: Request, inspection_id: str):
    with connect() as db:
        current = actor(db, request)
        row = record(db, current, inspection_id)
        db.execute("""UPDATE document_links SET revoked_at=now() WHERE inspection_id=%s AND revoked_at IS NULL
                      AND (%s OR creator_id=%s)""", (row["id"], current["role"] in ("owner", "manager"), current["user_id"]))
        audit(db, current, "document.links_revoked", row["id"], row["location_id"])
        return {"ok": True}


def shared_document(db, value, *, for_review=False, lock=False):
    return db.execute(
        """SELECT d.object_key,l.inspection_id,i.item_id,i.kind,i.version,i.report
               FROM document_links l JOIN documents d ON d.inspection_id=l.inspection_id
               JOIN inspections i ON i.id=d.inspection_id JOIN rental_items ri ON ri.id=i.item_id
               JOIN rentals r ON r.id=ri.rental_id JOIN memberships m ON m.org_id=r.org_id AND m.user_id=l.creator_id
               WHERE l.token_hash=%s AND l.revoked_at IS NULL AND l.expires_at>now() AND d.state='ready'
                 AND (NOT %s OR l.allows_review)
                 AND m.active AND (m.role='owner' OR r.location_id=ANY(m.location_ids))"""
        + (" FOR UPDATE OF l" if lock else ""),
        (digest(value.encode()), for_review),
    ).fetchone()


@router.get("/document-links/{value}")
def public_link(value: str):
    with connect() as db:
        row = shared_document(db, value)
        if not row:
            fail(404, "link_expired", "Ссылка истекла или была отозвана.")
        return download(storage.get(db, row["object_key"]))

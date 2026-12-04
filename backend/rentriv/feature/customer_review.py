from html import escape
from urllib.parse import parse_qs

from fastapi import APIRouter, Request, Response
from fastapi.responses import HTMLResponse, RedirectResponse
from starlette.concurrency import run_in_threadpool

from ..core import storage
from ..core.database import connect
from ..core.http import fail
from .documents import document_number, shared_document

router = APIRouter()
LINK_PATH = "/document-links/{value}/review"
MAX_REMARKS = 2000
PRIVATE = {"Cache-Control": "private, no-store", "X-Robots-Tag": "noindex, nofollow"}
PAGE_HEADERS = {
    **PRIVATE,
    "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; img-src 'self'; "
                               "base-uri 'none'; form-action 'self'; frame-ancestors 'none'",
}
STYLE = """
* { box-sizing: border-box }
body { margin: 0; background: #f4f4f7; color: #202938; font: 16px/1.5 system-ui, sans-serif }
main { max-width: 46rem; margin: auto; padding: 2rem 1rem }
header, section { padding: clamp(1rem, 4vw, 2rem); background: white; border-radius: 18px; margin-bottom: 1rem }
h1, h2, p { margin: 0 0 .75rem }
h1 { font-size: clamp(1.7rem, 6vw, 2.4rem); line-height: 1.15 }
h2 { font-size: 1.25rem }
.muted { color: #626d80 }
a { color: #46567d; text-underline-offset: .18em }
.photos { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 9rem), 1fr)); gap: 1rem }
figure { margin: 0; min-width: 0 }
img { display: block; width: 100%; aspect-ratio: 4 / 3; object-fit: contain; background: #f4f4f7; border-radius: 12px }
figcaption { margin-top: .35rem; overflow-wrap: anywhere }
label { display: block; font-weight: 600 }
textarea { display: block; width: 100%; margin: .5rem 0 1rem; padding: .8rem; border: 1px solid #626d80;
  border-radius: 12px; font: inherit; resize: vertical }
.actions { display: flex; flex-wrap: wrap; gap: .75rem }
button { padding: .75rem 1rem; border: 1px solid #46567d; border-radius: 12px; background: #46567d;
  color: white; font: inherit; font-weight: 600; cursor: pointer }
button.secondary { color: #46567d; background: white }
.error { color: #963b32 }
.remarks { white-space: pre-wrap; overflow-wrap: anywhere }
"""


def page(body, status=200):
    return HTMLResponse(
        f"""<!doctype html><html lang="ru"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Акт осмотра · Rentriv</title><style>{STYLE}</style></head>
        <body><main>{body}</main></body></html>""",
        status_code=status, headers=PAGE_HEADERS,
    )


def review_url(value):
    return "/api" + LINK_PATH.format(value=value)


def act_photos(document):
    report = document["report"]
    before = [(f'При выдаче · {photo["angle"]}', photo) for photo in report["before_photos"]]
    current = [
        (f'При возврате · {photo["angle"]}' if before else photo["angle"], photo)
        for photo in report["photos"]
    ]
    return before + current


def review_page(db, value, document, *, error="", remarks="", status=200):
    if not document:
        return page("<section><h1>Ссылка недоступна</h1>"
                    "<p>Запросите у сотрудника новую ссылку на акт.</p></section>", 404)

    url = review_url(value)
    report = document["report"]
    title = {"issue": "Акт выдачи", "return": "Акт возврата",
             "order_return": "Акт возврата заказа"}[document["kind"]]
    gallery = "".join(
        f'<figure><a href="{url}/photos/{photo["id"]}">'
        f'<img src="{url}/photos/{photo["id"]}" alt="{escape(label)}" loading="lazy"></a>'
        f'<figcaption>{escape(label)}</figcaption></figure>'
        for label, photo in act_photos(document)
    )
    saved = db.execute(
        "SELECT decision,remarks FROM customer_document_reviews WHERE inspection_id=%s",
        (document["inspection_id"],),
    ).fetchone()
    if saved:
        answer = "Акт подтверждён" if saved["decision"] == "accepted" else "Замечания отправлены"
        remarks_block = f'<p class="remarks">{escape(saved["remarks"])}</p>' if saved["remarks"] else ""
        form = f'<h2>{answer}</h2>{remarks_block}'
    else:
        feedback = f'<p class="error" role="alert">{escape(error)}</p>' if error else ""
        form = f"""<h2>Ваш ответ</h2>{feedback}
            <form method="post" action="{url}">
            <label for="remarks">Замечания к акту</label>
            <textarea name="remarks" id="remarks" maxlength="{MAX_REMARKS}" rows="4">{escape(remarks)}</textarea>
            <div class="actions">
            <button type="submit" name="decision" value="accepted">Согласен с актом</button>
            <button type="submit" class="secondary" name="decision" value="remarks">Отправить замечания</button>
            </div></form>"""
    reply_link = '<a href="#response">Ответить на акт</a>' if not saved and gallery else ""
    return page(
        f"""<header><p class="muted">{escape(report["organization"])}</p><h1>{title}</h1>
        <p>{escape(report["equipment_name"])} · {escape(report["inventory_no"])}</p>
        <p class="muted">{document_number(document)} · версия {document["version"]}</p>
        <div class="actions"><a href="{url.removesuffix('/review')}">Скачать акт PDF</a>{reply_link}</div></header>"""
        + (f'<section><h2>Фотографии осмотра</h2><div class="photos">{gallery}</div></section>' if gallery else "")
        + f'<section id="response">{form}</section>', status,
    )


@router.get(LINK_PATH)
def view_review(value: str):
    with connect() as db:
        return review_page(db, value, shared_document(db, value, for_review=True))


@router.get(LINK_PATH + "/photos/{photo_id}")
def review_photo(value: str, photo_id: str):
    with connect() as db:
        document = shared_document(db, value, for_review=True)
        if not document:
            fail(404, "link_expired", "Ссылка истекла или была отозвана.")
        photo = next((photo for _, photo in act_photos(document) if photo["id"] == photo_id), None)
        if not photo:
            fail(404, "not_found", "Фотография не найдена.")
        return Response(storage.get(db, photo["object_key"]), media_type=photo["mime"], headers=PRIVATE)


def save_review(value, decision, remarks):
    with connect() as db:
        document = shared_document(db, value, for_review=True, lock=True)
        if not document:
            return review_page(db, value, document)
        if decision not in ("accepted", "remarks") or len(remarks) > MAX_REMARKS or "\x00" in remarks:
            return review_page(db, value, document, error="Проверьте ответ и длину замечаний.",
                               remarks=remarks[:MAX_REMARKS], status=422)
        if (decision == "remarks") != bool(remarks):
            error = "Введите замечания." if not remarks else "Отправьте введённый текст кнопкой «Отправить замечания»."
            return review_page(db, value, document, error=error, remarks=remarks, status=422)
        db.execute(
            """INSERT INTO customer_document_reviews(inspection_id,decision,remarks)
               VALUES (%s,%s,%s) ON CONFLICT (inspection_id) DO NOTHING""",
            (document["inspection_id"], decision, remarks),
        )
        return RedirectResponse(review_url(value), status_code=303, headers=PRIVATE)


@router.post(LINK_PATH)
async def submit_review(request: Request, value: str):
    if request.headers.get("content-type", "").partition(";")[0] != "application/x-www-form-urlencoded":
        return page("<section><h1>Не удалось прочитать ответ</h1></section>", 415)
    body = bytearray()
    async for chunk in request.stream():
        if len(body) + len(chunk) > MAX_REMARKS * 12 + 128:
            return page("<section><h1>Ответ слишком длинный</h1></section>", 413)
        body.extend(chunk)
    try:
        fields = parse_qs(body.decode("ascii"), encoding="utf-8", errors="strict", max_num_fields=4)
    except ValueError:
        return page("<section><h1>Не удалось прочитать ответ</h1></section>", 422)
    decision = fields.get("decision", [""])[0]
    remarks = fields.get("remarks", [""])[0].strip()
    return await run_in_threadpool(save_review, value, decision, remarks)

import logging
import os
from contextlib import asynccontextmanager
from uuid import uuid4

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from psycopg import OperationalError
from starlette.exceptions import HTTPException

from .core.database import initialize_database
from .feature import analytics, catalog, categories, comparison, customer_review, defects, demo, documents, inspections, rentals, session

MAX_REQUEST = 12 * 1024 * 1024


class RequestBodyLimit:
    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return

        received = 0

        async def limited_receive():
            nonlocal received
            message = await receive()
            received += len(message.get("body", b""))
            if received > MAX_REQUEST:
                raise HTTPException(413, {"code": "request_size", "message": "Файл слишком большой."})
            return message

        await self.app(scope, limited_receive, send)


@asynccontextmanager
async def lifespan(_app):
    initialize_database()
    yield


app = FastAPI(title="Rentriv API", lifespan=lifespan)
app.add_middleware(RequestBodyLimit)
origins = os.environ.get("CORS_ORIGINS", "").split(",")
app.add_middleware(CORSMiddleware, allow_origins=[origin for origin in origins if origin],
                   allow_methods=["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
                   allow_headers=["Authorization", "Content-Type", "X-Organization", "Idempotency-Key"])


@app.middleware("http")
async def correlation(request: Request, call_next):
    request.state.correlation = uuid4().hex
    try:
        length = int(request.headers.get("content-length", "0"))
    except ValueError:
        return problem(request, 400, "invalid_request", "Некорректный запрос.")
    if length > MAX_REQUEST:
        return problem(request, 413, "request_size", "Файл слишком большой.")
    try:
        response = await call_next(request)
    except OperationalError:
        return problem(request, 503, "database_unavailable", "Сервис временно недоступен. Повторите попытку.")
    except Exception as error:
        logging.getLogger("rentriv").error("request_failed correlation=%s failure=%s",
                                            request.state.correlation, type(error).__name__)
        return problem(request, 500, "server_error", "Не удалось выполнить операцию. Повторите попытку.")
    response.headers["X-Correlation-ID"] = request.state.correlation
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Referrer-Policy"] = "no-referrer"
    if request.url.path.startswith("/api"):
        response.headers.setdefault("Cache-Control", "no-store")
    return response


def problem(request, status, code, message):
    return JSONResponse({"code": code, "message": message, "correlation_id": request.state.correlation},
                        status_code=status, headers={"Cache-Control": "no-store", "X-Content-Type-Options": "nosniff",
                                                    "Referrer-Policy": "no-referrer"})


@app.exception_handler(HTTPException)
async def http_exception(request, error):
    detail = error.detail if isinstance(error.detail, dict) else {}
    return problem(request, error.status_code, detail.get("code", "http_error"), detail.get("message", "Запрос не выполнен."))


@app.exception_handler(RequestValidationError)
async def validation_exception(request, _error):
    return problem(request, 422, "validation", "Проверьте параметры запроса.")


@app.get("/api/health")
def health():
    return {"status": "ok"}


for feature in (session, demo, catalog, categories, rentals, inspections, comparison, documents, customer_review, defects, analytics):
    app.include_router(feature.router, prefix="/api")

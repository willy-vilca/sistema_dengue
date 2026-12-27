import logging

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError
from starlette.exceptions import HTTPException

from .config import get_settings
from .db import get_engine
from .routes import (
    admin,
    auth,
    campaigns,
    cases,
    configuration,
    inspections,
    prevention,
    reporting,
    territory,
)

logger = logging.getLogger(__name__)
settings = get_settings()
app = FastAPI(title="Dengue360 API", version="0.1.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.origins,
    allow_credentials=True,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "X-Dengue360-Client"],
)


@app.middleware("http")
async def security_headers(request: Request, call_next):
    # Browsers must use an explicit application header and a trusted origin for writes.
    if request.method not in {"GET", "HEAD", "OPTIONS"}:
        origin = request.headers.get("origin")
        if request.headers.get("cookie") or origin:
            same_origin = f"{request.url.scheme}://{request.headers.get('host', '')}"
            if request.headers.get("X-Dengue360-Client") != "web" or (
                origin and origin not in settings.origins and origin != same_origin
            ):
                return JSONResponse(
                    {
                        "error": {
                            "code": "csrf_rejected",
                            "message": "Origen de solicitud no autorizado.",
                        }
                    },
                    status_code=403,
                )
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["Cache-Control"] = "no-store"
    return response


@app.exception_handler(HTTPException)
async def http_error(request, exc):
    detail = (
        exc.detail
        if isinstance(exc.detail, dict)
        else {"code": "http_error", "message": str(exc.detail)}
    )
    return JSONResponse({"error": detail}, status_code=exc.status_code, headers=exc.headers)


@app.exception_handler(RequestValidationError)
async def validation_error(request, exc):
    fields = [
        {"field": ".".join(str(v) for v in e["loc"]), "type": e["type"]} for e in exc.errors()
    ]
    return JSONResponse(
        {
            "error": {
                "code": "validation_error",
                "message": "Revisa los campos del formulario.",
                "fields": fields,
            }
        },
        status_code=422,
    )


@app.exception_handler(Exception)
async def unexpected_error(request, exc):
    # Do not log SQL parameters, request bodies, passwords or health data.
    logger.error("Unexpected error %s on %s", type(exc).__name__, request.url.path)
    return JSONResponse(
        {
            "error": {
                "code": "internal_error",
                "message": "Ocurrió un problema. Intenta nuevamente.",
            }
        },
        status_code=500,
    )


@app.get("/health")
def health():
    try:
        with get_engine().connect() as conn:
            conn.execute(text("SELECT 1"))
        return {"status": "ok", "database": "connected"}
    except SQLAlchemyError:
        return JSONResponse({"status": "unavailable"}, status_code=503)


for router in (
    auth.router,
    admin.router,
    configuration.router,
    territory.router,
    prevention.router,
    inspections.router,
    cases.router,
    campaigns.router,
    reporting.router,
):
    app.include_router(router, prefix="/api/v1")

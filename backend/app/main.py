from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from app.core.db import get_engine

from app.core.config import settings
from app.api.v1.router import api_router

app = FastAPI(
    title="Ethio Bus Ride-Sharing API",
    version="0.1.0",
    description="API scaffold for Ethiopia's ride-sharing and bus ticketing ecosystem.",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins,
    allow_credentials=True,
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
    allow_headers=["Authorization", "Content-Type", "Idempotency-Key"],
)

app.include_router(api_router, prefix=settings.api_v1_prefix)


@app.get("/health", tags=["health"])
async def health():
    return {"status": "ok", "service": "ethio-bus-api"}


@app.get("/ready", tags=["health"])
async def ready():
    try:
        async with get_engine().connect() as connection:
            await connection.execute(text("select 1"))
        return {"status": "ready", "database": "connected"}
    except (SQLAlchemyError, OSError, RuntimeError):
        return JSONResponse(
            status_code=503,
            content={"status": "not_ready", "database": "unavailable"},
        )

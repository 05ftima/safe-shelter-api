from fastapi import APIRouter, Request

from app.db import get_connection
from app.limiter import limiter
from app.serialization import jsonable_rows

router = APIRouter(prefix="/dashboard", tags=["dashboard"])


@router.get("/zones")
@limiter.limit("120/minute")
def dashboard_zones(request: Request) -> list[dict]:
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT * FROM v_dashboard_zones")
            rows = cur.fetchall()
    return jsonable_rows([dict(r) for r in rows] if rows else [])


@router.get("/alertes")
@limiter.limit("120/minute")
def alertes_stock(request: Request) -> list[dict]:
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT * FROM v_alertes_stock")
            rows = cur.fetchall()
    return jsonable_rows([dict(r) for r in rows] if rows else [])

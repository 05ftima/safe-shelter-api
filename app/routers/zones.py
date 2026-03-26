from fastapi import APIRouter, HTTPException, Request

from app.db import call_proc_result_sets, get_connection
from app.limiter import limiter
from app.serialization import jsonable_rows

router = APIRouter(prefix="/zones", tags=["zones"])


@router.get("/capacity")
@limiter.limit("120/minute")
def capacite_zones(request: Request) -> list[dict]:
    with get_connection() as conn:
        with conn.cursor() as cur:
            sets = call_proc_result_sets(cur, "sp_capacite_zones", ())
    if not sets:
        return []
    return jsonable_rows(sets[0])


@router.get("/{zone_id}/stocks")
@limiter.limit("120/minute")
def stocks_par_zone(request: Request, zone_id: int) -> list[dict]:
    if zone_id < 0:
        raise HTTPException(status_code=400, detail="zone_id must be >= 0")
    with get_connection() as conn:
        with conn.cursor() as cur:
            sets = call_proc_result_sets(cur, "sp_stocks_zone", (zone_id,))
    if not sets:
        return []
    return jsonable_rows(sets[0])

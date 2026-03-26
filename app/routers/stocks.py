from fastapi import APIRouter, Depends, HTTPException, Request

from app.auth import require_roles
from app.db import call_proc_result_sets, get_connection
from app.limiter import limiter
from app.schemas import ReapprovisionnementIn
from app.serialization import jsonable_rows

router = APIRouter(prefix="/stocks", tags=["stocks"])


@router.get("")
@limiter.limit("120/minute")
def stocks_toutes_zones(request: Request) -> list[dict]:
    """zone_id=0 → toutes les zones (procédure MySQL)."""
    with get_connection() as conn:
        with conn.cursor() as cur:
            sets = call_proc_result_sets(cur, "sp_stocks_zone", (0,))
    if not sets:
        return []
    return jsonable_rows(sets[0])


@router.post(
    "/reapprovisionner",
    dependencies=[Depends(require_roles("coordinateur", "logisticien"))],
)
def reapprovisionner(body: ReapprovisionnementIn) -> dict[str, str]:
    with get_connection() as conn:
        with conn.cursor() as cur:
            try:
                cur.callproc(
                    "sp_reapprovisionner_stock",
                    (body.stock_id, body.quantite, body.responsable_id),
                )
                for _ in cur.stored_results():
                    pass
            except Exception as e:
                raise HTTPException(status_code=400, detail=str(e)) from e
    return {"status": "ok"}

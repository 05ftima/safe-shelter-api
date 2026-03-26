from fastapi import APIRouter, Depends, HTTPException, Request

from app.auth import require_roles
from app.db import get_connection, json_for_distribution_items
from app.limiter import limiter
from app.schemas import DistributionCreate
from app.serialization import jsonable_rows

router = APIRouter(prefix="/distributions", tags=["distributions"])


@router.get("/history")
@limiter.limit("120/minute")
def historique(request: Request) -> list[dict]:
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT * FROM v_historique_distributions")
            rows = cur.fetchall()
    return jsonable_rows([dict(r) for r in rows] if rows else [])


@router.post(
    "",
    dependencies=[Depends(require_roles("coordinateur", "logisticien", "medecin"))],
)
@limiter.limit("30/minute")
def creer_distribution(request: Request, body: DistributionCreate) -> dict:
    items_json = json_for_distribution_items([i.model_dump() for i in body.items])
    with get_connection() as conn:
        with conn.cursor() as cur:
            try:
                cur.callproc(
                    "sp_enregistrer_distribution",
                    (
                        body.zone_id,
                        body.responsable_id,
                        items_json,
                        body.notes,
                    ),
                )
                row = cur.fetchone()
                distribution_id = row.get("distribution_id") if row else None
            except Exception as e:
                raise HTTPException(status_code=400, detail=str(e)) from e
    if distribution_id is None:
        return {"distribution_id": None, "message": "Procédure exécutée; vérifiez les jeux de résultats MySQL."}
    return {"distribution_id": int(distribution_id)}

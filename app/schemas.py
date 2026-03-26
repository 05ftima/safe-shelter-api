from pydantic import BaseModel, Field


class DistributionItemIn(BaseModel):
    stock_id: int = Field(..., gt=0)
    qte: int = Field(..., gt=0)
    benef: int = Field(default=1, ge=0)


class DistributionCreate(BaseModel):
    zone_id: int = Field(..., gt=0)
    responsable_id: int = Field(..., gt=0)
    notes: str | None = None
    items: list[DistributionItemIn] = Field(..., min_length=1)


class ReapprovisionnementIn(BaseModel):
    stock_id: int = Field(..., gt=0)
    quantite: int = Field(..., gt=0)
    responsable_id: int = Field(..., gt=0)

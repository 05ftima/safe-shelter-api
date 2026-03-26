from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from slowapi import _rate_limit_exceeded_handler
from slowapi.errors import RateLimitExceeded
from slowapi.middleware import SlowAPIMiddleware

from app.limiter import limiter
from app.routers import dashboard, distributions, health, stocks, zones

app = FastAPI(title="Safe-Shelter Connect API", version="0.1.0")
app.state.limiter = limiter
app.add_exception_handler(RateLimitExceeded, _rate_limit_exceeded_handler)
app.add_middleware(SlowAPIMiddleware)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

app.include_router(health.router)
app.include_router(zones.router)
app.include_router(stocks.router)
app.include_router(dashboard.router)
app.include_router(distributions.router)


@app.get("/")
def root() -> dict[str, str]:
    return {"service": "safe-shelter-connect", "docs": "/docs"}

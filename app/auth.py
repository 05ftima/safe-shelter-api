from typing import Optional

from fastapi import Depends, HTTPException, status
from fastapi.security import APIKeyHeader


# Simple API key-based auth for RBAC.
# In a real project, replace this with proper JWT / OAuth2.
api_key_header = APIKeyHeader(name="X-API-Key", auto_error=False)


# Map API keys to roles that correspond to the `responsables.role` enum.
# For the demo, you can define these keys in your README and share them with the team.
ROLE_BY_API_KEY: dict[str, str] = {
    "COORD_KEY_DEMO": "coordinateur",
}


async def get_current_role(api_key: Optional[str] = Depends(api_key_header)) -> str:
    """Resolve the caller's role from the provided API key.

    Raises 401 if the key is missing/invalid.
    """

    if not api_key or api_key not in ROLE_BY_API_KEY:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="API key manquante ou invalide",
        )
    return ROLE_BY_API_KEY[api_key]


def require_roles(*allowed_roles: str):
    """Factory returning a dependency that enforces allowed roles.

    Usage:
        from fastapi import Depends
        from app.auth import require_roles

        @router.post(..., dependencies=[Depends(require_roles("coordinateur","logisticien"))])
        def route(...):
            ...
    """

    async def dependency(role: str = Depends(get_current_role)) -> None:
        if role not in allowed_roles:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Accès refusé pour ce rôle",
            )

    return dependency

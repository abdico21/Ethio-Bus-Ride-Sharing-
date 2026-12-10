"""HTTP-layer regression tests for protected API routes.

These checks exercise the mounted FastAPI application without a token. They
must fail if a protected endpoint is accidentally made public.
"""
import pytest
from fastapi.testclient import TestClient

from app.main import app


@pytest.mark.parametrize(
    "path",
    [
        "/api/v1/users/me",
        "/api/v1/tickets/me",
        "/api/v1/wallet/me",
    ],
)
def test_protected_routes_reject_requests_without_bearer_token(path):
    with TestClient(app) as client:
        response = client.get(path)

    assert response.status_code == 401
    assert response.headers.get("www-authenticate") == "Bearer"
    assert response.json()["detail"] == "Bearer access token required"


@pytest.mark.parametrize("authorization", ["Basic dXNlcjpwYXNz", "Token invalid"])
def test_protected_routes_reject_non_bearer_authorization_schemes(authorization):
    with TestClient(app) as client:
        response = client.get(
            "/api/v1/users/me",
            headers={"Authorization": authorization},
        )

    assert response.status_code == 401
    assert response.headers.get("www-authenticate") == "Bearer"

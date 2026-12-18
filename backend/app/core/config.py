from __future__ import annotations

import json
from typing import Annotated, Any

from pydantic import field_validator
from pydantic_settings import BaseSettings, NoDecode, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_env: str = "development"
    api_v1_prefix: str = "/api/v1"
    database_url: str = "postgresql+asyncpg://postgres:postgres@localhost:5432/ethio_bus"
    supabase_url: str = ""
    supabase_anon_key: str = ""
    supabase_service_role_key: str = ""
    supabase_jwks_url: str = ""
    supabase_issuer: str = ""
    supabase_audience: str = "authenticated"
    # Accept both JSON arrays and comma-separated Render environment values.
    cors_origins: Annotated[list[str], NoDecode] = ["http://localhost:3000"]
    log_level: str = "INFO"
    ticket_signing_secret: str = ""
    # JSON service-account document stored only in the backend host secret store.
    firebase_service_account_json: str = ""
    # Shared secret for scheduled internal jobs; never expose to mobile clients.
    reminder_job_secret: str = ""
    # Manual bank transfers remain disabled until both the feature flag and verified receiving details are configured.
    bank_transfer_submissions_enabled: bool = False
    bank_transfer_bank_name: str = ""
    bank_transfer_account_name: str = ""
    bank_transfer_account_number: str = ""

    @field_validator("cors_origins", mode="before")
    @classmethod
    def parse_cors_origins(cls, value: Any) -> Any:
        if not isinstance(value, str):
            return value
        value = value.strip()
        if not value:
            return []
        if value.startswith("["):
            parsed = json.loads(value)
            if not isinstance(parsed, list) or not all(isinstance(item, str) for item in parsed):
                raise ValueError("CORS_ORIGINS must be a JSON array of strings or comma-separated URLs")
            return parsed
        return [origin.strip() for origin in value.split(",") if origin.strip()]


settings = Settings()

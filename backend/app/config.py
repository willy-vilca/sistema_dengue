from functools import lru_cache
from pathlib import Path

from pydantic import Field, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parents[1]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=BACKEND_DIR / ".env", extra="ignore")

    database_url: str
    app_env: str = "development"
    cors_origins: str = "http://localhost:8080,http://127.0.0.1:8080"
    session_hours: int = Field(24, ge=1, le=168)
    cookie_secure: bool = False
    bootstrap_admin_email: str = ""
    bootstrap_admin_name: str = "Administrador Dengue360"
    bootstrap_admin_password: str = ""
    map_tile_url: str = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
    map_tiles_enabled: bool = True

    @property
    def origins(self) -> list[str]:
        return [v.strip().rstrip("/") for v in self.cors_origins.split(",") if v.strip()]

    @model_validator(mode="after")
    def production_constraints(self):
        if not self.map_tile_url.startswith("https://") or not all(
            field in self.map_tile_url for field in ("{z}", "{x}", "{y}")
        ):
            raise ValueError("MAP_TILE_URL requiere HTTPS y {z}/{x}/{y}")
        if "*" in self.origins:
            raise ValueError("CORS requiere orígenes explícitos")
        if self.app_env == "production" and (
            not self.cookie_secure or any(not x.startswith("https://") for x in self.origins)
        ):
            raise ValueError("Producción requiere HTTPS y cookie segura")
        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()

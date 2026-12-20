from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict

from .version import read_app_version


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_name: str = "GLACETRACK API"
    app_version: str = read_app_version()
    debug: bool = False

    database_url: str = "postgresql://postgres:postgres@localhost:5432/glacetrack"
    db_societe_url: str = "postgresql://app_societe:societe_dev@localhost:5432/glacetrack"
    db_gros_url: str = "postgresql://app_gros:gros_dev@localhost:5432/glacetrack"

    jwt_secret: str = "glacetrack-dev-secret-change-me-in-production"
    jwt_algorithm: str = "HS256"
    jwt_expire_minutes: int = 60 * 12

    sync_overlap_seconds: int = 120
    # Stockage fichiers local (pilote). Remplaçable plus tard par MinIO/S3.
    upload_dir: str = "data/uploads"
    # Origines front locales (Vite, preview, nginx Compose sur 8080)
    cors_origins: str = (
        "http://localhost:5173,http://127.0.0.1:5173,"
        "http://localhost:3000,http://127.0.0.1:3000,"
        "http://localhost:8080,http://127.0.0.1:8080"
    )

    # E-mail optionnel (digests / alertes). Désactivé par défaut → stub log.
    mail_enabled: bool = False
    mail_from: str = "noreply@glacetrack.local"
    smtp_host: str = ""
    smtp_port: int = 587
    smtp_user: str = ""
    smtp_password: str = ""
    smtp_tls: bool = True
    # Liens dans les digests (front web)
    web_public_url: str = "http://localhost:5173"
    # Réclamations « anciennes » dans les digests (jours)
    digest_reclamation_age_jours: int = 3

    @property
    def cors_origin_list(self) -> list[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]


@lru_cache
def get_settings() -> Settings:
    return Settings()

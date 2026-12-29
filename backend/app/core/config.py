"""Environment-driven application settings.

Secrets are never committed; every value here comes from the environment or a
local ``.env`` file (see ``.env.example``).
"""

from __future__ import annotations

from functools import lru_cache

from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

#: Environment names where a key anybody can read does no harm.
_DEVELOPMENT_ENVIRONMENTS = frozenset({"development", "dev", "local", "test", "testing", "ci"})

#: Signing keys that are written down in this repository: the default below,
#: and the ones in ``.env.example``, ``docker-compose.yml``, ``scripts/demo.sh``
#: and the CI workflow.  Whoever knows the key can sign a session for any
#: account, the platform's own included.
_PUBLISHED_SECRET_KEYS = frozenset(
    {
        "dev-only-insecure-secret-change-me",
        "development-only-secret-change-me",
        "change-me-before-any-deployment",
        "demo-only-not-for-deployment",
        "ci-only-secret-not-used-anywhere-else",
    }
)
_MIN_SECRET_KEY_LENGTH = 32


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=".env", env_file_encoding="utf-8", extra="ignore"
    )

    app_name: str = "Suqe"
    environment: str = "development"
    debug: bool = False
    api_v1_prefix: str = "/api/v1"
    #: Whether /docs, /redoc and the OpenAPI document are served.  Unset: in
    #: development only.  A live server need not hand out a map of itself;
    #: set API_DOCS=true there to look something up, and back afterwards.
    api_docs: bool | None = None

    # Database
    database_url: str = "postgresql+psycopg://estock:estock@localhost:5432/estock"
    sql_echo: bool = False

    # Auth
    secret_key: str = "dev-only-insecure-secret-change-me"
    access_token_ttl_minutes: int = 60 * 12
    jwt_algorithm: str = "HS256"
    password_reset_ttl_minutes: int = 60

    # Rate limits for anonymous endpoints (PRD 20).  Sliding windows, kept in
    # process memory; 0 disables a limit.
    login_rate_limit: int = 10
    login_rate_window_seconds: int = 300
    public_rate_limit: int = 30
    public_rate_window_seconds: int = 60
    #: New shops opened from one address in an hour.
    signup_rate_limit: int = 10
    #: How many reverse proxies stand between the internet and this server,
    #: which decides whose address a limit counts.  Each proxy adds the
    #: address it heard from to the end of ``X-Forwarded-For``; anything
    #: before that is whatever the caller typed.  0: none, the header is
    #: ignored.  Unset: worked out per request — one proxy when the caller
    #: is on a private network, none when it is a public address.
    trusted_proxy_hops: int | None = None

    # Background jobs / notifications
    redis_url: str = "redis://localhost:6379/0"
    reminder_lookahead_days: int = 7

    # Trial / subscription defaults (platform admin configurable at runtime)
    default_trial_days: int = 14

    # Files
    storage_backend: str = "local"
    storage_local_root: str = "./var/uploads"
    max_upload_bytes: int = 10 * 1024 * 1024

    #: Where SMS goes.  "log" writes it to the server log and sends nothing:
    #: right for development, and the reason confirming phone numbers at
    #: sign-up starts switched off until a real provider is set.
    #: "afromessage" sends through AfroMessage, which reaches Ethio Telecom
    #: and Safaricom numbers.
    sms_provider: str = "log"
    afromessage_token: str | None = None
    #: The identifier (sender) id from the AfroMessage dashboard.
    afromessage_identifier_id: str | None = None
    #: The sender name people see, once AfroMessage has approved it.
    afromessage_sender_name: str | None = None
    afromessage_url: str = "https://api.afromessage.com/api/send"

    #: The key of the bot on Telegram that brings owners their evening message
    #: (``services/telegram``), as @BotFather gave it.  Unset: nobody is
    #: offered one, and the same answer is read in the apps.
    telegram_bot_token: str | None = None
    #: Telegram's own server.  Somewhere else only to rehearse with a stand-in.
    telegram_api_url: str = "https://api.telegram.org"

    #: Email goes out through this SMTP server.  Unset, nothing is sent: an
    #: email is only written to the log, and the sign-in pages do not offer to
    #: reset a password by email, since the link would reach nobody.
    smtp_host: str | None = None
    #: 587 with STARTTLS is the usual one; 465 with SMTP_SSL=true also works.
    smtp_port: int = 587
    smtp_username: str | None = None
    smtp_password: str | None = None
    #: The sender people see, e.g. "Suqe <no-reply@suqe.et>".
    smtp_from: str | None = None
    smtp_starttls: bool = True
    smtp_ssl: bool = False

    # Localisation
    default_currency: str = "ETB"
    default_locale: str = "en"
    default_country_code: str = "+251"

    # Public storefront
    public_base_url: str = "http://localhost:3000"
    #: Where browsers reach this API; used to build links to public files such
    #: as product images.
    api_base_url: str = "http://localhost:8000/api/v1"
    #: Comma-separated browser origins allowed to call the API. The defaults
    #: cover local development; deployments set this explicitly.
    cors_origins: str = (
        "http://localhost:3000,http://127.0.0.1:3000,"
        # `make mobile-web` serves the Flutter app here for browser testing.
        "http://localhost:8090,http://127.0.0.1:8090"
    )

    @model_validator(mode="after")
    def _a_real_deployment_has_a_key_of_its_own(self) -> Settings:
        """Refuse to start anywhere real with a key that is public or short."""
        if self.is_development:
            return self
        if (
            self.secret_key in _PUBLISHED_SECRET_KEYS
            or len(self.secret_key) < _MIN_SECRET_KEY_LENGTH
        ):
            raise ValueError(
                f"SECRET_KEY is not safe for ENVIRONMENT={self.environment}: it is one "
                "of the example keys in the repository, or shorter than "
                f"{_MIN_SECRET_KEY_LENGTH} characters. Set a long random one, for "
                "example the output of: "
                "python -c 'import secrets; print(secrets.token_urlsafe(48))'"
            )
        return self

    @property
    def is_development(self) -> bool:
        """Development, a test run or CI, rather than a server people use."""
        return self.environment.strip().lower() in _DEVELOPMENT_ENVIRONMENTS

    @property
    def serves_api_docs(self) -> bool:
        return self.is_development if self.api_docs is None else self.api_docs

    @property
    def is_sqlite(self) -> bool:
        return self.database_url.startswith("sqlite")

    @property
    def cors_origin_list(self) -> list[str]:
        origins = {o.strip() for o in self.cors_origins.split(",") if o.strip()}
        origins.add(self.public_base_url.rstrip("/"))
        return sorted(origins)


@lru_cache
def get_settings() -> Settings:
    return Settings()


settings = get_settings()

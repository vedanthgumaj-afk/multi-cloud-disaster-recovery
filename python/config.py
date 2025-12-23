"""Configuration management for Multi-Cloud DR System."""

import os
from typing import Optional
from pydantic import Field, ConfigDict
from pydantic_settings import BaseSettings


class AWSConfig(BaseSettings):
    """AWS Configuration."""
    
    model_config = ConfigDict(
        env_file=os.path.join(os.path.dirname(__file__), ".env"),
        env_file_encoding="utf-8",
        extra="ignore"
    )

    region: str = Field(default="us-east-1", alias="AWS_REGION")
    secondary_region: str = Field(default="us-west-2", alias="AWS_SECONDARY_REGION")
    primary_bucket: str = Field(alias="AWS_PRIMARY_BUCKET")
    secondary_bucket: str = Field(alias="AWS_SECONDARY_BUCKET")
    dynamodb_table: str = Field(alias="AWS_DYNAMODB_TABLE")
    sns_topic_arn: Optional[str] = Field(default=None, alias="AWS_SNS_TOPIC_ARN")


class AzureConfig(BaseSettings):
    """Azure Configuration."""
    
    model_config = ConfigDict(
        env_file=os.path.join(os.path.dirname(__file__), ".env"),
        env_file_encoding="utf-8",
        extra="ignore"
    )

    primary_region: str = Field(default="eastus", alias="AZURE_PRIMARY_REGION")
    secondary_region: str = Field(default="westus2", alias="AZURE_SECONDARY_REGION")
    primary_storage_account: str = Field(alias="AZURE_PRIMARY_STORAGE_ACCOUNT")
    secondary_storage_account: str = Field(alias="AZURE_SECONDARY_STORAGE_ACCOUNT")
    container_name: str = Field(default="backups", alias="AZURE_CONTAINER_NAME")
    cosmos_endpoint: Optional[str] = Field(default=None, alias="AZURE_COSMOS_ENDPOINT")
    cosmos_database: str = Field(default="dr-state", alias="AZURE_COSMOS_DATABASE")
    key_vault_uri: Optional[str] = Field(default=None, alias="AZURE_KEY_VAULT_URI")


class DRConfig(BaseSettings):
    """Disaster Recovery Configuration."""
    
    model_config = ConfigDict(
        env_file=os.path.join(os.path.dirname(__file__), ".env"),
        env_file_encoding="utf-8",
        extra="ignore"
    )

    # RTO/RPO
    rto_minutes: int = Field(default=15, alias="DR_RTO_MINUTES")
    rpo_minutes: int = Field(default=5, alias="DR_RPO_MINUTES")

    # Backup Settings
    backup_interval_seconds: int = Field(default=300, alias="DR_BACKUP_INTERVAL")
    full_backup_interval_hours: int = Field(default=24, alias="DR_FULL_BACKUP_INTERVAL")
    retention_days: int = Field(default=365, alias="DR_RETENTION_DAYS")

    # Health Check Settings
    health_check_interval_seconds: int = Field(default=120, alias="DR_HEALTH_CHECK_INTERVAL")
    health_check_timeout_seconds: int = Field(default=30, alias="DR_HEALTH_CHECK_TIMEOUT")
    max_failures_before_failover: int = Field(default=3, alias="DR_MAX_FAILURES")

    # Failover Settings
    auto_failover_enabled: bool = Field(default=True, alias="DR_AUTO_FAILOVER_ENABLED")
    failover_cooldown_minutes: int = Field(default=30, alias="DR_FAILOVER_COOLDOWN")

    # Logging
    log_level: str = Field(default="INFO", alias="DR_LOG_LEVEL")
    log_file: str = Field(default="dr_system.log", alias="DR_LOG_FILE")

    # Monitoring
    metrics_enabled: bool = Field(default=True, alias="DR_METRICS_ENABLED")
    metrics_port: int = Field(default=8000, alias="DR_METRICS_PORT")


class Config:
    """Main configuration class."""

    def __init__(self):
        self.aws = AWSConfig()
        self.azure = AzureConfig()
        self.dr = DRConfig()

    @classmethod
    def load(cls) -> "Config":
        """Load configuration from environment."""
        return cls()


# Global configuration instance
config = Config.load()

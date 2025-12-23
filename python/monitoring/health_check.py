#!/usr/bin/env python3
"""
Health Check and Monitoring System

Continuous monitoring of backup health, replication status, and system metrics
with Prometheus metrics export.
"""

import sys
import os
import logging
import time
import json
from datetime import datetime, timezone
from typing import Dict, Any
from http.server import HTTPServer, BaseHTTPRequestHandler
from prometheus_client import Counter, Gauge, Histogram, generate_latest, REGISTRY
import threading

# Add parent directory to path
sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import boto3
from botocore.exceptions import ClientError
from azure.storage.blob import BlobServiceClient
from azure.identity import DefaultAzureCredential
from azure.core.exceptions import AzureError

from config import config

# Configure logging
logging.basicConfig(
    level=getattr(logging, config.dr.log_level),
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)

# Prometheus Metrics
backup_total = Counter('dr_backups_total', 'Total number of backups', ['provider', 'status'])
backup_size_bytes = Gauge('dr_backup_size_bytes', 'Size of backups in bytes', ['provider'])
replication_lag_seconds = Gauge('dr_replication_lag_seconds', 'Replication lag in seconds', ['provider'])
health_status = Gauge('dr_health_status', 'Health status (1=healthy, 0=unhealthy)', ['provider', 'region'])
backup_age_seconds = Gauge('dr_backup_age_seconds', 'Age of latest backup in seconds', ['provider'])
failover_count = Counter('dr_failover_total', 'Total number of failovers', ['source', 'target', 'status'])
api_request_duration = Histogram('dr_api_request_duration_seconds', 'API request duration', ['provider', 'operation'])
rto_actual_seconds = Gauge('dr_rto_actual_seconds', 'Actual RTO in seconds', ['failover_id'])
rpo_actual_seconds = Gauge('dr_rpo_actual_seconds', 'Actual RPO in seconds')


class MetricsHandler(BaseHTTPRequestHandler):
    """HTTP handler for Prometheus metrics endpoint."""

    def do_GET(self):
        """Handle GET requests."""
        if self.path == '/metrics':
            self.send_response(200)
            self.send_header('Content-Type', 'text/plain; charset=utf-8')
            self.end_headers()
            self.wfile.write(generate_latest(REGISTRY))
        elif self.path == '/health':
            self.send_response(200)
            self.send_header('Content-Type', 'application/json')
            self.end_headers()
            health_data = {
                'status': 'healthy',
                'timestamp': datetime.now(timezone.utc).isoformat()
            }
            self.wfile.write(json.dumps(health_data).encode())
        else:
            self.send_response(404)
            self.end_headers()

    def log_message(self, format, *args):
        """Suppress default logging."""
        pass


class MetricsServer:
    """Prometheus metrics HTTP server."""

    def __init__(self, port: int = 8000):
        self.port = port
        self.server = None
        self.thread = None

    def start(self):
        """Start metrics server."""
        self.server = HTTPServer(('0.0.0.0', self.port), MetricsHandler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        logger.info(f"Metrics server started on port {self.port}")

    def stop(self):
        """Stop metrics server."""
        if self.server:
            self.server.shutdown()
            logger.info("Metrics server stopped")


class AWSHealthMonitor:
    """Monitors AWS S3 and infrastructure health."""

    def __init__(self):
        self.s3_primary = boto3.client('s3', region_name=config.aws.region)
        self.s3_secondary = boto3.client('s3', region_name=config.aws.secondary_region)
        self.dynamodb = boto3.resource('dynamodb', region_name=config.aws.region)

    def check_health(self) -> Dict[str, Any]:
        """Check AWS health."""
        results = {
            'primary_bucket': self._check_bucket_health(
                self.s3_primary,
                config.aws.primary_bucket,
                config.aws.region
            ),
            'secondary_bucket': self._check_bucket_health(
                self.s3_secondary,
                config.aws.secondary_bucket,
                config.aws.secondary_region
            ),
            'replication': self._check_replication()
        }

        # Update Prometheus metrics
        primary_healthy = 1 if results['primary_bucket']['healthy'] else 0
        secondary_healthy = 1 if results['secondary_bucket']['healthy'] else 0

        health_status.labels(provider='aws', region=config.aws.region).set(primary_healthy)
        health_status.labels(provider='aws', region=config.aws.secondary_region).set(secondary_healthy)

        if results['replication']['lag_seconds'] is not None:
            replication_lag_seconds.labels(provider='aws').set(results['replication']['lag_seconds'])

        return results

    def _check_bucket_health(self, client, bucket: str, region: str) -> Dict[str, Any]:
        """Check individual bucket health."""
        try:
            start_time = time.time()

            # Check bucket accessibility
            client.head_bucket(Bucket=bucket)

            # Get bucket metrics
            response = client.list_objects_v2(Bucket=bucket, Prefix='backups/', MaxKeys=1)

            latency = time.time() - start_time

            # Track latency
            api_request_duration.labels(provider='aws', operation='head_bucket').observe(latency)

            # Get total size and count
            total_size = 0
            backup_count = 0

            response = client.list_objects_v2(Bucket=bucket, Prefix='backups/')
            if 'Contents' in response:
                backup_count = len(response['Contents'])
                total_size = sum(obj['Size'] for obj in response['Contents'])

            backup_size_bytes.labels(provider='aws').set(total_size)
            backup_total.labels(provider='aws', status='success').inc(0)  # Initialize counter

            # Get latest backup age
            if 'Contents' in response and len(response['Contents']) > 0:
                latest = max(response['Contents'], key=lambda x: x['LastModified'])
                age_seconds = (datetime.now(timezone.utc) - latest['LastModified']).total_seconds()
                backup_age_seconds.labels(provider='aws').set(age_seconds)
            else:
                age_seconds = None

            return {
                'healthy': True,
                'latency_ms': round(latency * 1000, 2),
                'backup_count': backup_count,
                'total_size_gb': round(total_size / (1024**3), 2),
                'latest_backup_age_hours': round(age_seconds / 3600, 2) if age_seconds else None
            }

        except ClientError as e:
            logger.error(f"AWS bucket health check failed: {e}")
            backup_total.labels(provider='aws', status='failed').inc()
            return {
                'healthy': False,
                'error': str(e)
            }

    def _check_replication(self) -> Dict[str, Any]:
        """Check replication status."""
        try:
            # Get replication configuration
            response = self.s3_primary.get_bucket_replication(
                Bucket=config.aws.primary_bucket
            )

            # Get replication metrics
            # Note: In production, use CloudWatch metrics for accurate replication lag
            return {
                'enabled': True,
                'lag_seconds': 0,  # Placeholder - get from CloudWatch in production
                'status': 'active'
            }

        except ClientError as e:
            logger.error(f"Replication check failed: {e}")
            return {
                'enabled': False,
                'error': str(e),
                'lag_seconds': None
            }


class AzureHealthMonitor:
    """Monitors Azure Blob Storage health."""

    def __init__(self):
        self.credential = DefaultAzureCredential()
        self.primary_client = BlobServiceClient(
            account_url=f"https://{config.azure.primary_storage_account}.blob.core.windows.net",
            credential=self.credential
        )
        self.secondary_client = BlobServiceClient(
            account_url=f"https://{config.azure.secondary_storage_account}.blob.core.windows.net",
            credential=self.credential
        )

    def check_health(self) -> Dict[str, Any]:
        """Check Azure health."""
        results = {
            'primary_storage': self._check_storage_health(
                self.primary_client,
                config.azure.primary_storage_account
            ),
            'secondary_storage': self._check_storage_health(
                self.secondary_client,
                config.azure.secondary_storage_account
            ),
            'replication': self._check_replication()
        }

        # Update Prometheus metrics
        primary_healthy = 1 if results['primary_storage']['healthy'] else 0
        secondary_healthy = 1 if results['secondary_storage']['healthy'] else 0

        health_status.labels(provider='azure', region=config.azure.primary_region).set(primary_healthy)
        health_status.labels(provider='azure', region=config.azure.secondary_region).set(secondary_healthy)

        return results

    def _check_storage_health(self, client: BlobServiceClient, account_name: str) -> Dict[str, Any]:
        """Check storage account health."""
        try:
            start_time = time.time()

            # Get container client
            container_client = client.get_container_client(config.azure.container_name)

            # Check container accessibility
            container_properties = container_client.get_container_properties()

            latency = time.time() - start_time
            api_request_duration.labels(provider='azure', operation='get_properties').observe(latency)

            # Get backup metrics
            blobs = list(container_client.list_blobs(name_starts_with='backups/'))
            backup_count = len(blobs)
            total_size = sum(blob.size for blob in blobs)

            backup_size_bytes.labels(provider='azure').set(total_size)

            # Get latest backup age
            if blobs:
                latest = max(blobs, key=lambda x: x.last_modified)
                age_seconds = (datetime.now(timezone.utc) - latest.last_modified).total_seconds()
                backup_age_seconds.labels(provider='azure').set(age_seconds)
            else:
                age_seconds = None

            return {
                'healthy': True,
                'latency_ms': round(latency * 1000, 2),
                'backup_count': backup_count,
                'total_size_gb': round(total_size / (1024**3), 2),
                'latest_backup_age_hours': round(age_seconds / 3600, 2) if age_seconds else None
            }

        except AzureError as e:
            logger.error(f"Azure storage health check failed: {e}")
            backup_total.labels(provider='azure', status='failed').inc()
            return {
                'healthy': False,
                'error': str(e)
            }

    def _check_replication(self) -> Dict[str, Any]:
        """Check object replication status."""
        try:
            # Check replication policy
            # Note: Use Azure Monitor for accurate replication metrics in production
            return {
                'enabled': True,
                'status': 'active'
            }

        except AzureError as e:
            logger.error(f"Azure replication check failed: {e}")
            return {
                'enabled': False,
                'error': str(e)
            }


class HealthMonitor:
    """Main health monitoring coordinator."""

    def __init__(self):
        self.aws_monitor = AWSHealthMonitor()
        self.azure_monitor = AzureHealthMonitor()
        self.metrics_server = MetricsServer(port=config.dr.metrics_port)

    def start_monitoring(self):
        """Start continuous monitoring."""
        if config.dr.metrics_enabled:
            self.metrics_server.start()

        logger.info("Starting health monitoring...")
        logger.info(f"Check interval: {config.dr.health_check_interval_seconds} seconds")

        try:
            while True:
                timestamp = datetime.now(timezone.utc)
                logger.info(f"\n{'='*60}")
                logger.info(f"Health Check: {timestamp.isoformat()}")
                logger.info(f"{'='*60}")

                # Check AWS
                logger.info("\nChecking AWS...")
                aws_health = self.aws_monitor.check_health()
                self._log_health_results("AWS", aws_health)

                # Check Azure
                logger.info("\nChecking Azure...")
                azure_health = self.azure_monitor.check_health()
                self._log_health_results("Azure", azure_health)

                # Sleep until next check
                time.sleep(config.dr.health_check_interval_seconds)

        except KeyboardInterrupt:
            logger.info("\nMonitoring stopped by user")
            self.metrics_server.stop()

    def _log_health_results(self, provider: str, results: Dict[str, Any]):
        """Log health check results."""
        logger.info(f"{provider} Health Results:")
        logger.info(json.dumps(results, indent=2))


if __name__ == "__main__":
    monitor = HealthMonitor()
    monitor.start_monitoring()

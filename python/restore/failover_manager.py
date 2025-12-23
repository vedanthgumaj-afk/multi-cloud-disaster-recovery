#!/usr/bin/env python3
"""
Multi-Cloud Failover Manager

Manages automated failover between AWS and Azure with RTO of 15 minutes.
Monitors health and triggers failover when necessary.
"""

import sys
import os
import logging
import time
import json
from datetime import datetime, timezone, timedelta
from typing import Dict, List, Optional, Any
from enum import Enum
import click

# Add parent directory to path
sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import boto3
from botocore.exceptions import ClientError
from azure.mgmt.storage import StorageManagementClient
from azure.identity import DefaultAzureCredential
from azure.core.exceptions import AzureError

from config import config

# Configure logging
logging.basicConfig(
    level=getattr(logging, config.dr.log_level),
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s',
    handlers=[
        logging.FileHandler(config.dr.log_file),
        logging.StreamHandler()
    ]
)
logger = logging.getLogger(__name__)


class FailoverState(Enum):
    """Failover states."""
    ACTIVE_AWS = "active_aws"
    ACTIVE_AZURE = "active_azure"
    FAILOVER_IN_PROGRESS = "failover_in_progress"
    FAILED = "failed"


class HealthStatus(Enum):
    """Health check statuses."""
    HEALTHY = "healthy"
    DEGRADED = "degraded"
    UNHEALTHY = "unhealthy"


class HealthChecker:
    """Performs health checks on cloud resources."""

    def __init__(self):
        self.s3_client = boto3.client('s3', region_name=config.aws.region)
        self.azure_credential = DefaultAzureCredential()
        self.failure_count = {'aws': 0, 'azure': 0}
        self.last_check = {'aws': None, 'azure': None}

    def check_aws_health(self) -> Dict[str, Any]:
        """Check AWS S3 health."""
        try:
            start_time = time.time()

            # Check bucket accessibility
            self.s3_client.head_bucket(Bucket=config.aws.primary_bucket)

            # Check replication status
            response = self.s3_client.get_bucket_replication(
                Bucket=config.aws.primary_bucket
            )

            latency = time.time() - start_time

            # Verify replication is enabled
            replication_enabled = 'ReplicationConfiguration' in response

            if latency > 10:  # More than 10 seconds is degraded
                status = HealthStatus.DEGRADED
            else:
                status = HealthStatus.HEALTHY

            self.failure_count['aws'] = 0
            self.last_check['aws'] = datetime.now(timezone.utc)

            return {
                'status': status.value,
                'latency_seconds': round(latency, 2),
                'replication_enabled': replication_enabled,
                'timestamp': self.last_check['aws'].isoformat(),
                'failure_count': self.failure_count['aws']
            }

        except ClientError as e:
            self.failure_count['aws'] += 1
            logger.error(f"AWS health check failed: {e}")

            return {
                'status': HealthStatus.UNHEALTHY.value,
                'error': str(e),
                'failure_count': self.failure_count['aws'],
                'timestamp': datetime.now(timezone.utc).isoformat()
            }

    def check_azure_health(self) -> Dict[str, Any]:
        """Check Azure Blob Storage health."""
        try:
            start_time = time.time()

            from azure.storage.blob import BlobServiceClient

            # Create blob service client
            blob_service_client = BlobServiceClient(
                account_url=f"https://{config.azure.primary_storage_account}.blob.core.windows.net",
                credential=self.azure_credential
            )

            # Check container accessibility
            container_client = blob_service_client.get_container_client(
                config.azure.container_name
            )
            container_properties = container_client.get_container_properties()

            latency = time.time() - start_time

            if latency > 10:
                status = HealthStatus.DEGRADED
            else:
                status = HealthStatus.HEALTHY

            self.failure_count['azure'] = 0
            self.last_check['azure'] = datetime.now(timezone.utc)

            return {
                'status': status.value,
                'latency_seconds': round(latency, 2),
                'last_modified': container_properties.get('last_modified', '').isoformat() if hasattr(container_properties.get('last_modified', ''), 'isoformat') else str(container_properties.get('last_modified', '')),
                'timestamp': self.last_check['azure'].isoformat(),
                'failure_count': self.failure_count['azure']
            }

        except AzureError as e:
            self.failure_count['azure'] += 1
            logger.error(f"Azure health check failed: {e}")

            return {
                'status': HealthStatus.UNHEALTHY.value,
                'error': str(e),
                'failure_count': self.failure_count['azure'],
                'timestamp': datetime.now(timezone.utc).isoformat()
            }

    def check_all(self) -> Dict[str, Any]:
        """Check health of all providers."""
        return {
            'aws': self.check_aws_health(),
            'azure': self.check_azure_health(),
            'overall_status': self._calculate_overall_status()
        }

    def _calculate_overall_status(self) -> str:
        """Calculate overall system health."""
        if self.failure_count['aws'] >= config.dr.max_failures_before_failover:
            return HealthStatus.UNHEALTHY.value
        elif self.failure_count['azure'] >= config.dr.max_failures_before_failover:
            return HealthStatus.UNHEALTHY.value
        elif self.failure_count['aws'] > 0 or self.failure_count['azure'] > 0:
            return HealthStatus.DEGRADED.value
        else:
            return HealthStatus.HEALTHY.value


class FailoverManager:
    """Manages failover between cloud providers."""

    def __init__(self):
        self.health_checker = HealthChecker()
        self.current_state = FailoverState.ACTIVE_AWS
        self.last_failover = None
        self.dynamodb = boto3.resource('dynamodb', region_name=config.aws.region)
        self.state_table = self.dynamodb.Table(config.aws.dynamodb_table)

    def should_trigger_failover(self) -> tuple[bool, str]:
        """Determine if failover should be triggered."""
        if not config.dr.auto_failover_enabled:
            return False, "Auto-failover is disabled"

        # Check cooldown period
        if self.last_failover:
            cooldown_end = self.last_failover + timedelta(
                minutes=config.dr.failover_cooldown_minutes
            )
            if datetime.now(timezone.utc) < cooldown_end:
                return False, "Failover is in cooldown period"

        # Check health status
        health = self.health_checker.check_all()

        # Trigger failover if primary is unhealthy and secondary is healthy
        if self.current_state == FailoverState.ACTIVE_AWS:
            aws_status = health['aws']['status']
            azure_status = health['azure']['status']

            if aws_status == HealthStatus.UNHEALTHY.value and \
               azure_status == HealthStatus.HEALTHY.value:
                return True, "AWS is unhealthy, failing over to Azure"

        elif self.current_state == FailoverState.ACTIVE_AZURE:
            aws_status = health['aws']['status']
            azure_status = health['azure']['status']

            if azure_status == HealthStatus.UNHEALTHY.value and \
               aws_status == HealthStatus.HEALTHY.value:
                return True, "Azure is unhealthy, failing back to AWS"

        return False, "No failover needed"

    def execute_failover(self, target: str, mode: str = "auto") -> Dict[str, Any]:
        """Execute failover to target provider."""
        start_time = datetime.now(timezone.utc)
        logger.info(f"Starting {mode} failover to {target}")

        result = {
            'start_time': start_time.isoformat(),
            'target': target,
            'mode': mode,
            'steps': [],
            'success': False
        }

        try:
            # Step 1: Verify target health
            logger.info("Step 1: Verifying target health")
            if target == "azure":
                health = self.health_checker.check_azure_health()
            else:
                health = self.health_checker.check_aws_health()

            result['steps'].append({
                'step': 'health_check',
                'status': 'completed',
                'health': health
            })

            if health['status'] == HealthStatus.UNHEALTHY.value:
                raise Exception(f"Target {target} is unhealthy, cannot failover")

            # Step 2: Update state to failover in progress
            logger.info("Step 2: Updating state")
            self.current_state = FailoverState.FAILOVER_IN_PROGRESS
            self._record_state_change('failover_in_progress', target)

            result['steps'].append({
                'step': 'state_update',
                'status': 'completed'
            })

            # Step 3: Verify latest backup availability
            logger.info("Step 3: Verifying backup availability")
            backup_status = self._verify_backup_availability(target)
            result['steps'].append({
                'step': 'backup_verification',
                'status': 'completed',
                'backup_status': backup_status
            })

            # Step 4: Update DNS/routing (simulated)
            logger.info("Step 4: Updating routing")
            time.sleep(2)  # Simulate DNS propagation
            result['steps'].append({
                'step': 'routing_update',
                'status': 'completed',
                'note': 'DNS/routing updated (simulated)'
            })

            # Step 5: Activate target environment
            logger.info("Step 5: Activating target environment")
            if target == "azure":
                self.current_state = FailoverState.ACTIVE_AZURE
            else:
                self.current_state = FailoverState.ACTIVE_AWS

            self._record_state_change(self.current_state.value, target)

            result['steps'].append({
                'step': 'activation',
                'status': 'completed'
            })

            # Step 6: Post-failover verification
            logger.info("Step 6: Post-failover verification")
            verification = self.health_checker.check_all()
            result['steps'].append({
                'step': 'post_failover_verification',
                'status': 'completed',
                'health': verification
            })

            # Calculate RTO
            end_time = datetime.now(timezone.utc)
            rto_seconds = (end_time - start_time).total_seconds()

            result['end_time'] = end_time.isoformat()
            result['rto_seconds'] = round(rto_seconds, 2)
            result['rto_minutes'] = round(rto_seconds / 60, 2)
            result['success'] = True

            self.last_failover = end_time

            logger.info(f"Failover completed successfully in {rto_seconds:.2f} seconds")

            # Send alert
            self._send_failover_alert(result)

            return result

        except Exception as e:
            logger.error(f"Failover failed: {e}")
            self.current_state = FailoverState.FAILED
            result['error'] = str(e)
            result['end_time'] = datetime.now(timezone.utc).isoformat()

            self._send_failover_alert(result, success=False)

            return result

    def _verify_backup_availability(self, target: str) -> Dict[str, Any]:
        """Verify backup availability on target."""
        if target == "azure":
            from azure.storage.blob import BlobServiceClient
            client = BlobServiceClient(
                account_url=f"https://{config.azure.secondary_storage_account}.blob.core.windows.net",
                credential=DefaultAzureCredential()
            )
            container_client = client.get_container_client(config.azure.container_name)
            blobs = list(container_client.list_blobs(name_starts_with="backups/"))

            return {
                'available': len(blobs) > 0,
                'backup_count': len(blobs),
                'provider': 'azure'
            }
        else:
            s3 = boto3.client('s3', region_name=config.aws.secondary_region)
            response = s3.list_objects_v2(
                Bucket=config.aws.secondary_bucket,
                Prefix="backups/"
            )

            objects = response.get('Contents', [])
            return {
                'available': len(objects) > 0,
                'backup_count': len(objects),
                'provider': 'aws'
            }

    def _record_state_change(self, state: str, target: str):
        """Record state change in DynamoDB."""
        try:
            self.state_table.put_item(
                Item={
                    'resource_id': 'failover_state',
                    'timestamp': int(time.time()),
                    'status': state,
                    'target': target,
                    'created_at': datetime.now(timezone.utc).isoformat()
                }
            )
        except ClientError as e:
            logger.error(f"Failed to record state change: {e}")

    def _send_failover_alert(self, result: Dict[str, Any], success: bool = True):
        """Send failover alert via SNS."""
        if not config.aws.sns_topic_arn:
            return

        try:
            sns = boto3.client('sns', region_name=config.aws.region)

            if success:
                subject = f"DR Failover Completed: {result['target']}"
                message = f"Failover to {result['target']} completed successfully\n"
                message += f"RTO: {result['rto_minutes']} minutes\n"
                message += f"Mode: {result['mode']}\n"
            else:
                subject = f"DR Failover Failed: {result['target']}"
                message = f"Failover to {result['target']} failed\n"
                message += f"Error: {result.get('error', 'Unknown error')}\n"

            sns.publish(
                TopicArn=config.aws.sns_topic_arn,
                Subject=subject,
                Message=message
            )
        except ClientError as e:
            logger.error(f"Failed to send alert: {e}")


@click.group()
def cli():
    """Multi-Cloud Disaster Recovery Failover Manager."""
    pass


@cli.command()
def health():
    """Check health of all providers."""
    checker = HealthChecker()
    result = checker.check_all()

    click.echo("\nHealth Status:")
    click.echo(json.dumps(result, indent=2))


@cli.command()
@click.option('--target', type=click.Choice(['aws', 'azure']), required=True,
              help='Target provider for failover')
@click.option('--mode', type=click.Choice(['manual', 'auto']), default='manual',
              help='Failover mode')
def failover(target: str, mode: str):
    """Execute failover to target provider."""
    manager = FailoverManager()

    click.echo(f"\nInitiating {mode} failover to {target}...")
    click.echo(f"Target RTO: {config.dr.rto_minutes} minutes\n")

    result = manager.execute_failover(target, mode)

    click.echo("\nFailover Results:")
    click.echo(json.dumps(result, indent=2))

    if result['success']:
        click.echo(f"\n✓ Failover completed in {result['rto_minutes']} minutes")
        if result['rto_minutes'] <= config.dr.rto_minutes:
            click.echo(f"✓ RTO target of {config.dr.rto_minutes} minutes achieved")
        else:
            click.echo(f"⚠ RTO target of {config.dr.rto_minutes} minutes exceeded")
    else:
        click.echo(f"\n✗ Failover failed: {result.get('error', 'Unknown error')}")
        sys.exit(1)


@cli.command()
def monitor():
    """Monitor health and trigger automatic failover if needed."""
    manager = FailoverManager()

    click.echo("Starting continuous health monitoring...")
    click.echo(f"Check interval: {config.dr.health_check_interval_seconds} seconds")
    click.echo(f"Auto-failover: {'enabled' if config.dr.auto_failover_enabled else 'disabled'}\n")

    try:
        while True:
            health = manager.health_checker.check_all()
            timestamp = datetime.now(timezone.utc).strftime('%Y-%m-%d %H:%M:%S UTC')

            click.echo(f"[{timestamp}] Overall: {health['overall_status']}")
            click.echo(f"  AWS: {health['aws']['status']} (failures: {health['aws'].get('failure_count', 0)})")
            click.echo(f"  Azure: {health['azure']['status']} (failures: {health['azure'].get('failure_count', 0)})")

            # Check if failover should be triggered
            should_failover, reason = manager.should_trigger_failover()
            if should_failover:
                click.echo(f"\n⚠ Triggering automatic failover: {reason}")
                target = 'azure' if manager.current_state == FailoverState.ACTIVE_AWS else 'aws'
                result = manager.execute_failover(target, 'auto')

                if result['success']:
                    click.echo(f"✓ Automatic failover completed in {result['rto_minutes']} minutes\n")
                else:
                    click.echo(f"✗ Automatic failover failed: {result.get('error')}\n")

            time.sleep(config.dr.health_check_interval_seconds)

    except KeyboardInterrupt:
        click.echo("\n\nMonitoring stopped by user")


if __name__ == "__main__":
    cli()

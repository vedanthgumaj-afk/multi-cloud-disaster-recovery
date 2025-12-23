#!/usr/bin/env python3
"""
Multi-Cloud Backup Manager

Manages backup operations across AWS S3 and Azure Blob Storage with
cross-region replication and automated scheduling.
"""

import sys
import os
import logging
import time
import json
from datetime import datetime, timezone
from typing import Dict, List, Optional, Any
import asyncio
import click
from concurrent.futures import ThreadPoolExecutor, as_completed

# Add parent directory to path
sys.path.append(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

import boto3
from botocore.exceptions import ClientError
from azure.storage.blob import BlobServiceClient, ContainerClient
from azure.core.exceptions import AzureError
from azure.identity import DefaultAzureCredential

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


class AWSBackupManager:
    """Manages AWS S3 backup operations."""

    def __init__(self):
        self.s3_client = boto3.client('s3', region_name=config.aws.region)
        self.s3_secondary = boto3.client('s3', region_name=config.aws.secondary_region)
        self.dynamodb = boto3.resource('dynamodb', region_name=config.aws.region)
        self.table = self.dynamodb.Table(config.aws.dynamodb_table)
        self.sns = boto3.client('sns', region_name=config.aws.region)

    def create_backup(self, source_path: str, backup_id: str) -> Dict[str, Any]:
        """Create a backup in AWS S3."""
        try:
            logger.info(f"Creating AWS backup: {backup_id}")
            timestamp = int(time.time())

            # Upload to primary bucket
            response = self.s3_client.upload_file(
                source_path,
                config.aws.primary_bucket,
                f"backups/{backup_id}/{os.path.basename(source_path)}",
                ExtraArgs={
                    'ServerSideEncryption': 'AES256',
                    'Metadata': {
                        'backup-id': backup_id,
                        'timestamp': str(timestamp),
                        'source': source_path
                    }
                }
            )

            # Record backup metadata
            self._record_backup_metadata(backup_id, source_path, timestamp)

            logger.info(f"AWS backup created successfully: {backup_id}")
            return {
                'backup_id': backup_id,
                'timestamp': timestamp,
                'status': 'success',
                'provider': 'aws',
                'bucket': config.aws.primary_bucket
            }

        except ClientError as e:
            logger.error(f"AWS backup failed: {e}")
            self._send_alert(f"AWS Backup Failed: {backup_id}", str(e))
            raise

    def verify_replication(self, backup_id: str) -> bool:
        """Verify cross-region replication."""
        try:
            # Check if object exists in secondary bucket
            objects = self.s3_secondary.list_objects_v2(
                Bucket=config.aws.secondary_bucket,
                Prefix=f"backups/{backup_id}/"
            )

            if 'Contents' in objects and len(objects['Contents']) > 0:
                logger.info(f"Replication verified for backup: {backup_id}")
                return True
            else:
                logger.warning(f"Replication not complete for backup: {backup_id}")
                return False

        except ClientError as e:
            logger.error(f"Replication verification failed: {e}")
            return False

    def list_backups(self, prefix: str = "backups/") -> List[Dict[str, Any]]:
        """List all backups in S3."""
        try:
            response = self.s3_client.list_objects_v2(
                Bucket=config.aws.primary_bucket,
                Prefix=prefix
            )

            backups = []
            if 'Contents' in response:
                for obj in response['Contents']:
                    backups.append({
                        'key': obj['Key'],
                        'size': obj['Size'],
                        'last_modified': obj['LastModified'].isoformat(),
                        'storage_class': obj.get('StorageClass', 'STANDARD')
                    })

            return backups

        except ClientError as e:
            logger.error(f"Failed to list backups: {e}")
            return []

    def _record_backup_metadata(self, backup_id: str, source: str, timestamp: int):
        """Record backup metadata in DynamoDB."""
        try:
            self.table.put_item(
                Item={
                    'resource_id': backup_id,
                    'timestamp': timestamp,
                    'status': 'completed',
                    'provider': 'aws',
                    'source': source,
                    'bucket': config.aws.primary_bucket,
                    'created_at': datetime.now(timezone.utc).isoformat()
                }
            )
        except ClientError as e:
            logger.error(f"Failed to record metadata: {e}")

    def _send_alert(self, subject: str, message: str):
        """Send SNS alert."""
        if config.aws.sns_topic_arn:
            try:
                self.sns.publish(
                    TopicArn=config.aws.sns_topic_arn,
                    Subject=subject,
                    Message=message
                )
            except ClientError as e:
                logger.error(f"Failed to send alert: {e}")


class AzureBackupManager:
    """Manages Azure Blob Storage backup operations."""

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

    def create_backup(self, source_path: str, backup_id: str) -> Dict[str, Any]:
        """Create a backup in Azure Blob Storage."""
        try:
            logger.info(f"Creating Azure backup: {backup_id}")
            timestamp = int(time.time())

            # Get container client
            container_client = self.primary_client.get_container_client(
                config.azure.container_name
            )

            # Upload blob
            blob_name = f"backups/{backup_id}/{os.path.basename(source_path)}"
            blob_client = container_client.get_blob_client(blob_name)

            with open(source_path, "rb") as data:
                blob_client.upload_blob(
                    data,
                    overwrite=True,
                    metadata={
                        'backup-id': backup_id,
                        'timestamp': str(timestamp),
                        'source': source_path
                    }
                )

            logger.info(f"Azure backup created successfully: {backup_id}")
            return {
                'backup_id': backup_id,
                'timestamp': timestamp,
                'status': 'success',
                'provider': 'azure',
                'storage_account': config.azure.primary_storage_account
            }

        except AzureError as e:
            logger.error(f"Azure backup failed: {e}")
            raise

    def verify_replication(self, backup_id: str) -> bool:
        """Verify object replication to secondary region."""
        try:
            container_client = self.secondary_client.get_container_client(
                config.azure.container_name
            )

            blobs = container_client.list_blobs(name_starts_with=f"backups/{backup_id}/")
            blob_list = list(blobs)

            if len(blob_list) > 0:
                logger.info(f"Azure replication verified for backup: {backup_id}")
                return True
            else:
                logger.warning(f"Azure replication not complete for backup: {backup_id}")
                return False

        except AzureError as e:
            logger.error(f"Azure replication verification failed: {e}")
            return False

    def list_backups(self, prefix: str = "backups/") -> List[Dict[str, Any]]:
        """List all backups in Azure Blob Storage."""
        try:
            container_client = self.primary_client.get_container_client(
                config.azure.container_name
            )

            blobs = container_client.list_blobs(name_starts_with=prefix)

            backups = []
            for blob in blobs:
                backups.append({
                    'name': blob.name,
                    'size': blob.size,
                    'last_modified': blob.last_modified.isoformat(),
                    'tier': blob.blob_tier
                })

            return backups

        except AzureError as e:
            logger.error(f"Failed to list Azure backups: {e}")
            return []


class MultiCloudBackupOrchestrator:
    """Orchestrates backups across AWS and Azure."""

    def __init__(self):
        self.aws_manager = AWSBackupManager()
        self.azure_manager = AzureBackupManager()

    def create_backup(self, source_path: str, backup_type: str = "incremental") -> Dict[str, Any]:
        """Create backups in both cloud providers."""
        backup_id = f"{backup_type}-{datetime.now(timezone.utc).strftime('%Y%m%d-%H%M%S')}"
        logger.info(f"Starting multi-cloud backup: {backup_id}")

        results = {
            'backup_id': backup_id,
            'timestamp': datetime.now(timezone.utc).isoformat(),
            'type': backup_type,
            'aws': None,
            'azure': None
        }

        # Execute backups in parallel
        with ThreadPoolExecutor(max_workers=2) as executor:
            aws_future = executor.submit(self.aws_manager.create_backup, source_path, backup_id)
            azure_future = executor.submit(self.azure_manager.create_backup, source_path, backup_id)

            try:
                results['aws'] = aws_future.result(timeout=300)
            except Exception as e:
                logger.error(f"AWS backup failed: {e}")
                results['aws'] = {'status': 'failed', 'error': str(e)}

            try:
                results['azure'] = azure_future.result(timeout=300)
            except Exception as e:
                logger.error(f"Azure backup failed: {e}")
                results['azure'] = {'status': 'failed', 'error': str(e)}

        # Verify replication
        time.sleep(10)  # Wait for replication to start
        results['aws_replication'] = self.aws_manager.verify_replication(backup_id)
        results['azure_replication'] = self.azure_manager.verify_replication(backup_id)

        logger.info(f"Multi-cloud backup completed: {backup_id}")
        return results

    def verify_all_replications(self) -> Dict[str, Any]:
        """Verify replication status for recent backups."""
        aws_backups = self.aws_manager.list_backups()
        azure_backups = self.azure_manager.list_backups()

        return {
            'aws_backup_count': len(aws_backups),
            'azure_backup_count': len(azure_backups),
            'timestamp': datetime.now(timezone.utc).isoformat()
        }


@click.group()
def cli():
    """Multi-Cloud Disaster Recovery Backup Manager."""
    pass


@cli.command()
@click.argument('source_path', type=click.Path(exists=True))
@click.option('--full-backup', is_flag=True, help='Create full backup instead of incremental')
def backup(source_path: str, full_backup: bool):
    """Create a multi-cloud backup."""
    orchestrator = MultiCloudBackupOrchestrator()
    backup_type = "full" if full_backup else "incremental"

    click.echo(f"Creating {backup_type} backup from: {source_path}")

    try:
        result = orchestrator.create_backup(source_path, backup_type)
        click.echo("\nBackup Results:")
        click.echo(json.dumps(result, indent=2))

        if result['aws_replication'] and result['azure_replication']:
            click.echo("\n✓ Cross-region replication verified successfully")
        else:
            click.echo("\n⚠ Cross-region replication verification incomplete")

    except Exception as e:
        click.echo(f"\n✗ Backup failed: {e}", err=True)
        sys.exit(1)


@cli.command()
def list_backups():
    """List all backups."""
    orchestrator = MultiCloudBackupOrchestrator()

    click.echo("AWS S3 Backups:")
    aws_backups = orchestrator.aws_manager.list_backups()
    for backup in aws_backups[:10]:  # Show first 10
        click.echo(f"  - {backup['key']} ({backup['size']} bytes)")

    click.echo("\nAzure Blob Storage Backups:")
    azure_backups = orchestrator.azure_manager.list_backups()
    for backup in azure_backups[:10]:  # Show first 10
        click.echo(f"  - {backup['name']} ({backup['size']} bytes)")


@cli.command()
def verify():
    """Verify replication status."""
    orchestrator = MultiCloudBackupOrchestrator()

    click.echo("Verifying replication status...")
    result = orchestrator.verify_all_replications()
    click.echo(json.dumps(result, indent=2))


if __name__ == "__main__":
    cli()

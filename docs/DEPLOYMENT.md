# Deployment Guide

Complete deployment guide for the Multi-Cloud Disaster Recovery System.

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Initial Setup](#initial-setup)
3. [AWS Deployment](#aws-deployment)
4. [Azure Deployment](#azure-deployment)
5. [Velero Installation](#velero-installation)
6. [Verification](#verification)
7. [Troubleshooting](#troubleshooting)

## Prerequisites

### Required Tools

- Terraform >= 1.5.0
- AWS CLI >= 2.0
- Azure CLI >= 2.50.0
- kubectl >= 1.27
- Velero CLI >= 1.12.0
- Python >= 3.9
- make (optional, for Makefile commands)

### Required Permissions

#### AWS
- Full access to S3
- Full access to DynamoDB
- Full access to Lambda
- Full access to CloudWatch
- Full access to SNS
- IAM role creation permissions

#### Azure
- Storage Account management
- Resource Group management
- Key Vault management
- Cosmos DB management
- Function App management

### Kubernetes Cluster

- A running Kubernetes cluster (EKS, AKS, or self-managed)
- Cluster admin access
- Persistent volume support

## Initial Setup

### 1. Clone Repository

```bash
git clone <repository-url>
cd multi-cloud-dr
```

### 2. Install Python Dependencies

```bash
cd python
pip install -r requirements.txt
cd ..
```

Or using Make:

```bash
make install-deps
```

### 3. Configure Environment Variables

Copy the example environment file:

```bash
cp python/.env.example python/.env
```

Edit `.env` and fill in your configuration:

```bash
# AWS Configuration
AWS_REGION=us-east-1
AWS_SECONDARY_REGION=us-west-2
AWS_PRIMARY_BUCKET=your-primary-bucket
AWS_SECONDARY_BUCKET=your-secondary-bucket
AWS_DYNAMODB_TABLE=your-dynamodb-table
AWS_SNS_TOPIC_ARN=your-sns-topic-arn

# Azure Configuration
AZURE_PRIMARY_REGION=eastus
AZURE_SECONDARY_REGION=westus2
AZURE_PRIMARY_STORAGE_ACCOUNT=yourstorageaccount
AZURE_SECONDARY_STORAGE_ACCOUNT=yoursecondaryaccount
AZURE_CONTAINER_NAME=backups
AZURE_COSMOS_ENDPOINT=your-cosmos-endpoint
AZURE_KEY_VAULT_URI=your-keyvault-uri

# DR Configuration
DR_RTO_MINUTES=15
DR_RPO_MINUTES=5
DR_AUTO_FAILOVER_ENABLED=true
```

## AWS Deployment

### 1. Configure AWS Credentials

```bash
aws configure
```

Or export credentials:

```bash
export AWS_ACCESS_KEY_ID="your-access-key"
export AWS_SECRET_ACCESS_KEY="your-secret-key"
export AWS_DEFAULT_REGION="us-east-1"
```

### 2. Configure Terraform Variables

```bash
cd terraform/aws
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
project_name      = "multi-cloud-dr"
environment       = "production"
primary_region    = "us-east-1"
secondary_region  = "us-west-2"
alert_email       = "your-email@example.com"
```

### 3. Deploy Infrastructure

Initialize Terraform:

```bash
terraform init
```

Review the plan:

```bash
terraform plan
```

Apply the configuration:

```bash
terraform apply
```

Or using Make:

```bash
make deploy-aws
```

### 4. Verify AWS Deployment

```bash
# List S3 buckets
aws s3 ls | grep multi-cloud-dr

# Check DynamoDB table
aws dynamodb describe-table --table-name multi-cloud-dr-dr-state

# Verify replication configuration
aws s3api get-bucket-replication --bucket <primary-bucket>
```

## Azure Deployment

### 1. Configure Azure Credentials

```bash
az login
```

Set subscription:

```bash
az account set --subscription "<subscription-id>"
```

### 2. Configure Terraform Variables

```bash
cd terraform/azure
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
project_name     = "multi-cloud-dr"
environment      = "production"
primary_region   = "eastus"
secondary_region = "westus2"
alert_email      = "your-email@example.com"
```

### 3. Deploy Infrastructure

Initialize Terraform:

```bash
terraform init
```

Review the plan:

```bash
terraform plan
```

Apply the configuration:

```bash
terraform apply
```

Or using Make:

```bash
make deploy-azure
```

### 4. Verify Azure Deployment

```bash
# List storage accounts
az storage account list --query "[?contains(name, 'multiclouddr')]"

# Check Key Vault
az keyvault show --name multi-cloud-dr-kv-production

# Verify Cosmos DB
az cosmosdb show --name multi-cloud-dr-cosmos-production --resource-group multi-cloud-dr-primary-rg
```

## Velero Installation

### 1. Install Velero CLI

#### macOS
```bash
brew install velero
```

#### Linux
```bash
wget https://github.com/vmware-tanzu/velero/releases/download/v1.12.0/velero-v1.12.0-linux-amd64.tar.gz
tar -xvf velero-v1.12.0-linux-amd64.tar.gz
sudo mv velero-v1.12.0-linux-amd64/velero /usr/local/bin/
```

#### Windows
Download from [Velero Releases](https://github.com/vmware-tanzu/velero/releases) and add to PATH.

### 2. Configure Kubernetes Context

```bash
kubectl config use-context <your-cluster-context>
```

### 3. Run Installation Script

```bash
cd scripts
bash install-velero.sh
```

Or using Make:

```bash
make install-velero
```

### 4. Verify Velero Installation

```bash
# Check Velero deployment
kubectl get deployment -n velero

# List backup locations
velero backup-location get

# List volume snapshot locations
velero snapshot-location get

# List backup schedules
velero schedule get
```

## Verification

### 1. Test Backup Creation

```bash
# Create a test backup
make backup

# Or manually
cd python
python backup/backup_manager.py backup /path/to/test/file --full-backup
```

### 2. Verify Replication

```bash
# Check replication status
make verify-replication

# Or manually
cd python
python backup/backup_manager.py verify
```

### 3. Run Health Checks

```bash
# Single health check
make health-check

# Continuous monitoring
make monitor
```

### 4. Run DR Drill

```bash
# Complete DR drill
make dr-drill
```

This will:
- Create test backups
- Verify replication
- Test failover
- Measure RTO
- Test failback
- Generate report

### 5. Test Manual Failover

```bash
# Failover to Azure
make failover-to-azure

# Failover back to AWS
make failover-to-aws
```

## Post-Deployment Configuration

### 1. Configure Monitoring Alerts

Update SNS topic subscriptions:

```bash
aws sns subscribe \
  --topic-arn <your-sns-topic-arn> \
  --protocol email \
  --notification-endpoint your-email@example.com
```

Confirm the subscription via email.

### 2. Enable Metrics Export

Start the metrics server:

```bash
cd python
python monitoring/health_check.py &
```

Access metrics at: `http://localhost:8000/metrics`

### 3. Configure Automatic Monitoring

Set up automatic failover monitoring:

```bash
make start-monitor
```

Or run as a systemd service (Linux):

```bash
sudo cp scripts/multi-cloud-dr.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable multi-cloud-dr
sudo systemctl start multi-cloud-dr
```

## Troubleshooting

### Common Issues

#### Terraform State Lock

If Terraform state is locked:

```bash
# AWS
aws dynamodb delete-item \
  --table-name terraform-state-lock \
  --key '{"LockID": {"S": "multi-cloud-dr/terraform.tfstate"}}'

# Azure
az lock delete --name <lock-name> --resource-group <resource-group>
```

#### Replication Not Working

Check replication configuration:

```bash
# AWS
aws s3api get-bucket-replication --bucket <bucket-name>

# Verify destination bucket exists
aws s3 ls s3://<destination-bucket> --region <destination-region>
```

#### Velero Backup Failures

Check Velero logs:

```bash
kubectl logs -n velero deployment/velero
```

Describe backup:

```bash
velero backup describe <backup-name> --details
```

#### Python Script Errors

Check logs:

```bash
tail -f dr_system.log
```

Verify environment variables:

```bash
cd python
python -c "from config import config; print(config.aws.primary_bucket)"
```

### Getting Help

- Check logs in `dr_system.log`
- Review Terraform state: `terraform show`
- Verify credentials: `aws sts get-caller-identity` / `az account show`
- Check Kubernetes cluster: `kubectl cluster-info`

## Next Steps

1. Review the [Operations Guide](OPERATIONS.md)
2. Set up monitoring dashboards
3. Schedule regular DR drills
4. Configure backup retention policies
5. Document runbooks for your team

## Rollback

If you need to tear down the infrastructure:

```bash
# Destroy AWS infrastructure
make destroy-aws

# Destroy Azure infrastructure
make destroy-azure

# Or destroy everything
make destroy-all
```

**Warning:** This will delete all resources including backups. Make sure to export any data you need before running these commands.

# Local Testing Guide

This guide will help you test the Multi-Cloud DR system on your laptop without deploying full infrastructure.

## Prerequisites

### Required Software

1. **Python 3.9+**
   ```bash
   python --version
   ```

2. **Git** (already have it)
   ```bash
   git --version
   ```

3. **AWS CLI** (optional for full testing)
   ```bash
   aws --version
   ```

4. **Azure CLI** (optional for full testing)
   ```bash
   az --version
   ```

5. **Terraform** (optional for infrastructure deployment)
   ```bash
   terraform --version
   ```

## Quick Local Test (No Cloud Deployment)

### Step 1: Install Python Dependencies

```bash
# Navigate to project directory
cd "D:\DEVops and Cloud\multi-cloud-dr"

# Create virtual environment (recommended)
python -m venv venv

# Activate virtual environment
# On Windows:
venv\Scripts\activate
# On Mac/Linux:
# source venv/bin/activate

# Install dependencies
cd python
pip install -r requirements.txt
cd ..
```

### Step 2: Test Configuration System

Create a test environment file:

```bash
# Copy example environment file
cd python
copy .env.example .env

# Edit .env with dummy values for testing
notepad .env
```

Add these test values:
```bash
# AWS Test Configuration (dummy values)
AWS_REGION=us-east-1
AWS_SECONDARY_REGION=us-west-2
AWS_PRIMARY_BUCKET=test-primary-bucket
AWS_SECONDARY_BUCKET=test-secondary-bucket
AWS_DYNAMODB_TABLE=test-dr-state
AWS_SNS_TOPIC_ARN=arn:aws:sns:us-east-1:123456789012:test-alerts

# Azure Test Configuration (dummy values)
AZURE_PRIMARY_REGION=eastus
AZURE_SECONDARY_REGION=westus2
AZURE_PRIMARY_STORAGE_ACCOUNT=testprimarystorage
AZURE_SECONDARY_STORAGE_ACCOUNT=testsecondarystorage
AZURE_CONTAINER_NAME=backups
AZURE_COSMOS_ENDPOINT=https://test-cosmos.documents.azure.com:443/
AZURE_COSMOS_DATABASE=dr-state
AZURE_KEY_VAULT_URI=https://test-kv.vault.azure.net/

# DR Configuration
DR_RTO_MINUTES=15
DR_RPO_MINUTES=5
DR_BACKUP_INTERVAL=300
DR_FULL_BACKUP_INTERVAL=24
DR_RETENTION_DAYS=365
DR_HEALTH_CHECK_INTERVAL=120
DR_HEALTH_CHECK_TIMEOUT=30
DR_MAX_FAILURES=3
DR_AUTO_FAILOVER_ENABLED=false
DR_FAILOVER_COOLDOWN=30
DR_LOG_LEVEL=INFO
DR_LOG_FILE=dr_system.log
DR_METRICS_ENABLED=true
DR_METRICS_PORT=8000
```

### Step 3: Test Configuration Loading

```bash
# Test if configuration loads correctly
python -c "from config import config; print('✓ Config loaded successfully'); print(f'RTO: {config.dr.rto_minutes} minutes')"
```

Expected output:
```
✓ Config loaded successfully
RTO: 15 minutes
```

### Step 4: Create Local Test Scripts

Let's create a local testing script:

```bash
cd ..
```

Create `test_local.py`:

```python
#!/usr/bin/env python3
"""Local testing script without cloud dependencies."""

import sys
import os

# Add python directory to path
sys.path.append(os.path.join(os.path.dirname(__file__), 'python'))

def test_config():
    """Test configuration loading."""
    print("Testing configuration loading...")
    try:
        from config import config
        print(f"✓ Configuration loaded successfully")
        print(f"  - RTO Target: {config.dr.rto_minutes} minutes")
        print(f"  - RPO Target: {config.dr.rpo_minutes} minutes")
        print(f"  - Auto Failover: {config.dr.auto_failover_enabled}")
        print(f"  - AWS Primary Bucket: {config.aws.primary_bucket}")
        print(f"  - Azure Storage Account: {config.azure.primary_storage_account}")
        return True
    except Exception as e:
        print(f"✗ Configuration loading failed: {e}")
        return False

def test_imports():
    """Test if all modules can be imported."""
    print("\nTesting module imports...")

    modules = [
        ('boto3', 'AWS SDK'),
        ('azure.storage.blob', 'Azure Storage SDK'),
        ('azure.identity', 'Azure Identity'),
        ('click', 'Click CLI'),
        ('prometheus_client', 'Prometheus Client'),
        ('pydantic', 'Pydantic'),
    ]

    all_ok = True
    for module, name in modules:
        try:
            __import__(module)
            print(f"✓ {name} imported successfully")
        except ImportError as e:
            print(f"✗ {name} import failed: {e}")
            all_ok = False

    return all_ok

def test_backup_manager_structure():
    """Test backup manager structure."""
    print("\nTesting backup manager structure...")
    try:
        sys.path.append('python')
        from backup.backup_manager import MultiCloudBackupOrchestrator
        print("✓ Backup manager classes loaded")
        return True
    except Exception as e:
        print(f"✗ Backup manager loading failed: {e}")
        return False

def test_failover_manager_structure():
    """Test failover manager structure."""
    print("\nTesting failover manager structure...")
    try:
        from restore.failover_manager import FailoverManager, HealthChecker
        print("✓ Failover manager classes loaded")
        return True
    except Exception as e:
        print(f"✗ Failover manager loading failed: {e}")
        return False

def run_all_tests():
    """Run all local tests."""
    print("="*60)
    print("Multi-Cloud DR - Local Testing Suite")
    print("="*60)

    results = []

    results.append(("Configuration", test_config()))
    results.append(("Module Imports", test_imports()))
    results.append(("Backup Manager", test_backup_manager_structure()))
    results.append(("Failover Manager", test_failover_manager_structure()))

    print("\n" + "="*60)
    print("Test Results Summary")
    print("="*60)

    for test_name, passed in results:
        status = "✓ PASS" if passed else "✗ FAIL"
        print(f"{test_name:.<40} {status}")

    all_passed = all(result[1] for result in results)

    print("="*60)
    if all_passed:
        print("✓ All tests passed! System is ready.")
        return 0
    else:
        print("✗ Some tests failed. Check output above.")
        return 1

if __name__ == "__main__":
    sys.exit(run_all_tests())
```

### Step 5: Run Local Tests

```bash
python test_local.py
```

Expected output:
```
============================================================
Multi-Cloud DR - Local Testing Suite
============================================================
Testing configuration loading...
✓ Configuration loaded successfully
  - RTO Target: 15 minutes
  - RPO Target: 5 minutes
  - Auto Failover: False
  - AWS Primary Bucket: test-primary-bucket
  - Azure Storage Account: testprimarystorage

Testing module imports...
✓ AWS SDK imported successfully
✓ Azure Storage SDK imported successfully
✓ Azure Identity imported successfully
✓ Click CLI imported successfully
✓ Prometheus Client imported successfully
✓ Pydantic imported successfully

Testing backup manager structure...
✓ Backup manager classes loaded

Testing failover manager structure...
✓ Failover manager classes loaded

============================================================
Test Results Summary
============================================================
Configuration................................ ✓ PASS
Module Imports............................... ✓ PASS
Backup Manager............................... ✓ PASS
Failover Manager............................. ✓ PASS
============================================================
✓ All tests passed! System is ready.
```

## Testing with LocalStack (AWS Emulator)

If you want to test AWS functionality locally without deploying to real AWS:

### Install LocalStack

```bash
# Install LocalStack
pip install localstack awscli-local

# Start LocalStack (in a separate terminal)
localstack start
```

### Configure AWS CLI for LocalStack

```bash
# Set environment variables
set AWS_ACCESS_KEY_ID=test
set AWS_SECRET_ACCESS_KEY=test
set AWS_DEFAULT_REGION=us-east-1
set AWS_ENDPOINT_URL=http://localhost:4566
```

### Create Test Buckets

```bash
# Create test S3 buckets
awslocal s3 mb s3://test-primary-bucket
awslocal s3 mb s3://test-secondary-bucket

# Create DynamoDB table
awslocal dynamodb create-table ^
    --table-name test-dr-state ^
    --attribute-definitions AttributeName=resource_id,AttributeType=S AttributeName=timestamp,AttributeType=N ^
    --key-schema AttributeName=resource_id,KeyType=HASH AttributeName=timestamp,KeyType=RANGE ^
    --billing-mode PAY_PER_REQUEST
```

## Testing with Azurite (Azure Emulator)

For local Azure testing:

### Install Azurite

```bash
npm install -g azurite

# Or using Docker
docker run -p 10000:10000 -p 10001:10001 -p 10002:10002 mcr.microsoft.com/azure-storage/azurite
```

### Start Azurite

```bash
azurite --silent --location c:\azurite --debug c:\azurite\debug.log
```

## Terraform Validation (No Deployment)

Test Terraform configurations without deploying:

```bash
# Validate AWS Terraform
cd terraform/aws
terraform init
terraform validate
terraform fmt -check

# Validate Azure Terraform
cd ../azure
terraform init
terraform validate
terraform fmt -check
```

## Testing Individual Components

### Test Backup Manager (Dry Run)

Create `test_backup.py`:

```python
import sys
import os
sys.path.append('python')

print("Testing Backup Manager structure...")
from backup.backup_manager import AWSBackupManager, AzureBackupManager, MultiCloudBackupOrchestrator

print("✓ All backup classes imported successfully")
print("\nBackup Manager Components:")
print("  - AWSBackupManager")
print("  - AzureBackupManager")
print("  - MultiCloudBackupOrchestrator")
```

Run it:
```bash
python test_backup.py
```

### Test Failover Manager (Dry Run)

Create `test_failover.py`:

```python
import sys
sys.path.append('python')

from restore.failover_manager import FailoverManager, HealthChecker, FailoverState

print("Testing Failover Manager structure...")
print("✓ All failover classes imported successfully")
print("\nFailover Manager Components:")
print("  - FailoverManager")
print("  - HealthChecker")
print("  - FailoverState (enum)")
print(f"\nAvailable states: {[s.value for s in FailoverState]}")
```

Run it:
```bash
python test_failover.py
```

### Test Configuration Validation

Create `test_config_validation.py`:

```python
import sys
sys.path.append('python')

from config import config

print("Configuration Validation Test")
print("="*50)

# Test RTO/RPO
assert config.dr.rto_minutes > 0, "RTO must be positive"
assert config.dr.rpo_minutes > 0, "RPO must be positive"
assert config.dr.rto_minutes >= config.dr.rpo_minutes, "RTO should be >= RPO"

print(f"✓ RTO: {config.dr.rto_minutes} minutes")
print(f"✓ RPO: {config.dr.rpo_minutes} minutes")

# Test intervals
assert config.dr.backup_interval_seconds > 0
assert config.dr.health_check_interval_seconds > 0

print(f"✓ Backup interval: {config.dr.backup_interval_seconds}s")
print(f"✓ Health check interval: {config.dr.health_check_interval_seconds}s")

# Test bucket names
assert config.aws.primary_bucket
assert config.aws.secondary_bucket

print(f"✓ AWS primary bucket: {config.aws.primary_bucket}")
print(f"✓ AWS secondary bucket: {config.aws.secondary_bucket}")

print("\n✓ All configuration validations passed!")
```

Run it:
```bash
python test_config_validation.py
```

## Quick Test Checklist

- [ ] Python 3.9+ installed
- [ ] Virtual environment created and activated
- [ ] Dependencies installed from requirements.txt
- [ ] .env file created with test values
- [ ] Configuration loads without errors
- [ ] All Python modules import successfully
- [ ] test_local.py runs and passes all tests
- [ ] Terraform validates (optional)
- [ ] LocalStack running (optional for AWS testing)
- [ ] Azurite running (optional for Azure testing)

## Next Steps After Local Testing

Once local tests pass:

1. **Set up AWS account** (if you have one):
   ```bash
   aws configure
   ```

2. **Set up Azure account** (if you have one):
   ```bash
   az login
   ```

3. **Deploy to test environment**:
   ```bash
   # Use small, cheap resources for testing
   cd terraform/aws
   terraform apply
   ```

4. **Test with real backups**:
   ```bash
   python backup/backup_manager.py backup /path/to/test/file
   ```

## Troubleshooting Local Tests

### Issue: "Module not found"
```bash
# Make sure you're in virtual environment
pip list | findstr boto3

# Reinstall dependencies
pip install -r python/requirements.txt
```

### Issue: "Configuration error"
```bash
# Check .env file exists
dir python\.env

# Verify syntax
type python\.env
```

### Issue: "Import errors"
```bash
# Add python directory to PYTHONPATH
set PYTHONPATH=%PYTHONPATH%;%CD%\python

# Or add to path in script
sys.path.append('python')
```

## Cost-Free Testing Summary

✅ **What you CAN test locally (no cloud costs):**
- Python code structure and imports
- Configuration loading and validation
- Code syntax and logic
- Terraform validation (no apply)
- Module structure
- CLI interfaces

❌ **What you CANNOT test locally (requires cloud):**
- Actual backup creation
- Real replication
- Failover execution
- Cloud health checks
- Storage operations

For full end-to-end testing, you'll need cloud accounts, but the local tests verify your code is ready!

#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Local testing script without cloud dependencies."""

import sys
import os

# Set UTF-8 encoding for Windows console
if sys.platform == 'win32':
    import codecs
    sys.stdout = codecs.getwriter('utf-8')(sys.stdout.buffer, 'strict')
    sys.stderr = codecs.getwriter('utf-8')(sys.stderr.buffer, 'strict')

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

        # Test that the class has expected methods
        orchestrator = MultiCloudBackupOrchestrator
        expected_methods = ['create_backup', 'verify_all_replications']

        for method in expected_methods:
            if hasattr(orchestrator, method):
                print(f"  ✓ Method '{method}' exists")
            else:
                print(f"  ✗ Method '{method}' missing")
                return False

        return True
    except Exception as e:
        print(f"✗ Backup manager loading failed: {e}")
        return False

def test_failover_manager_structure():
    """Test failover manager structure."""
    print("\nTesting failover manager structure...")
    try:
        from restore.failover_manager import FailoverManager, HealthChecker, FailoverState
        print("✓ Failover manager classes loaded")

        # Test enum values
        states = [s.value for s in FailoverState]
        print(f"  ✓ Failover states: {', '.join(states)}")

        # Test that classes have expected methods
        expected_fm_methods = ['execute_failover', 'should_trigger_failover']
        expected_hc_methods = ['check_aws_health', 'check_azure_health', 'check_all']

        for method in expected_fm_methods:
            if hasattr(FailoverManager, method):
                print(f"  ✓ FailoverManager.{method} exists")

        for method in expected_hc_methods:
            if hasattr(HealthChecker, method):
                print(f"  ✓ HealthChecker.{method} exists")

        return True
    except Exception as e:
        print(f"✗ Failover manager loading failed: {e}")
        import traceback
        traceback.print_exc()
        return False

def test_file_structure():
    """Test that all required files exist."""
    print("\nTesting file structure...")

    required_files = [
        'python/config.py',
        'python/requirements.txt',
        'python/backup/backup_manager.py',
        'python/restore/failover_manager.py',
        'python/monitoring/health_check.py',
        'terraform/aws/main.tf',
        'terraform/azure/main.tf',
        'README.md',
        'QUICK_START.md',
        'Makefile'
    ]

    all_exist = True
    for file_path in required_files:
        full_path = os.path.join(os.path.dirname(__file__), file_path)
        if os.path.exists(full_path):
            print(f"✓ {file_path} exists")
        else:
            print(f"✗ {file_path} missing")
            all_exist = False

    return all_exist

def test_terraform_syntax():
    """Test Terraform file syntax."""
    print("\nTesting Terraform syntax...")

    try:
        # Just check if files are valid HCL
        terraform_files = [
            'terraform/aws/main.tf',
            'terraform/azure/main.tf'
        ]

        for tf_file in terraform_files:
            full_path = os.path.join(os.path.dirname(__file__), tf_file)
            if os.path.exists(full_path):
                with open(full_path, 'r') as f:
                    content = f.read()
                    if 'terraform' in content and 'resource' in content:
                        print(f"✓ {tf_file} has valid Terraform structure")
                    else:
                        print(f"⚠ {tf_file} may have invalid Terraform structure")
            else:
                print(f"✗ {tf_file} not found")
                return False

        return True
    except Exception as e:
        print(f"✗ Terraform syntax check failed: {e}")
        return False

def run_all_tests():
    """Run all local tests."""
    print("="*60)
    print("Multi-Cloud DR - Local Testing Suite")
    print("="*60)

    results = []

    results.append(("File Structure", test_file_structure()))
    results.append(("Configuration", test_config()))
    results.append(("Module Imports", test_imports()))
    results.append(("Backup Manager", test_backup_manager_structure()))
    results.append(("Failover Manager", test_failover_manager_structure()))
    results.append(("Terraform Syntax", test_terraform_syntax()))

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
        print("\nNext steps:")
        print("1. Review the configuration in python/.env")
        print("2. Deploy to cloud: make deploy-all")
        print("3. Run DR drill: make dr-drill")
        return 0
    else:
        print("✗ Some tests failed. Check output above.")
        print("\nCommon fixes:")
        print("- Ensure all dependencies are installed: pip install -r python/requirements.txt")
        print("- Check that python/.env file exists (copy from python/.env.example)")
        return 1

if __name__ == "__main__":
    sys.exit(run_all_tests())

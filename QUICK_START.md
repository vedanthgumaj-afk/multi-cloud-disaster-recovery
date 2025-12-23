# Quick Start Guide

Get your Multi-Cloud Disaster Recovery System up and running in minutes.

## Prerequisites Checklist

- [ ] AWS account with admin access
- [ ] Azure account with subscription access
- [ ] Kubernetes cluster (EKS, AKS, or self-managed)
- [ ] Terraform >= 1.5.0 installed
- [ ] Python 3.9+ installed
- [ ] AWS CLI configured
- [ ] Azure CLI configured

## 5-Minute Setup

### 1. Install Dependencies

```bash
# Clone repository
git clone <repository-url>
cd multi-cloud-dr

# Install Python dependencies
pip install -r python/requirements.txt
```

### 2. Configure Environment

```bash
# Copy environment template
cp python/.env.example python/.env

# Edit .env with your settings
nano python/.env
```

**Minimum required settings:**
```bash
AWS_REGION=us-east-1
AWS_PRIMARY_BUCKET=your-bucket-name
AZURE_PRIMARY_STORAGE_ACCOUNT=youraccount
ALERT_EMAIL=your-email@example.com
```

### 3. Deploy Infrastructure

```bash
# Deploy AWS infrastructure
cd terraform/aws
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your settings
terraform init
terraform apply

# Deploy Azure infrastructure
cd ../azure
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your settings
terraform init
terraform apply
```

### 4. Install Velero (Optional but Recommended)

```bash
cd ../../scripts
bash install-velero.sh
```

### 5. Verify Installation

```bash
# Run health check
cd ../python
python restore/failover_manager.py health

# Create test backup
python backup/backup_manager.py backup /path/to/test/file

# Verify replication
python backup/backup_manager.py verify
```

## Using Makefile (Recommended)

If you have `make` installed, you can use these shortcuts:

```bash
# Install dependencies
make install-deps

# Deploy all infrastructure
make deploy-all

# Install Velero
make install-velero

# Create backup
make backup

# Run health check
make health-check

# Run complete DR drill
make dr-drill

# View all available commands
make help
```

## Common Commands

### Backup Operations

```bash
# Create manual backup
python backup/backup_manager.py backup /path/to/data --full-backup

# List all backups
python backup/backup_manager.py list-backups

# Verify replication
python backup/backup_manager.py verify
```

### Failover Operations

```bash
# Check system health
python restore/failover_manager.py health

# Manual failover to Azure
python restore/failover_manager.py failover --target azure --mode manual

# Manual failover to AWS
python restore/failover_manager.py failover --target aws --mode manual

# Start automatic monitoring (detects failures and auto-fails over)
python restore/failover_manager.py monitor
```

### Velero Operations

```bash
# List backups
velero backup get

# Create manual backup
velero backup create my-backup --wait

# Restore from backup
velero restore create --from-backup my-backup

# List schedules
velero schedule get
```

### Monitoring

```bash
# Start monitoring server (exposes Prometheus metrics)
python monitoring/health_check.py

# Access metrics
curl http://localhost:8000/metrics

# Access health endpoint
curl http://localhost:8000/health
```

## Testing Your Setup

### Run a Complete DR Drill

```bash
cd scripts
bash dr-drill.sh
```

This will:
1. Create test backups
2. Verify replication across regions
3. Test health check systems
4. Execute failover to secondary region
5. Measure RTO (should be < 15 minutes)
6. Execute failback to primary region
7. Generate comprehensive report

### Expected Output

```
Multi-Cloud Disaster Recovery Drill
====================================

✓ Backup Creation: PASS
✓ AWS Replication: PASS
✓ Azure Replication: PASS
✓ Health Checks: PASS
✓ Failover: PASS (RTO: 12.5 minutes)
✓ RTO Achievement: PASS
✓ Failback: PASS

DR DRILL PASSED
```

## Monitoring Dashboard

View real-time metrics:

```bash
# Start metrics server
python monitoring/health_check.py &

# Access Prometheus metrics
curl http://localhost:8000/metrics

# View in browser
open http://localhost:8000/health
```

### Key Metrics

- `dr_backups_total`: Total number of backups
- `dr_backup_size_bytes`: Size of backups
- `dr_replication_lag_seconds`: Replication lag
- `dr_health_status`: Health status (1=healthy, 0=unhealthy)
- `dr_rto_actual_seconds`: Actual RTO measurements
- `dr_failover_total`: Number of failovers

## Configuration Reference

### RTO/RPO Settings

Edit `python/.env`:

```bash
# Recovery Time Objective (minutes)
DR_RTO_MINUTES=15

# Recovery Point Objective (minutes)
DR_RPO_MINUTES=5

# Backup interval (seconds)
DR_BACKUP_INTERVAL=300  # 5 minutes

# Full backup interval (hours)
DR_FULL_BACKUP_INTERVAL=24
```

### Failover Settings

```bash
# Enable automatic failover
DR_AUTO_FAILOVER_ENABLED=true

# Number of health check failures before failover
DR_MAX_FAILURES=3

# Cooldown period between failovers (minutes)
DR_FAILOVER_COOLDOWN=30

# Health check interval (seconds)
DR_HEALTH_CHECK_INTERVAL=120  # 2 minutes
```

## Troubleshooting

### Common Issues

#### "Bucket not found"
- Verify bucket names in `.env` match Terraform outputs
- Check AWS region configuration
- Ensure Terraform apply completed successfully

#### "Credentials not found"
- Run `aws configure` or set AWS environment variables
- Run `az login` for Azure
- Verify credentials in `.env` file

#### "Replication not working"
- Wait 10-15 minutes for initial replication setup
- Check AWS S3 replication configuration
- Verify IAM permissions for replication

#### "Velero backup failed"
- Check Velero logs: `kubectl logs -n velero deployment/velero`
- Verify storage credentials: `velero backup-location get`
- Check volume snapshot location: `velero snapshot-location get`

### Getting Help

```bash
# Check logs
tail -f dr_system.log

# Verify configuration
cd python
python -c "from config import config; print(config)"

# Check system status
make status

# Run diagnostics
python monitoring/health_check.py
```

## Next Steps

1. **Read the Architecture**: Review [ARCHITECTURE.md](docs/ARCHITECTURE.md) to understand the system design
2. **Deployment Guide**: Follow [DEPLOYMENT.md](docs/DEPLOYMENT.md) for detailed deployment instructions
3. **Schedule Regular Drills**: Run DR drills monthly to ensure system readiness
4. **Set Up Monitoring**: Configure Prometheus/Grafana for dashboards
5. **Customize Retention**: Adjust backup retention policies in Terraform
6. **Document Runbooks**: Create team-specific runbooks for DR procedures

## Security Best Practices

- [ ] Enable MFA on cloud accounts
- [ ] Use IAM roles instead of access keys where possible
- [ ] Enable CloudTrail and Azure Activity Logs
- [ ] Implement least privilege access policies
- [ ] Regularly rotate credentials
- [ ] Enable encryption at rest and in transit
- [ ] Set up automated security scanning
- [ ] Review access logs regularly

## Cost Optimization Tips

1. **Use Lifecycle Policies**: Automatically transition old backups to cold storage
2. **Enable Intelligent-Tiering**: Let AWS automatically optimize storage costs
3. **Set Retention Limits**: Don't keep backups forever unless required
4. **Monitor Storage Usage**: Use CloudWatch/Azure Monitor to track costs
5. **Use Reserved Capacity**: For predictable workloads, reserve capacity for discounts

## Support

For issues, questions, or contributions:
- Open an issue in the repository
- Check the troubleshooting section
- Review system logs
- Consult the documentation in `/docs`

## License

MIT License - See LICENSE file for details

---

**Ready to go?** Start with `make deploy-all` and then run `make dr-drill` to verify everything works!

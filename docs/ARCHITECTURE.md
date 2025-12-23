# Architecture Overview

## System Architecture

The Multi-Cloud Disaster Recovery System implements a comprehensive backup and failover solution across AWS and Azure with automated failover capabilities.

### High-Level Architecture

```
┌─────────────────────────────────────────────────────────────────────┐
│                         Application Layer                            │
│                                                                      │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐             │
│  │  Kubernetes  │  │ Applications │  │   Services   │             │
│  │   Cluster    │  │              │  │              │             │
│  └──────────────┘  └──────────────┘  └──────────────┘             │
└─────────────────────────────────────────────────────────────────────┘
                              │
                              ▼
┌─────────────────────────────────────────────────────────────────────┐
│                     Backup & DR Layer                                │
│                                                                      │
│  ┌──────────────────────────────────────────────────────────────┐  │
│  │                    Backup Orchestrator                        │  │
│  │  ┌────────────────┐              ┌────────────────┐          │  │
│  │  │  Python Scripts│              │     Velero     │          │  │
│  │  └────────────────┘              └────────────────┘          │  │
│  └──────────────────────────────────────────────────────────────┘  │
│                                                                      │
│  ┌──────────────────────────────────────────────────────────────┐  │
│  │              Health Monitoring & Failover                     │  │
│  │  ┌────────────┐  ┌────────────┐  ┌────────────┐             │  │
│  │  │  Health    │  │  Failover  │  │  Metrics   │             │  │
│  │  │  Checker   │  │  Manager   │  │  Exporter  │             │  │
│  │  └────────────┘  └────────────┘  └────────────┘             │  │
│  └──────────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────┘
              │                                │
              ▼                                ▼
┌──────────────────────────┐    ┌──────────────────────────┐
│      AWS Region 1        │    │      Azure Region 1       │
│      (Primary)           │◄──▶│      (Secondary)          │
│                          │    │                           │
│  ┌────────────────────┐  │    │  ┌─────────────────────┐ │
│  │  S3 Primary        │  │    │  │  Blob Storage       │ │
│  │  - Versioning      │  │    │  │  Primary            │ │
│  │  - Encryption      │  │    │  │  - Versioning       │ │
│  │  - Lifecycle       │  │    │  │  - Soft Delete      │ │
│  └────────────────────┘  │    │  └─────────────────────┘ │
│           │              │    │           │               │
│           │              │    │           │               │
│  ┌────────▼───────────┐  │    │  ┌────────▼──────────┐  │
│  │  S3 Secondary      │  │    │  │  Blob Storage     │  │
│  │  (Replication)     │  │    │  │  Secondary        │  │
│  └────────────────────┘  │    │  └───────────────────┘  │
│                          │    │                          │
│  ┌────────────────────┐  │    │  ┌─────────────────────┐ │
│  │  DynamoDB          │  │    │  │  Cosmos DB          │ │
│  │  (State)           │  │    │  │  (State)            │ │
│  └────────────────────┘  │    │  └─────────────────────┘ │
│                          │    │                          │
│  ┌────────────────────┐  │    │  ┌─────────────────────┐ │
│  │  CloudWatch        │  │    │  │  Azure Monitor      │ │
│  │  Lambda            │  │    │  │  Functions          │ │
│  │  SNS               │  │    │  │  Action Groups      │ │
│  └────────────────────┘  │    │  └─────────────────────┘ │
└──────────────────────────┘    └──────────────────────────┘
```

## Components

### 1. Backup Layer

#### AWS S3 Backup
- **Primary Bucket**: Stores all backups with versioning enabled
- **Secondary Bucket**: Cross-region replication target (us-west-2)
- **Features**:
  - AES-256 encryption at rest
  - Versioning for point-in-time recovery
  - Lifecycle policies for cost optimization
  - Cross-region replication with 15-minute RTO

#### Azure Blob Storage Backup
- **Primary Storage Account**: Main backup storage in East US
- **Secondary Storage Account**: Geo-redundant replica in West US 2
- **Features**:
  - Versioning and soft delete (30 days)
  - Point-in-time restore (29 days)
  - Lifecycle management policies
  - Object replication

#### Velero for Kubernetes
- **Backup Schedules**:
  - Incremental: Every 5 minutes
  - Full daily: 2 AM UTC
  - Weekly full: Sunday 3 AM UTC
- **Storage Locations**: AWS S3 and Azure Blob Storage
- **Volume Snapshots**: AWS EBS and Azure Disks
- **Retention**: 7 days (incremental), 30 days (daily), 365 days (weekly)

### 2. Failover System

#### Health Monitoring
- **Check Interval**: Every 2 minutes
- **Metrics Tracked**:
  - Storage availability
  - Replication lag
  - API latency
  - Backup freshness
  - Resource health

#### Automated Failover
- **Trigger Conditions**:
  - Primary region unavailable > 2 minutes
  - Health check failures > 3 consecutive
  - Manual trigger via API/CLI
- **Failover Process**:
  1. Verify secondary region health
  2. Update DR state to "failover in progress"
  3. Verify backup availability
  4. Update DNS/routing
  5. Activate secondary environment
  6. Post-failover verification
- **RTO Target**: 15 minutes
- **RPO Target**: 5 minutes

### 3. State Management

#### AWS DynamoDB
- **Purpose**: Track DR state, backup metadata, failover history
- **Schema**:
  ```json
  {
    "resource_id": "string",
    "timestamp": "number",
    "status": "string",
    "provider": "string",
    "metadata": "map"
  }
  ```
- **Features**:
  - Point-in-time recovery
  - Global secondary indexes
  - Encryption at rest

#### Azure Cosmos DB
- **Purpose**: Backup state tracking and metrics
- **Schema**: Similar to DynamoDB
- **Features**:
  - Multi-region writes
  - Automatic failover
  - Continuous backup

### 4. Monitoring & Alerting

#### CloudWatch (AWS)
- **Alarms**:
  - Replication lag > 15 minutes
  - Backup failures
  - High error rates
  - Lambda failures
- **Metrics**: Custom backup metrics via Lambda
- **Logs**: Centralized logging for all operations

#### Azure Monitor
- **Alerts**:
  - Storage availability < 99%
  - Replication delays
  - Function failures
  - Resource health issues
- **Log Analytics**: Query and analyze logs
- **Application Insights**: Function App monitoring

#### Prometheus Metrics
- Custom metrics exported on port 8000
- Metrics include:
  - `dr_backups_total`: Total backup count
  - `dr_backup_size_bytes`: Backup sizes
  - `dr_replication_lag_seconds`: Replication lag
  - `dr_health_status`: Health status per provider
  - `dr_rto_actual_seconds`: Actual RTO measurements
  - `dr_failover_total`: Failover count

### 5. Security

#### Encryption
- **At Rest**:
  - AWS: AES-256 (S3), AWS managed keys
  - Azure: Storage Service Encryption
  - Optional: Customer-managed keys (KMS/Key Vault)
- **In Transit**:
  - TLS 1.3 for all API calls
  - Enforced HTTPS-only policies

#### Access Control
- **AWS**:
  - IAM roles with least privilege
  - S3 bucket policies
  - Cross-account access for replication
- **Azure**:
  - Managed identities
  - RBAC for storage accounts
  - Key Vault for secrets

#### Network Security
- **AWS**:
  - VPC endpoints for S3
  - Security groups
  - Network ACLs
- **Azure**:
  - Private endpoints (optional)
  - Network security groups
  - Service endpoints

## Data Flow

### Backup Flow

```
Application Data
      │
      ▼
┌─────────────┐
│   Velero    │──┐
│   Backup    │  │
└─────────────┘  │
      │          │
      ▼          │
┌─────────────┐  │    ┌──────────────┐
│  AWS S3     │  │    │  Azure Blob  │
│  Primary    │  │    │  Primary     │
└─────────────┘  │    └──────────────┘
      │          │          │
      │          │          │
   Replicate  ───┼──────────┘
      │          │
      ▼          │
┌─────────────┐  │
│  AWS S3     │  │
│  Secondary  │  │
└─────────────┘  │
                 │
                 ▼
           ┌──────────────┐
           │  Azure Blob  │
           │  Secondary   │
           └──────────────┘
```

### Failover Flow

```
Health Check Failure (AWS)
      │
      ▼
┌──────────────────┐
│ Verify Azure     │
│ Health           │
└──────────────────┘
      │
      ▼
┌──────────────────┐
│ Update DR State  │
│ to "Failover"    │
└──────────────────┘
      │
      ▼
┌──────────────────┐
│ Verify Backups   │
│ in Azure         │
└──────────────────┘
      │
      ▼
┌──────────────────┐
│ Update DNS/      │
│ Routing          │
└──────────────────┘
      │
      ▼
┌──────────────────┐
│ Activate Azure   │
│ Environment      │
└──────────────────┘
      │
      ▼
┌──────────────────┐
│ Post-Failover    │
│ Verification     │
└──────────────────┘
      │
      ▼
   Success!
   RTO: <15 min
```

## Scalability

### Horizontal Scaling
- Multiple backup orchestrators for parallel backups
- Distributed health checkers across regions
- Load balanced monitoring endpoints

### Vertical Scaling
- Adjustable Lambda memory/timeout
- Function App scaling plans
- Storage account performance tiers

### Cost Optimization
- Lifecycle policies transition to cold storage
- S3 Intelligent-Tiering
- Azure Cool/Archive tiers
- Reserved capacity for predictable workloads

## Recovery Objectives

### RTO (Recovery Time Objective): 15 minutes
- Automated health checks every 2 minutes
- Failover execution: 10-12 minutes
- DNS propagation: 1-2 minutes
- Verification: 1-2 minutes

### RPO (Recovery Point Objective): 5 minutes
- Continuous replication
- Incremental backups every 5 minutes
- Near real-time object replication
- Version history maintained

## Compliance & Governance

### Audit Trail
- All operations logged to CloudWatch/Azure Monitor
- State changes tracked in DynamoDB/Cosmos DB
- Immutable backup history
- Compliance reports generated

### Data Retention
- Backups: 365 days (configurable)
- Logs: 30 days (configurable)
- Metrics: 15 months
- Audit trails: 7 years (compliance)

## Disaster Scenarios

### Scenario 1: Primary Region Outage
- **Detection**: Health checks fail 3 times (6 minutes)
- **Action**: Automatic failover to secondary region
- **Recovery**: < 15 minutes
- **Data Loss**: < 5 minutes

### Scenario 2: Storage Service Failure
- **Detection**: API errors, increased latency
- **Action**: Failover to alternate provider
- **Recovery**: < 15 minutes
- **Data Loss**: Minimal (last replication)

### Scenario 3: Accidental Deletion
- **Detection**: Application alerts, monitoring
- **Action**: Point-in-time restore from versions
- **Recovery**: Minutes to hours (depending on size)
- **Data Loss**: None (versioning enabled)

### Scenario 4: Ransomware Attack
- **Detection**: Anomalous activity, immutability violations
- **Action**: Restore from immutable backup
- **Recovery**: 1-4 hours (depending on data size)
- **Data Loss**: Last backup interval (5 minutes)

## Future Enhancements

1. **Multi-Region Active-Active**: Extend to active-active configuration
2. **Disaster Recovery as Code**: Automated DR testing in CI/CD
3. **AI-Powered Prediction**: ML models for predicting failures
4. **Cost Optimization**: Dynamic tier selection based on access patterns
5. **Advanced Reporting**: Real-time DR dashboards and analytics

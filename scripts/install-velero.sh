#!/bin/bash

# Multi-Cloud DR - Velero Installation Script
# Installs and configures Velero for Kubernetes backup and restore

set -e

echo "====================================="
echo "Multi-Cloud DR - Velero Installation"
echo "====================================="

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Configuration
VELERO_VERSION="v1.12.0"
VELERO_NAMESPACE="velero"

# Check prerequisites
check_prerequisites() {
    echo -e "\n${YELLOW}Checking prerequisites...${NC}"

    # Check kubectl
    if ! command -v kubectl &> /dev/null; then
        echo -e "${RED}Error: kubectl is not installed${NC}"
        exit 1
    fi

    # Check cluster access
    if ! kubectl cluster-info &> /dev/null; then
        echo -e "${RED}Error: Cannot access Kubernetes cluster${NC}"
        exit 1
    fi

    # Check velero CLI
    if ! command -v velero &> /dev/null; then
        echo -e "${YELLOW}Velero CLI not found. Installing...${NC}"
        install_velero_cli
    fi

    echo -e "${GREEN}✓ Prerequisites checked${NC}"
}

# Install Velero CLI
install_velero_cli() {
    echo "Installing Velero CLI ${VELERO_VERSION}..."

    # Detect OS
    OS="$(uname | tr '[:upper:]' '[:lower:]')"
    ARCH="$(uname -m)"

    if [ "$ARCH" = "x86_64" ]; then
        ARCH="amd64"
    elif [ "$ARCH" = "aarch64" ]; then
        ARCH="arm64"
    fi

    # Download Velero
    VELERO_URL="https://github.com/vmware-tanzu/velero/releases/download/${VELERO_VERSION}/velero-${VELERO_VERSION}-${OS}-${ARCH}.tar.gz"

    echo "Downloading from: ${VELERO_URL}"
    curl -L "${VELERO_URL}" -o /tmp/velero.tar.gz

    # Extract and install
    tar -xzf /tmp/velero.tar.gz -C /tmp
    sudo mv "/tmp/velero-${VELERO_VERSION}-${OS}-${ARCH}/velero" /usr/local/bin/
    rm -rf /tmp/velero.tar.gz "/tmp/velero-${VELERO_VERSION}-${OS}-${ARCH}"

    echo -e "${GREEN}✓ Velero CLI installed${NC}"
}

# Create namespace
create_namespace() {
    echo -e "\n${YELLOW}Creating Velero namespace...${NC}"

    kubectl create namespace ${VELERO_NAMESPACE} --dry-run=client -o yaml | kubectl apply -f -

    echo -e "${GREEN}✓ Namespace created${NC}"
}

# Create AWS credentials secret
create_aws_credentials() {
    echo -e "\n${YELLOW}Creating AWS credentials...${NC}"

    # Check if AWS credentials exist
    if [ -z "$AWS_ACCESS_KEY_ID" ] || [ -z "$AWS_SECRET_ACCESS_KEY" ]; then
        echo -e "${RED}Error: AWS credentials not found in environment${NC}"
        echo "Please set AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY"
        exit 1
    fi

    # Create credentials file
    cat > /tmp/aws-credentials <<EOF
[default]
aws_access_key_id=${AWS_ACCESS_KEY_ID}
aws_secret_access_key=${AWS_SECRET_ACCESS_KEY}
EOF

    # Create secret
    kubectl create secret generic cloud-credentials \
        --namespace ${VELERO_NAMESPACE} \
        --from-file cloud=/tmp/aws-credentials \
        --dry-run=client -o yaml | kubectl apply -f -

    rm /tmp/aws-credentials

    echo -e "${GREEN}✓ AWS credentials created${NC}"
}

# Create Azure credentials secret
create_azure_credentials() {
    echo -e "\n${YELLOW}Creating Azure credentials...${NC}"

    # Check if Azure credentials exist
    if [ -z "$AZURE_SUBSCRIPTION_ID" ] || [ -z "$AZURE_TENANT_ID" ] || \
       [ -z "$AZURE_CLIENT_ID" ] || [ -z "$AZURE_CLIENT_SECRET" ]; then
        echo -e "${YELLOW}Warning: Azure credentials not complete. Skipping Azure setup.${NC}"
        return
    fi

    # Create credentials file
    cat > /tmp/azure-credentials <<EOF
{
    "subscriptionId": "${AZURE_SUBSCRIPTION_ID}",
    "tenantId": "${AZURE_TENANT_ID}",
    "clientId": "${AZURE_CLIENT_ID}",
    "clientSecret": "${AZURE_CLIENT_SECRET}"
}
EOF

    # Create secret
    kubectl create secret generic azure-credentials \
        --namespace ${VELERO_NAMESPACE} \
        --from-file cloud=/tmp/azure-credentials \
        --dry-run=client -o yaml | kubectl apply -f -

    rm /tmp/azure-credentials

    echo -e "${GREEN}✓ Azure credentials created${NC}"
}

# Install Velero
install_velero() {
    echo -e "\n${YELLOW}Installing Velero...${NC}"

    velero install \
        --provider aws \
        --plugins velero/velero-plugin-for-aws:v1.8.0,velero/velero-plugin-for-microsoft-azure:v1.8.0 \
        --bucket ${AWS_PRIMARY_BUCKET:-multi-cloud-dr-primary-backup-production} \
        --backup-location-config region=${AWS_REGION:-us-east-1} \
        --snapshot-location-config region=${AWS_REGION:-us-east-1} \
        --secret-file /dev/null \
        --use-volume-snapshots=true \
        --use-node-agent \
        --wait

    echo -e "${GREEN}✓ Velero installed${NC}"
}

# Apply backup storage locations
apply_storage_locations() {
    echo -e "\n${YELLOW}Applying backup storage locations...${NC}"

    kubectl apply -f ../velero/backup-storage-location.yaml
    kubectl apply -f ../velero/volume-snapshot-location.yaml

    echo -e "${GREEN}✓ Storage locations configured${NC}"
}

# Apply backup schedules
apply_schedules() {
    echo -e "\n${YELLOW}Applying backup schedules...${NC}"

    kubectl apply -f ../velero/backup-schedule.yaml

    echo -e "${GREEN}✓ Backup schedules created${NC}"
}

# Verify installation
verify_installation() {
    echo -e "\n${YELLOW}Verifying installation...${NC}"

    # Check Velero deployment
    kubectl wait --for=condition=available --timeout=300s \
        deployment/velero -n ${VELERO_NAMESPACE}

    # List backup locations
    echo -e "\n${YELLOW}Backup Storage Locations:${NC}"
    velero backup-location get

    # List volume snapshot locations
    echo -e "\n${YELLOW}Volume Snapshot Locations:${NC}"
    velero snapshot-location get

    # List schedules
    echo -e "\n${YELLOW}Backup Schedules:${NC}"
    velero schedule get

    echo -e "\n${GREEN}✓ Installation verified${NC}"
}

# Main installation flow
main() {
    check_prerequisites
    create_namespace
    create_aws_credentials
    create_azure_credentials
    install_velero
    apply_storage_locations
    apply_schedules
    verify_installation

    echo -e "\n${GREEN}====================================="
    echo "Velero installation completed!"
    echo "=====================================${NC}"
    echo ""
    echo "Next steps:"
    echo "1. Verify backup schedules: velero schedule get"
    echo "2. Trigger manual backup: velero backup create test-backup"
    echo "3. Check backup status: velero backup describe test-backup"
    echo "4. Monitor backups: velero backup get"
    echo ""
    echo "For restore: velero restore create --from-backup <backup-name>"
    echo ""
}

# Run main function
main

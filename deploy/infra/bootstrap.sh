#!/usr/bin/env bash
# One-time setup: creates the storage account that holds Terraform state, then writes backend.hcl.
# Usage: ./bootstrap.sh <globally-unique-storage-account-name>
set -euo pipefail

account=${1:?usage: ./bootstrap.sh <storage-account-name>}
location=centralindia
group=rg-boutique-tfstate
container=tfstate

az group create --name "$group" --location "$location" --output none
az storage account create --name "$account" --resource-group "$group" --location "$location" \
  --sku Standard_LRS --kind StorageV2 --min-tls-version TLS1_2 \
  --allow-blob-public-access false --allow-shared-key-access false --output none
az storage account blob-service-properties update --account-name "$account" --resource-group "$group" \
  --enable-versioning true --enable-delete-retention true --delete-retention-days 30 --output none

scope=$(az storage account show --name "$account" --resource-group "$group" --query id --output tsv)
me=$(az ad signed-in-user show --query id --output tsv)
az role assignment create --assignee-object-id "$me" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$scope" --output none
az lock create --name keep-state --lock-type CanNotDelete --resource-group "$group" --output none

echo "Waiting for the role assignment to take effect..."
for _ in $(seq 1 20); do
  if az storage container create --name "$container" --account-name "$account" --auth-mode login --output none 2>/dev/null; then
    cat > "$(dirname "$0")/backend.hcl" <<EOF
resource_group_name  = "$group"
storage_account_name = "$account"
container_name       = "$container"
key                  = "online-boutique.tfstate"
use_azuread_auth     = true
EOF
    echo "Done. Next: terraform init -backend-config=backend.hcl"
    exit 0
  fi
  sleep 15
done
echo "The role assignment is still not active. Run this script again in a few minutes." >&2
exit 1

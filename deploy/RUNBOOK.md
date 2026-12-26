# Runbook

Decisions are in `deployment-spec.yaml`, and diagrams are in `architecture/prod.md`.
Run commands from the repo root unless a step says otherwise.

## First deployment

You need: `az`, `terraform` 1.14 or later, `kubectl`, `kubelogin`, `helm`, and Owner access to the subscription.

1. **Sign in and register the Azure services**
   ```bash
   az login
   for p in Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.Cache Microsoft.KeyVault \
     Microsoft.Network Microsoft.Compute Microsoft.Insights Microsoft.OperationalInsights Microsoft.Consumption; do
     az provider register --namespace "$p"
   done
   az vm list-usage --location centralindia --output table   # needs 22 vCPUs in total: 16 to 20 for nodes, 2 for Jenkins
   ```
2. **Create the state storage** (once): `deploy/infra/bootstrap.sh <unique-storage-account-name>`
3. **Create the infrastructure.** This starts the monthly cost.
   ```bash
   cd deploy/infra
   cp terraform.tfvars.example terraform.tfvars    # fill it in; Git ignores this file
   terraform init -backend-config=backend.hcl
   terraform plan -out=main.tfplan                 # read it before continuing
   terraform apply main.tfplan
   terraform output -raw helm_values_infra > ../helm/online-boutique/values-infra.yaml
   cd ../..
   ```
   If a Key Vault secret fails with 403, the new role is not active yet. Wait five minutes, then plan and apply again.
4. **Set your two secrets.** Keep both files outside the repo and delete them afterwards.
   ```bash
   KV=$(terraform -chdir=deploy/infra output -raw key_vault_name)
   az keyvault secret set --vault-name "$KV" --name github-credentials --file github-token.txt --output none
   az keyvault secret set --vault-name "$KV" --name smtp-credentials --file alertmanager.yaml --output none
   ```
   - The GitHub token is a fine-grained token for this repo only, with **Contents** and **Pull requests** set to read and write. Save it without a trailing newline: `printf %s "$TOKEN" > github-token.txt`.
   - `alertmanager.yaml` is a filled-in copy of `deploy/gitops/monitoring/alertmanager.example.yaml`.
5. **Merge the setup branch**, including the new `values-infra.yaml`, to `main`.
6. **Let Jenkins build the images.** Open the tunnel, sign in as `admin`, and watch the `main` job. The first run builds all 10 services and commits `images-dev.yaml`.
   ```bash
   $(terraform -chdir=deploy/infra output -raw jenkins_tunnel_command)      # then open http://localhost:8080
   az keyvault secret show --vault-name "$KV" --name jenkins-admin-password --query value --output tsv
   ```
7. **Install Argo CD**, which deploys everything else.
   ```bash
   $(terraform -chdir=deploy/infra output -raw get_credentials_command)
   kubelogin convert-kubeconfig -l azurecli
   helm upgrade --install argocd argo-cd --repo https://argoproj.github.io/argo-helm --version 10.20.14 \
     --namespace argocd --create-namespace --values deploy/gitops/argocd/values.yaml --wait
   kubectl apply -f deploy/gitops/root.yaml
   kubectl get applications -n argocd --watch
   ```
   `boutique-prod` reports an error until the first promotion. That is expected.
8. **Check dev, then release prod.** `terraform -chdir=deploy/infra output site_urls` lists the addresses. Merge the pull request named "Promote dev images to prod".
9. **Turn on the uptime check:** set `prod_is_live = true` in `terraform.tfvars`, then plan and apply.

## Everyday work

| Task | How |
|---|---|
| Release to dev | Merge to `main`. Dev starts by itself if it is stopped. |
| Release to prod | Merge the "Promote dev images to prod" pull request. |
| Start dev by hand | `kubectl scale deployment -n dev -l boutique/scalable=true --replicas=1` |
| Stop dev early | The same command with `--replicas=0`. It also stops at 23:00 IST. |
| Open Argo CD | `kubectl port-forward -n argocd svc/argocd-server 8443:443`, then https://localhost:8443. User `admin`; password: `kubectl get secret -n argocd argocd-initial-admin-secret -o jsonpath='{.data.password}' \| base64 -d` |
| Open Grafana | `kubectl port-forward -n monitoring svc/monitoring-grafana 3000:80`, then http://localhost:3000. User `admin`; the password is `grafana-admin-password` in Key Vault. |
| Your IP address changed | Update `admin_cidrs`, plan and apply. Terraform needs Key Vault access itself, so first run `az keyvault network-rule add --name <key-vault> --ip-address <new-ip>`. |

## Roll back

**Prod or dev release.** Revert the commit that changed the image file. Argo CD restores the old images within a few minutes.
```bash
git log --oneline -- deploy/helm/online-boutique/images-prod.yaml
git switch -c rollback main
git revert <commit>            # add -m 1 if it is a merge commit
git push -u origin rollback    # open a pull request and merge it
kubectl rollout status deployment -n prod --timeout=5m
```
Reverting `images-dev.yaml` makes Jenkins rebuild the current source on its next run. To keep dev on the old version, revert the source change as well.

**Emergency, without waiting for Git.** Pause Argo CD first, or it undoes your change.
```bash
kubectl patch application root -n argocd --type merge -p '{"spec":{"syncPolicy":{"automated":null}}}'
kubectl patch application boutique-prod -n argocd --type merge -p '{"spec":{"syncPolicy":{"automated":null}}}'
kubectl rollout undo deployment/<service> -n prod
```
Then fix Git and run `kubectl apply -f deploy/gitops/root.yaml` to turn syncing back on.

**Infrastructure.** Revert the Terraform change, read the new plan, then apply it. Stop if the plan replaces the cluster, Redis or Key Vault. Earlier state versions are kept in the storage account for 30 days.

## When something breaks

| Symptom | Check |
|---|---|
| Site down | `kubectl get pods,gateway,httproute -n prod`, then `kubectl logs -n prod deploy/public-approuting-istio` |
| Carts fail but every pod is healthy | `cartservice` reports healthy even without Redis. Look at `kubectl logs -n prod deploy/cartservice` and the Redis instance in the Azure portal. |
| No certificate | `kubectl describe certificate,challenge -n prod`. The DNS name must point at the public address, and port 80 must be reachable. |
| Pod stuck in `ContainerCreating` | `kubectl describe pod`. Usually a Key Vault secret is missing or its identity has no access. |
| Release not appearing | Jenkins job log, then the open pull request, then `kubectl get applications -n argocd` |
| Jenkins not starting | On the VM: `sudo cloud-init status --long`, `sudo tail -50 /var/log/cloud-init-output.log`, `systemctl status jenkins-secrets jenkins` |
| No alert emails | `kubectl logs -n monitoring -l app.kubernetes.io/name=alertmanager` |

## Maintenance

- **Kubernetes:** patches install on Sundays from 02:00 IST. Version 1.36 is supported until June 2027. To move up a minor version, change `kubernetes_version`, remove it from `ignore_changes` in `aks.tf`, then plan and apply.
- **Redis password:** after regenerating the key, run `terraform apply`, then `kubectl rollout restart deployment/cartservice -n prod`.
- **GitHub token:** replace `github-credentials` in Key Vault before it expires. Jenkins reads it on every run.
- **Your own domain:** set `domain`, apply, and enter the `dns_name_servers` output at your registrar. Then regenerate `values-infra.yaml` and merge it.
- **Old images:** the registry does not clean itself up. Delete unused ones now and then, but never a digest listed in `images-prod.yaml` or one you may roll back to.

## Remove everything

This deletes prod, all carts, logs and build history for good.
```bash
kubectl delete application root -n argocd
kubectl delete gateway --all -n dev && kubectl delete gateway --all -n prod
terraform -chdir=deploy/infra destroy
```
The state storage group `rg-boutique-tfstate` stays, because it is locked. Key Vault keeps its name reserved for 30 days.

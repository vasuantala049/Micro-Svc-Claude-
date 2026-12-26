# Prod architecture

Drawn from `deploy/deployment-spec.yaml` and the files under `deploy/`.

## Runtime

```mermaid
flowchart TB
  users([Shoppers]) -->|HTTPS 443| lb
  admins([Admins, approved IPs only])

  subgraph azure[Azure Central India: rg-boutique]
    lb[Load balancer<br/>static public IP]

    subgraph vnet[Virtual network 10.20.0.0/16]
      subgraph aks[AKS Standard, 2 to 4 D4as_v5 nodes]
        subgraph prod[Namespace prod: 2 to 5 replicas per service]
          gw[Gateway<br/>TLS from Let's Encrypt]
          fe[frontend :8080]
          co[checkoutservice :5050]
          ca[cartservice :7070]
          pc[productcatalogservice :3550]
          sh[shippingservice :50051]
          cu[currencyservice :7000]
          re[recommendationservice :8080]
          ad[adservice :9555]
          pa[paymentservice :50051]
          em[emailservice :8080]
        end
        dev[Namespace dev<br/>same services, own gateway and address, Redis container<br/>off at night]
        mon[Namespace monitoring<br/>Prometheus, Alertmanager, Grafana, Loki, Alloy]
        argo[Namespace argocd<br/>Argo CD]
        cm[Namespace cert-manager]
      end
      pe[Private endpoint]
      jenkins[Jenkins VM<br/>B2as_v2]
    end

    redis[(Azure Managed Redis B0<br/>primary and replica)]
    kv[Key Vault]
    acr[Container Registry]
    am[Azure Monitor<br/>uptime, Redis and budget alerts]
  end

  lb --> gw --> fe
  fe --> co & ca & pc & sh & cu & re & ad
  co --> ca & pc & sh & cu & pa & em
  re --> pc
  ca -->|TLS 10000| pe --> redis

  kv -.->|Redis connection string<br/>workload identity| ca
  kv -.->|SMTP and Grafana logins| mon
  acr -.->|images by digest| aks
  mon -->|email| owner([Owner])
  am -->|email| owner
  am -.->|HTTPS check| lb
  admins -->|Kubernetes API, port-forward| aks
  admins -->|SSH tunnel| jenkins
```

Network policies block all other traffic between pods, including anything between `dev` and `prod`.

## Delivery

```mermaid
flowchart LR
  devs([Developer]) -->|merge pull request| main[GitHub main]
  main -->|polled every 2 min| j[Jenkins<br/>test, build, scan]
  j -->|push image| acr[Container Registry]
  j -->|commit images-dev.yaml| main
  j -->|open pull request<br/>images-prod.yaml| pr[Promotion pull request]
  pr -->|owner approves and merges| main
  main -->|watched by| argo[Argo CD]
  argo -->|automatic| d[dev]
  argo -->|after the merge| p[prod]
```

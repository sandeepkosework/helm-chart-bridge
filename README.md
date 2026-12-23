# livekit-stack Helm chart

Kubernetes port of the docker-compose LiveKit voice-agent stack.

## Install

```bash
kubectl create namespace livekit-stg
kubectl -n livekit-stg create secret docker-registry ocir-pull-secret \
  --docker-server=iad.ocir.io --docker-username='<tenancy>/<user>' --docker-password='<auth-token>'
kubectl -n livekit-stg create secret tls qraie-ai-tls --cert=qraie.ai.crt --key=qraie.ai.key
kubectl label node <media-node> livekit/media=true

cp secrets.example.yaml secrets.stg.yaml   # fill in, never commit
helm upgrade --install livekit . -n livekit-stg -f values-stg.yaml -f secrets.stg.yaml
```

Service names are fixed (`livekit-server`, `redis`, `coturn`, …) because the apps resolve them by name.
Install only **one release per namespace**.

## Compose → Kubernetes mapping

| Compose service | Kubernetes object(s) | Notes |
|---|---|---|
| nginx-proxy | `Ingress` (ingress.yaml) | **Not deployed.** The cluster's existing ingress-nginx (class `nginx`) serves it. `VIRTUAL_HOST` → `domains.*` |
| coturn | Deployment + Service, `hostNetwork` | Password comes from Secret `coturn-credentials`. Certificate from a TLS Secret |
| mongodb | **Not deployed** | Runs on an external machine; connection string in `app.mongoUri` (secret) |
| redis | StatefulSet + PVC + Service | `appendonly yes` |
| livekit-server | Deployment, `hostNetwork` + Service | Config in Secret `livekit-configs/livekit.yaml` |
| egress | Deployment + Service | `SYS_ADMIN` capability; `/out` → PVC `recordings` |
| livekit-api | Deployment + Service + Ingress host | `/health` probes |
| livekit-sip | Deployment, `hostNetwork` + Service | Config in `livekit-configs/sip.yaml` |
| livekit-agent | Deployment + Service (metrics) | An init container waits for the API (replaces `depends_on: service_healthy`) |
| prometheus | Deployment + ConfigMap + PVC + Service | Scrape config in a real ConfigMap (no `printf` trick) |
| `./recordings`, `./transcripts` | PVCs `recordings`, `transcripts` | ReadWriteMany. `helm.sh/resource-policy: keep` |
| `.env` | Secret `app-env` (`envFrom`) | From `app.env`, or `app.existingEnvSecret` |
| `/vault/secrets` | hostPath / Vault injector / none | `app.vault.mode` |

## Files

| File | Purpose |
|---|---|
| `Chart.yaml` | Chart metadata (name, version 0.1.0, appVersion) |
| `values.yaml` | All defaults. Every component can be switched on or off with `<component>.enabled`. No secrets |
| `values-stg.yaml` | Staging overrides: domains, node IPs, pull secret, node selector, Vault mode |
| `secrets.example.yaml` | Template for the uncommitted secrets file (API key/secret, TURN, Mongo URI, `.env`) |
| `.helmignore` | Keeps `secrets.*.yaml` out of packaged charts |
| `templates/_helpers.tpl` | Labels, image, common pod fields, hostNetwork + DNS policy, Redis address |
| `templates/_app.tpl` | Env, volumes and annotations shared by livekit-api and livekit-agent |
| `templates/secret-configs.yaml` | `livekit.yaml`, `egress.yaml`, `sip.yaml` and the API key/secret |
| `templates/secret-app-env.yaml` | The `.env` replacement, plus `MONGO_URI` and the Twilio termination credentials |
| `templates/secret-turn.yaml` | Coturn `user:password` |
| `templates/livekit-server.yaml` | Deployment + Service (7880 http, 7881 tcp, 6789 metrics) |
| `templates/egress.yaml` | Deployment + Service (9091 metrics) |
| `templates/livekit-sip.yaml` | Deployment + Service (5060 udp/tcp, 9092 metrics) |
| `templates/coturn.yaml` | Deployment + Service (3478, 5349) |
| `templates/redis.yaml` | StatefulSet + Service |
| `templates/livekit-api.yaml` | Deployment + Service (8000) |
| `templates/livekit-agent.yaml` | Deployment + Service (9100 metrics) + wait-for-api init container |
| `templates/pvc.yaml` | `recordings` and `transcripts` PVCs |
| `templates/prometheus-config.yaml` | Scrape-config ConfigMap (built from the enabled components) |
| `templates/prometheus.yaml` | Deployment + PVC + Service (9090, `/prometheus/`) |
| `templates/ingress.yaml` | Two hosts with TLS, WebSocket timeouts, optional cert-manager |
| `templates/NOTES.txt` | Post-install summary, including the firewall ports to open |

## Things that differ from compose

- `VIRTUAL_HOST`/`VIRTUAL_PORT` are no longer used (Ingress replaces them).
- nginx-proxy and MongoDB are not part of the chart: the cluster's ingress-nginx and an external MongoDB are used.
- Secrets are no longer inline. Pass them from `secrets.<env>.yaml` (or use an existing Secret).
- `LIVEKIT_API_KEY`/`LIVEKIT_API_SECRET` are injected into the API and agent from the same values the server uses (`app.injectLivekitKeys`).
- The coturn TLS certificate is read from a Kubernetes TLS Secret (`tls.crt`/`tls.key`) instead of host paths.

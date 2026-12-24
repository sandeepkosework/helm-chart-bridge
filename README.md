# livekit-stack Helm chart

Kubernetes port of the docker-compose LiveKit voice-agent stack (livekit-server, egress, SIP, coturn,
redis, livekit-api, livekit-agent, prometheus). MongoDB is external and is not deployed by this chart.

Service names are fixed (`livekit-server`, `redis`, `coturn`, ...) because the apps resolve them by name.
Install only **one release per namespace**.

## Install on the spoke cluster (manual `helm`, no Argo CD)

All pods run on the spoke worker (`stg-spoke-worker-01`); the ingress is the same ingress-nginx / MetalLB
address the bridge tenants use. No secret value is stored in the chart or in `values-spoke.yaml`.

```bash
# 1. namespace
kubectl create namespace livekit-stg

# 2. copy the OCIR pull secret and the TLS certificate that already exist in the cluster
#    (names/namespaces: kubectl get secret -A | grep -iE "ocir|tls")
kubectl -n <src-ns> get secret ocir-regcred -o json \
  | jq 'del(.metadata.namespace,.metadata.resourceVersion,.metadata.uid,.metadata.creationTimestamp,.metadata.ownerReferences,.metadata.managedFields,.metadata.annotations,.metadata.labels)' \
  | kubectl -n livekit-stg apply -f -
# same for the certificate secret; its name must match ingress.tls.secretName in values-spoke.yaml

# 3. the two Secrets (read by the pods as env; the init containers also build the server/egress/sip
#    config files from the first one)
kubectl -n livekit-stg create secret generic livekit-credentials \
  --from-literal=LIVEKIT_API_KEY='...' --from-literal=LIVEKIT_API_SECRET='...' \
  --from-literal=TURN_USERNAME='...'   --from-literal=TURN_PASSWORD='...'

# the three /vault/secrets files the api and agent read (bridge-ctlops-config.json, gemini-config.json,
# livekit-config.json): one Secret, one key per file
kubectl -n livekit-stg create secret generic livekit-vault-files --from-file=<dir with the three .json files>

kubectl -n livekit-stg create secret generic app-env \
  --from-env-file=.env \
  --from-literal=MONGO_URI='mongodb://livekit:<password>@192.168.85.205:27017/agent_configs?authSource=agent_configs' \
  --from-literal=TWILIO_TERMINATION_USER='...' --from-literal=TWILIO_TERMINATION_PASS='...'

# 4. install
helm upgrade --install livekit . -n livekit-stg -f values-spoke.yaml
kubectl -n livekit-stg get pods,svc,ingress,pvc
```

Secret values must not contain `"` or `\` (they are written inside a YAML double-quoted string in the
rendered config files). `/ & | $ #` are fine. After changing a Secret, restart the pods:
`kubectl -n livekit-stg rollout restart deploy`.

MongoDB on the shared DB host (run on that host; it asks for the root password, then for the new user's):

```bash
docker exec -it mongo1 mongosh -u root --authenticationDatabase admin --quiet --eval \
  'db.getSiblingDB("agent_configs").createUser({user:"livekit", pwd:passwordPrompt(), roles:[{role:"readWrite", db:"agent_configs"}]}); db.getSiblingDB("agent_configs").createCollection("init")'
```

### Networking

- **Signalling and API** go through the ingress (HTTPS/WSS on 443) to `domains.livekit` and `domains.api`;
  both names need a DNS record pointing at the ingress address.
- **Media does not use the ingress.** livekit-server, SIP and coturn use `hostNetwork` on the worker, so these
  ports must be reachable on that node: `7881/tcp`, `50100-50200/udp` (server), `5060/udp+tcp` and
  `50201-50400/udp` (SIP), `3478/udp+tcp`, `5349/tcp` and `49152-49200/udp` (TURN).
- **Inside the LAN/VPN nothing else is needed:** the node's own IP is advertised (`--node-ip=$(HOST_IP)`),
  and coturn relays on it.
- **For outside callers** a public IP must forward those ports to the node. Then set
  `livekitServer.rtc.nodeIP` to the public IP, `coturn.externalIP` to `<public IP>/<node IP>`, and
  `sip.useExternalIP`/the SIP address as needed.

## Install with a values file (the older route, e.g. for another cluster)

Leave `credentials.existingSecret` empty and pass the secrets from an uncommitted file
(`secrets.example.yaml`); the chart then renders the `livekit-credentials` Secret itself.

```bash
helm upgrade --install livekit . -n livekit-stg -f values-stg.yaml -f secrets.stg.yaml
```

`values-stg.yaml` still describes the original compose host (its node and public IPs), not the spoke.

## Compose to Kubernetes mapping

| Compose service | Kubernetes object(s) | Notes |
|---|---|---|
| nginx-proxy | `Ingress` (ingress.yaml) | The cluster's ingress-nginx (class `nginx`) serves it. `VIRTUAL_HOST` becomes `domains.*` |
| coturn | Deployment + Service, `hostNetwork` | Credentials from the credentials Secret. Certificate from a TLS Secret. Relay IP defaults to the node IP |
| mongodb | **Not deployed** | External; connection string `MONGO_URI` in the `app-env` Secret |
| redis | StatefulSet + PVC + Service | `appendonly yes` |
| livekit-server | Deployment, `hostNetwork` + Service | Config built by an init container from `livekit-config-templates` + the credentials Secret |
| egress | Deployment + Service | `SYS_ADMIN` capability; `/out` is PVC `recordings` |
| livekit-api | Deployment + Service + Ingress host | `/health` probes |
| livekit-sip | Deployment, `hostNetwork` + Service | Same config rendering |
| livekit-agent | Deployment + Service (metrics) | An init container waits for the API |
| prometheus | Deployment + ConfigMap + PVC + Service | Scrape config in a ConfigMap |
| `./recordings`, `./transcripts` | PVCs `recordings`, `transcripts` | `helm.sh/resource-policy: keep` |
| `.env` | Secret `app-env` (`envFrom`) | You create it (`app.existingEnvSecret`), or the chart renders it from `app.env` |
| `/vault/secrets` | hostPath / Vault injector / none | `app.vault.mode` |

## Files

| File | Purpose |
|---|---|
| `Chart.yaml` | Chart metadata |
| `values.yaml` | All defaults. Every component can be switched with `<component>.enabled`. No secrets |
| `values-spoke.yaml` | Spoke cluster: Longhorn, one worker node, hostnames, existing Secrets |
| `values-stg.yaml` | Old staging overrides for the compose host (kept for reference) |
| `secrets.example.yaml` | Template for the older "values file" secrets route |
| `templates/_helpers.tpl` | Labels, image, pod fields, credentials/env helpers, the config-render init container |
| `templates/_app.tpl` | Env, volumes and annotations shared by livekit-api and livekit-agent |
| `templates/configmap-configs.yaml` | `livekit.yaml`, `egress.yaml`, `sip.yaml` templates with `@@TOKEN@@` placeholders only |
| `templates/secret-credentials.yaml` | Renders `livekit-credentials` only when `credentials.existingSecret` is empty |
| `templates/secret-app-env.yaml` | Renders `app-env` only when `app.existingEnvSecret` is empty |
| `templates/livekit-*.yaml`, `egress.yaml`, `coturn.yaml`, `redis.yaml` | The workloads and their Services |
| `templates/pvc.yaml` | `recordings` and `transcripts` PVCs |
| `templates/prometheus*.yaml` | Prometheus and its scrape-config ConfigMap |
| `templates/ingress.yaml` | Two hosts with TLS, WebSocket timeouts, optional cert-manager |
| `templates/NOTES.txt` | Post-install summary, including the ports to open |

# Zero-Trust Kubernetes Network

**Most modern applications are not one big program any more. They are split into many small
services that run in containers, and Kubernetes is used to start them, connect them and keep them
running. This makes the network inside the cluster very important, because the services are always
talking to each other.
The problem is that, by default, a Kubernetes cluster has a flat and open network. Any pod can send
traffic to any other pod. In this project I will build a small Kubernetes cluster on my own laptop
using Docker and kind, run a demo shop application on it, and show how open the network really
is. Then I will fix it using zero-trust rules in Cilium, so that every service can talk only to the
services it actually needs. I will use Hubble to watch the traffic live and prove that the rules work.**

| | |
|---|---|
| **name** | Syed Aqdas Munir |
| **Cluster runtime** | k3d (Docker-based local K8s) |
| **CNI** | Cilium 1.15 (Calico as fallback) |
| **Observability** | Hubble relay + UI |
| **Host OS** | WSL2 on Windows |

---

## What This Demonstrates

The project walks through three progressive security states of the same workload:

| Stage | Setup | Attacker outcome |
|---|---|---|
| 1 — Flat Docker | Default bridge network | Full access to all containers |
| 2 — K8s default-allow | k3d cluster, no policy | Full east-west access inside cluster |
| 3 — Zero Trust | Cilium + default-deny + explicit allow | All attacker paths blocked; only declared flows pass |

The core claim: a default-deny policy that uses **label-based selectors** (not fragile IPs) eliminates lateral movement even from a pod already running inside the cluster.

---

## Architecture

```mermaid
flowchart TD
    subgraph Host["WSL2 Host"]
        subgraph k3d["k3d cluster: zt-demo"]
            subgraph CP["server-0 (control plane)"]
                APIServer["kube-apiserver :6443"]
                CoreDNS["CoreDNS :53"]
                HubbleRelay["hubble-relay"]
            end

            subgraph W1["agent-0"]
                subgraph demo["namespace: demo"]
                    FE["frontend pod"]
                    BE["backend pod"]
                    DB["database pod"]
                end
                CiliumA["Cilium agent\n(eBPF enforcement)"]
            end

            subgraph W2["agent-1"]
                subgraph att["namespace: attacker"]
                    ATK["attacker pod\n(nmap · curl · nc)"]
                end
                CiliumB["Cilium agent\n(eBPF enforcement)"]
            end

            Ingress["NGINX Ingress\n:8080 → frontend"]
        end
    end

    ATK -- "DENY (all paths blocked)" --> BE
    ATK -- "DENY" --> DB
    ATK -- "DENY" --> APIServer
    FE -- "ALLOW :8080" --> BE
    BE -- "ALLOW :5432" --> DB
    FE -- "ALLOW UDP:53" --> CoreDNS
    HubbleRelay -. "flow visibility" .-> CiliumA
    HubbleRelay -. "flow visibility" .-> CiliumB
```

**CIDRs**
- Pod CIDR: `10.42.0.0/16`
- Service CIDR: `10.43.0.0/12`

---

## Prerequisites

| Tool | Version tested | Install |
|---|---|---|
| Docker (WSL2) | 24.x | `sudo apt install docker.io` |
| k3d | 5.6.x | `curl -s https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh \| bash` |
| kubectl | 1.29.x | `sudo apt install kubectl` |
| Helm | 3.14.x | `curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 \| bash` |
| Cilium CLI | 0.15.x | [github.com/cilium/cilium-cli/releases](https://github.com/cilium/cilium-cli/releases) |
| Hubble CLI | 0.13.x | [github.com/cilium/hubble/releases](https://github.com/cilium/hubble/releases) |
| Python | 3.11+ | `sudo apt install python3 python3-pip` |

**Minimum host resources:** 6 GB RAM free · 20 GB disk free

---

## Quick Start

```bash
# 1. Clone
git clone https://github.com/<your-username>/Zero_Trust_Kubernetes_Network.git
cd Zero_Trust_Kubernetes_Network

# 2. Install Python dependencies
pip install -r requirements.txt

# 3. Create the cluster (Flannel disabled so Cilium owns the data plane)
k3d cluster create zt-demo --config cluster/k3d-config.yaml

# 4. Install Cilium + Hubble
helm repo add cilium https://helm.cilium.io/ && helm repo update
helm install cilium cilium/cilium --version 1.15.3 \
  --namespace kube-system \
  --set kubeProxyReplacement=strict \
  --set k8sServiceHost=$(kubectl get node -o jsonpath='{.items[0].status.addresses[0].address}') \
  --set k8sServicePort=6443 \
  --set hubble.relay.enabled=true \
  --set hubble.ui.enabled=true

# 5. Deploy demo app
kubectl apply -f app/

# 6. Apply zero-trust policies
kubectl apply -f policies/

# Full teardown and rebuild
k3d cluster delete zt-demo
bash scripts/setup.sh
```

---

## Repository Layout

```
.
├── app/                    Kubernetes manifests for the demo application
│   ├── namespace.yaml
│   ├── podinfo-deployment.yaml
│   ├── podinfo-service.yaml
│   └── ingress.yaml
│
├── attacker/               Attacker image and pod manifest
│   ├── Dockerfile
│   ├── attacker-pod.yaml
│   └── before-logs/        Raw command output from pre-policy attack runs
│
├── cluster/                k3d cluster config and CIDR reference
│   ├── k3d-config.yaml
│   └── cidrs.md
│
├── docker-lab/             Phase 1 Docker networking experiments
│   ├── commands.md         Every command run, in order
│   └── network-inspect.json
│
├── docs/                   Project report PDF and architecture diagram
│
├── policies/               CiliumNetworkPolicy YAMLs (applied in numeric order)
│   ├── 00-default-deny.yaml
│   ├── 01-allow-dns.yaml
│   ├── 02-allow-frontend-backend.yaml
│   ├── 03-allow-backend-db.yaml
│   └── 04-layer7-http.yaml
│
├── screenshots/            PNG screenshots organised by phase
│
├── scripts/
│   └── setup.sh            Full cluster create → Cilium → app → policies
│
├── README.md               This file
├── requirements.txt        Python dependencies
└── cn_project_checklist.md Week-by-week task tracking
```

---

## Phase 1 — Docker Networking Baseline

The goal is to demonstrate that Docker's default bridge provides **no isolation**: every container on the same network reaches every other container on any port.

```bash
# Default bridge — IP reachability works, name DNS does not
docker run -d --name c1 nginx:alpine
docker run -d --name c2 alpine sleep 3600
C1_IP=$(docker inspect -f '{{range.NetworkSettings.Networks}}{{.IPAddress}}{{end}}' c1)
docker exec c2 wget -qO- http://$C1_IP   # ✅ works
docker exec c2 ping c1                   # ❌ fails — "bad address"

# Custom bridge — name DNS works
docker network create demo-net
docker run -d --name c3 --network demo-net nginx:alpine
docker run -d --name c4 --network demo-net alpine sleep 3600
docker exec c4 ping c3                   # ✅ resolves and replies

# Inspect and save
docker network inspect demo-net | tee docker-lab/network-inspect.json
```

Screenshots → `screenshots/phase1-*.png`
Commands log → `docker-lab/commands.md`

---

## Phase 2 — k3d Cluster and Demo App

### k3d config (`cluster/k3d-config.yaml`)

```yaml
apiVersion: k3d.io/v1alpha5
kind: Simple
metadata:
  name: zt-demo
servers: 1
agents: 2
network: k3d-zt-demo
options:
  k3d:
    wait: true
  k3s:
    extraArgs:
      - arg: "--flannel-backend=none"       # disable Flannel; Cilium takes over
        nodeFilters: ["server:*"]
      - arg: "--disable-network-policy"
        nodeFilters: ["server:*"]
      - arg: "--cluster-cidr=10.42.0.0/16"
        nodeFilters: ["server:*"]
      - arg: "--service-cidr=10.43.0.0/12"
        nodeFilters: ["server:*"]
ports:
  - port: "8080:80"                        # Ingress host port
    nodeFilters: ["loadbalancer"]
```

### Deploy podinfo

```bash
kubectl create namespace demo
kubectl apply -n demo -f app/

# Scale to show load balancing
kubectl scale deployment podinfo -n demo --replicas=3
for i in $(seq 1 6); do curl -s http://localhost:8080 | grep '"hostname"'; done
```

---

## Phase 3 — Attacker Demo (Before Zero Trust)

Build the attacker image and import it directly into k3d (no registry push needed):

```bash
docker build -t attacker:latest attacker/
k3d image import attacker:latest -c zt-demo
kubectl apply -f attacker/attacker-pod.yaml
```

From inside the attacker pod, **all of these succeed** before any policy is applied:

```bash
POD=$(kubectl get pod -n attacker -l app=attacker -o jsonpath='{.items[0].metadata.name}')

# Service CIDR scan
kubectl exec -n attacker $POD -- nmap -sV --open 10.43.0.0/12

# Lateral movement to demo backend
kubectl exec -n attacker $POD -- curl -s http://podinfo.demo.svc.cluster.local:9898

# Kubernetes API server
kubectl exec -n attacker $POD -- curl -sk https://kubernetes.default.svc:443/api
```

Save all output to `attacker/before-logs/` — these are your "before" proof screenshots.

---

## Phase 4 — Cilium and Hubble

After installing Cilium (see Quick Start), verify:

```bash
cilium status                # all components ✅
cilium connectivity test     # end-to-end built-in test suite
hubble status                # relay Healthy
cilium hubble ui             # opens browser at http://localhost:12000
```

**WSL2 troubleshooting:**
- If `cilium status` reports BPF masquerade errors, add `--set bpf.masquerade=false` and re-install.
- If `kubeProxyReplacement=strict` causes crashes, change to `kubeProxyReplacement=disabled` and note it in the report.
- If Cilium fails after two attempts, switch to Calico (`kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/v3.27.0/manifests/calico.yaml`) and skip the L7 rule.

---

## Phase 5 — Zero-Trust Policies

Policies are applied in numeric order. Each YAML has a comment block explaining its purpose.

| File | Purpose |
|---|---|
| `00-default-deny.yaml` | Deny all ingress + egress in `demo` namespace |
| `01-allow-dns.yaml` | Allow egress UDP/TCP 53 → `kube-dns` |
| `02-allow-frontend-backend.yaml` | Allow `frontend` → `backend` on port 8080 |
| `03-allow-backend-db.yaml` | Allow `backend` → `database` on port 5432 |
| `04-layer7-http.yaml` | Allow only `GET /api/products` on backend (Cilium L7) |

```bash
# Apply all at once
kubectl apply -f policies/

# Watch Hubble as you apply each one
hubble observe --follow --verdict DROPPED
```

---

## Connectivity Test Matrix

Fill in the **Verified** column after running the attacker commands post-policy.

| Source | Destination | Port | Expected | Verified |
|---|---|---|---|---|
| `frontend` | `backend` | 8080 | ✅ ALLOW | [ ] |
| `frontend` | `database` | 5432 | ❌ DENY | [ ] |
| `attacker` | `frontend` | 80 | ❌ DENY | [ ] |
| `attacker` | `backend` | 8080 | ❌ DENY | [ ] |
| `attacker` | `kube-apiserver` | 6443 | ❌ DENY | [ ] |
| `backend` | `database` | 5432 | ✅ ALLOW | [ ] |
| any pod | `kube-dns` | 53/UDP | ✅ ALLOW | [ ] |

Export Hubble evidence:
```bash
hubble observe --verdict DROPPED --last 200 --output json > screenshots/hubble-dropped.json
hubble observe --verdict FORWARDED --last 200 --output json > screenshots/hubble-forwarded.json
```

---

## Observability

```bash
# Live flow watch
hubble observe --follow

# Dropped flows only
hubble observe --verdict DROPPED

# Filter by namespace
hubble observe --namespace demo --follow

# Hubble UI (browser)
cilium hubble ui
```

If Prometheus + Grafana are installed, import the Cilium dashboard (Grafana ID: **`15513`**) to graph:
- `cilium_drop_count_total` — packets dropped by policy
- `cilium_forward_count_total` — packets forwarded

---

## Known Limitations

| Limitation | Why it matters |
|---|---|
| Single-machine cluster (k3d) | Does not reflect production multi-node network topology or inter-node encryption |
| Simulated attacker is an internal pod | Real intrusions start from outside the cluster; this only models lateral movement after initial compromise |
| No mTLS between services | Cilium transparent encryption (`WireGuard` mode) is not enabled — traffic is unencrypted on the wire |
| No RBAC or Pod Security Admission | Focus is on network policy; service account permissions and pod privilege levels are not restricted |
| WSL2 kernel limitations | Some eBPF features require a newer kernel than WSL2's default; `bpf.masquerade` may need to be disabled |
| Layer 7 policy requires Cilium | Calico fallback cannot enforce HTTP method/path rules |

---

## Reproducing from Scratch

```bash
# Full teardown
k3d cluster delete zt-demo

# Full rebuild (create cluster → Cilium → app → policies)
bash scripts/setup.sh
```

`scripts/setup.sh` runs every step in order and exits on the first failure. After it completes, run `cilium connectivity test` to confirm the cluster is healthy.

---

## References

- [Cilium Network Policy docs](https://docs.cilium.io/en/stable/security/policy/)
- [Cilium Layer 7 HTTP policy](https://docs.cilium.io/en/stable/security/policy/language/#http)
- [Hubble observability](https://docs.cilium.io/en/stable/observability/hubble/)
- [k3d documentation](https://k3d.io/stable/)
- [NIST SP 800-207 — Zero Trust Architecture](https://doi.org/10.6028/NIST.SP.800-207)
- [Kubernetes Network Policies](https://kubernetes.io/docs/concepts/services-networking/network-policies/)
- [CiliumNetworkPolicy CRD reference](https://docs.cilium.io/en/stable/security/policy/kubernetes/)

# Zero-Trust Kubernetes Network Project — Checklist

> Tool chain: **k3d** (cluster) · **Cilium** (CNI + policy) · **Hubble** (observability) · **Helm** · **kubectl** · **Python 3.11+**
> Fallback CNI: **Calico** if Cilium fails on your WSL2 kernel.

---

## Phase 0 — Setup and Tooling

- [x] Proofread the proposal PDF (name, registration number, date, Sir Ahsan Naseer on the cover)
- [x] Submit the proposal on Microsoft Teams before the end of the week
- [x] Check Docker works in WSL2: `docker --version` and `docker compose version`
- [x] Check free RAM (aim for ≥ 6 GB) and free disk (aim for ≥ 20 GB)
- [x] Install **k3d** in WSL2: `curl -s https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash`
- [x] Install **kubectl**: `sudo apt install kubectl` or via the official binary
- [x] Install **Helm 3**: `curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash`
- [x] Install **Cilium CLI**: download from `github.com/cilium/cilium-cli/releases` and place in `PATH`
- [x] Install **Hubble CLI**: download from `github.com/cilium/hubble/releases` and place in `PATH`
- [x] Install Python deps: `pip install -r requirements.txt`
- [x] Create the GitHub repo with folders: `docker-lab/`, `cluster/`, `app/`, `policies/`, `attacker/`, `docs/`, `screenshots/` (`.gitkeep` used)
- [x] Add a `.gitignore` (at minimum: `kubeconfig`, `*.log`, `*.json` test outputs, `__pycache__/`)
- [x] Start pulling big images early (slow connection): k3d node image, Cilium images, demo app images

---

## Week 1 — Docker Networking Baseline

**Goal:** establish the "flat network, no isolation" baseline for the report comparison.

- [x] Run two containers on the **default bridge** and connect them by IP
  - `docker run -d --name zt-c1 nginx:alpine`
  - `docker run -d --name zt-c2 alpine sleep 3600`
  - `docker exec zt-c2 wget -qO- http://172.17.0.3` — ✅ nginx HTML returned
- [x] Show that the default bridge has **no container-name DNS**
  - `docker exec zt-c2 ping -c 2 zt-c1` — ✅ "ping: bad address 'zt-c1'"
- [x] Create a **custom bridge** and show containers finding each other by name
  - `docker network create demo-net` — subnet 172.19.0.0/16
  - Ran zt-n1 and zt-n2 with `--network demo-net`
  - `docker exec zt-n2 ping -c 3 zt-n1` — ✅ 0% packet loss, resolved by name
- [x] Try port mapping (`-p 8888:80`) and confirm the host port reaches the container
  - `docker run -d --name zt-pm -p 8888:80 nginx:alpine` — ✅ nginx HTML on localhost:8888
- [x] Inspect subnet and gateway: `docker network inspect demo-net` — saved to `docker-lab/network-inspect.json`
  - Subnet: 172.19.0.0/16 · Gateway: 172.19.0.1
- [ ] Capture a TCP handshake and an HTTP request with `tcpdump` or Wireshark
- [x] Show that every container on one network can reach every other (the flat "before" picture)
- [x] **Log every command as you run it** to `docker-lab/commands.md` — ✅ saved
- [ ] Save all screenshots to `screenshots/phase1-*.png`

---

## Week 2 — k3d Cluster and Demo App

**Goal:** a running multi-node cluster with a reachable demo app.

### Cluster

- [ ] Write `cluster/k3d-config.yaml` with these critical fields:
  - `disableDefaultCNI: true` (removes Flannel so Cilium can own the data plane)
  - `podCIDR: "10.42.0.0/16"` and `serviceCIDR: "10.43.0.0/12"`
  - 1 server + 2 agents
  - At least one `extraPortMapping` for Ingress (e.g. host `8080` → container `30080`)
- [ ] Create the cluster: `k3d cluster create zt-demo --config cluster/k3d-config.yaml`
- [ ] Check all nodes are `Ready`: `kubectl get nodes -o wide`
- [ ] Confirm nodes appear as containers: `docker ps | grep k3d-zt-demo`
- [ ] Note the pod CIDR and service CIDR shown in the config — record in `cluster/cidrs.md`

### Demo App

- [ ] Deploy **podinfo** in its own namespace (`demo`):
  - `kubectl create namespace demo`
  - `kubectl apply -n demo -f app/podinfo-deployment.yaml`
  - `kubectl apply -n demo -f app/podinfo-service.yaml`
- [ ] Expose first as **ClusterIP**, then as **NodePort** — screenshot both
- [ ] Install **NGINX Ingress** (k3d-compatible): `kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/controller-v1.9.6/deploy/static/provider/cloud/deploy.yaml`
- [ ] Create an Ingress rule that routes by host or path to podinfo
- [ ] Show **load balancing** across replicas: scale to 3 replicas, hit the endpoint repeatedly, confirm different pod names in responses
- [ ] Show **service discovery** via CoreDNS: `kubectl exec -n demo deploy/podinfo -- nslookup podinfo.demo.svc.cluster.local`
- [ ] Save screenshots and YAML files in their respective folders

---

## Week 3 — Attacker Pod and "Before" Proof

**Goal:** document exactly what an attacker can do when no network policy exists.

- [ ] Write `attacker/Dockerfile`:
  ```dockerfile
  FROM alpine:3.19
  RUN apk add --no-cache nmap curl netcat-openbsd
  CMD ["sleep", "infinity"]
  ```
- [ ] Build and **import** into k3d (no registry push needed):
  - `docker build -t attacker:latest attacker/`
  - `k3d image import attacker:latest -c zt-demo`
- [ ] Write `attacker/attacker-pod.yaml` and deploy in an `attacker` namespace
- [ ] From inside the attacker pod, run and **save output** to `attacker/before-logs/`:
  - Scan the service CIDR: `nmap -sV 10.43.0.0/12`
  - Curl the demo backend directly: `curl http://podinfo.demo.svc.cluster.local:9898`
  - Curl the Kubernetes API server: `curl -k https://kubernetes.default.svc:443`
  - Run netcat against the database port if present
- [ ] Screenshot each successful connection — these are your **"before" proof**
- [ ] Write a one-paragraph summary in `attacker/before-logs/README.md` of what an attacker can reach and why this is dangerous

---

## Week 4 — Cilium and Hubble

**Goal:** replace the data plane with Cilium and confirm full observability.

### Install

- [ ] Add the Cilium Helm repo: `helm repo add cilium https://helm.cilium.io/ && helm repo update`
- [ ] Install Cilium with these flags (all required for k3d + WSL2):
  ```
  helm install cilium cilium/cilium --version 1.15.3 \
    --namespace kube-system \
    --set kubeProxyReplacement=strict \
    --set k8sServiceHost=$(kubectl get node -o jsonpath='{.items[0].status.addresses[0].address}') \
    --set k8sServicePort=6443 \
    --set hubble.relay.enabled=true \
    --set hubble.ui.enabled=true
  ```
- [ ] If `cilium status` shows BPF masquerade errors on WSL2, re-install adding `--set bpf.masquerade=false`
- [ ] If Cilium installation fails after two attempts on WSL2, **switch to Calico** and note the reason in the report — skip the Layer 7 rule (Calico does not support L7)

### Verify

- [ ] `cilium status` — all components should show green / `OK`
- [ ] `cilium connectivity test` — built-in end-to-end test suite; note any failures
- [ ] `kubectl get pods -n kube-system | grep cilium` — all pods `Running`
- [ ] Confirm the demo app still works after switching the network layer

### Hubble

- [ ] `hubble status` — relay should be `Healthy`
- [ ] Port-forward the Hubble UI: `cilium hubble ui` (opens browser at `http://localhost:12000`)
- [ ] `hubble observe --follow` — watch live flows between demo services
- [ ] Take a screenshot of Hubble showing **all-allow** traffic (before any policies)
- [ ] Export a baseline flow sample: `hubble observe --follow --last 100 --output json > screenshots/hubble-before-policy.json`

---

## Week 5 — Zero-Trust Policies

**Goal:** enforce least-privilege network access; prove the attacker is blocked.

### Apply policies in this order (each one is a separate YAML in `policies/`)

- [ ] `policies/00-default-deny.yaml` — deny **all** ingress and egress in the `demo` namespace
  - Confirm the app **breaks** (expected); note which flows Hubble shows as `DROPPED`
- [ ] `policies/01-allow-dns.yaml` — allow egress UDP/TCP port 53 to `kube-dns`
  - Confirm DNS resolution works again inside pods
- [ ] `policies/02-allow-frontend-backend.yaml` — allow `frontend` → `backend` on port 8080 (label-based selector, not IP)
- [ ] `policies/03-allow-backend-db.yaml` — allow `backend` → `database` on port 5432 (or the equivalent for podinfo)
- [ ] `policies/04-layer7-http.yaml` *(Cilium only)* — allow only `GET /api/products` on the backend; block all other methods and paths
  - Confirm `POST /api/products` returns `403` or is dropped

### Validate with the connectivity matrix (tick each row)

| Source | Destination | Port | Expected | Verified |
|---|---|---|---|---|
| `frontend` | `backend` | 8080 | ✅ ALLOW | [ ] |
| `frontend` | `database` | 5432 | ❌ DENY | [ ] |
| `attacker` | `frontend` | 80 | ❌ DENY | [ ] |
| `attacker` | `backend` | 8080 | ❌ DENY | [ ] |
| `attacker` | `kube-apiserver` | 6443 | ❌ DENY | [ ] |
| `backend` | `database` | 5432 | ✅ ALLOW | [ ] |
| any pod | `kube-dns` | 53/UDP | ✅ ALLOW | [ ] |

- [ ] Re-run the attacker commands from Week 3 — **all should fail**
- [ ] Export dropped flows: `hubble observe --verdict DROPPED --last 200 --output json > screenshots/hubble-dropped.json`
- [ ] Screenshot Hubble showing red/dropped flows for the attacker
- [ ] Screenshot Hubble showing allowed flows for legitimate app traffic
- [ ] Every YAML in `policies/` must have a **comment block** at the top explaining what it does and why

---

## Week 6 — Extras and Documentation

### Optional observability

- [ ] Install Prometheus + Grafana via kube-prometheus-stack Helm chart
- [ ] Import Cilium Grafana dashboard (ID `15513`)
- [ ] Graph `cilium_drop_count_total` vs `cilium_forward_count_total`
- [ ] Capture packets inside the cluster and compare with the Docker phase

### Documentation

- [ ] README is a living document — it should already exist from Week 2 as a skeleton; fill it in now
- [ ] `kubectl apply --dry-run=client -f policies/` — confirm all YAMLs are valid
- [ ] Lint policy YAMLs with `kube-linter lint policies/` or `kubeconform`
- [ ] Draw the final architecture diagram (see `docs/architecture.md` or embed in README)
  - Show: k3d nodes as containers, `demo` and `attacker` namespaces, Cilium enforcement points, Hubble relay, Ingress
- [ ] Write the report section comparing three stages: flat Docker, K8s default-allow, zero trust with Cilium
- [ ] Describe limitations honestly (see **Known Limitations** in README)
- [ ] Collect all screenshots into `screenshots/` with descriptive filenames
- [ ] Write `scripts/setup.sh` — a single script that creates the cluster, installs Cilium, deploys the app, and applies all policies (teardown: `k3d cluster delete zt-demo`)

---

## Final Week — Demo and Submission

- [ ] `cilium connectivity test` — one final run; all tests should pass
- [ ] `kubectl apply --dry-run=client -f app/ -f policies/` — no errors
- [ ] Script the **two-minute demo**:
  1. Start: attacker scans freely → backend is reachable
  2. Apply policies: `kubectl apply -f policies/`
  3. Re-run attacker: all connections blocked; Hubble shows red flows
  4. Show legitimate app traffic: still green in Hubble
- [ ] Rehearse the demo at least **twice** with the full cluster running
- [ ] Record a screen capture as a backup
- [ ] Practice answers to likely questions:
  - What is zero trust and why "never trust, always verify"?
  - Why default-deny instead of selective deny?
  - What is lateral movement and how do labels prevent it?
  - What is eBPF and why does Cilium use it instead of iptables?
  - What would you add in a real production cluster?
- [ ] Push final code to GitHub; confirm the repo opens cleanly and all YAMLs render
- [ ] Do **not** commit: kubeconfig, `*.log`, large JSON dumps, secrets of any kind
- [ ] Submit the report and repo link as the instructor requires

---

## If You Fall Behind

- [ ] Use **podinfo** instead of Online Boutique (much lighter, works with 2 GB RAM per node)
- [ ] Use a **single agent node** (`k3d cluster create zt-demo --agents 1`)
- [ ] Switch to **Calico** if Cilium fails; skip the Layer 7 rule and note the reason in the report
- [ ] Skip Prometheus and Grafana; use Hubble CLI flows as the only observability evidence
- [ ] The **before-and-after attack demo** is non-negotiable — it is the core of the project

---

## Verification Shortcuts

```bash
# Cluster health
kubectl get nodes -o wide
kubectl get pods -A

# Cilium health
cilium status
cilium connectivity test

# Hubble
hubble status
hubble observe --follow
hubble observe --verdict DROPPED

# Policy dry-run
kubectl apply --dry-run=client -f policies/

# Teardown and full rebuild
k3d cluster delete zt-demo
bash scripts/setup.sh
```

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
- [x] Install **kubectl**: via snap
- [x] Install **Helm 3**: via snap
- [x] Install **Cilium CLI**: v0.20.3 installed at `/usr/local/bin/cilium`
- [x] Install **Hubble CLI**: installed
- [x] Install Python deps: `pip install -r requirements.txt`
- [x] Create the GitHub repo with folders: `docker-lab/`, `cluster/`, `app/`, `policies/`, `attacker/`, `docs/`, `screenshots/` (`.gitkeep` used)
- [x] Add a `.gitignore`
- [x] Start pulling big images early: k3d, Cilium, Hubble, rancher/k3s all pulled

---

## Week 1 — Docker Networking Baseline

**Goal:** establish the "flat network, no isolation" baseline for the report comparison.

- [x] Run two containers on the **default bridge** and connect them by IP
  - `docker run -d --name zt-c1 nginx:alpine` + `docker run -d --name zt-c2 alpine sleep 3600`
  - `docker exec zt-c2 wget -qO- http://172.17.0.3` — ✅ nginx HTML returned
- [x] Show that the default bridge has **no container-name DNS**
  - `docker exec zt-c2 ping -c 2 zt-c1` — ✅ "ping: bad address 'zt-c1'"
- [x] Create a **custom bridge** and show containers finding each other by name
  - `docker network create demo-net` — subnet 172.19.0.0/16
  - `docker exec zt-n2 ping -c 3 zt-n1` — ✅ 0% packet loss, resolved by name
- [x] Try port mapping (`-p 8888:80`) and confirm the host port reaches the container — ✅ nginx HTML on localhost:8888
- [x] Inspect subnet and gateway: `docker network inspect demo-net` — saved to `docker-lab/network-inspect.json`
- [x] Show that every container on one network can reach every other (the flat "before" picture)
- [x] Log every command to `docker-lab/commands.md` — ✅ saved
- [ ] Capture a TCP handshake and an HTTP request with `tcpdump` or Wireshark ⚠️ skipped for now
- [ ] Save all screenshots to `screenshots/phase1-*.png` ⚠️ take these manually

---

## Week 2 — k3d Cluster and Demo App

**Goal:** a running multi-node cluster with a reachable demo app.

### Cluster

- [x] Write `cluster/k3d-config.yaml` — `flannel-backend=none`, pod/service CIDRs, 1 server + 2 agents, port 8080:30080
- [x] Create the cluster: `k3d cluster create --config cluster/k3d-config.yaml`
- [x] Check all nodes are `Ready`: `kubectl get nodes -o wide` — ✅ all 3 Ready after Cilium
- [x] Confirm nodes appear as containers: `docker ps | grep k3d-zt-demo` — ✅ 4 containers
- [x] Record CIDRs in `cluster/cidrs.md` — pod: 10.42.0.0/16, service: 10.43.0.0/12

### Demo App

- [x] Deploy **podinfo** in `demo` namespace — `app/namespace.yaml` + `app/podinfo-deployment.yaml`
- [x] ClusterIP service (`app/podinfo-service.yaml`) — ✅ IP: 10.37.114.161
- [x] NodePort service (`app/podinfo-service-nodeport.yaml`) — ✅ port 30001
- [x] Ingress rule (`app/ingress.yaml`) — Traefik routing `localhost:8080` → podinfo ✅
- [x] Show load balancing: scaled to 3 replicas, 6 requests showed 3 different hostnames ✅
- [x] Show service discovery via CoreDNS: `nslookup podinfo.demo.svc.cluster.local` → 10.37.114.161 ✅
- [ ] Save screenshots of ClusterIP + NodePort services ⚠️ take these manually

---

## Week 3 — Attacker Pod and "Before" Proof

**Goal:** document exactly what an attacker can do when no network policy exists.

- [x] Write `attacker/Dockerfile` — alpine:3.19 + nmap + curl + netcat-openbsd
- [x] Build image: `docker build -t attacker:latest attacker/`
- [x] Import into k3d: `k3d image import attacker:latest -c zt-demo` — ✅ loaded on all 3 nodes
- [x] Write `attacker/namespace.yaml` and `attacker/attacker-pod.yaml`
- [x] Deploy attacker pod in `attacker` namespace — ✅ 1/1 Running
- [ ] Run attack commands and save output to `attacker/before-logs/` ⚠️ **TO DO**
  - `kubectl exec -n attacker attacker -- curl http://podinfo.demo.svc.cluster.local:9898`
  - `kubectl exec -n attacker attacker -- curl -sk https://kubernetes.default.svc:443/api`
  - `kubectl exec -n attacker attacker -- nmap --open -T4 <podinfo-clusterip>`
- [ ] Screenshot each successful connection — **"before" proof** ⚠️ **TO DO**
- [ ] Write `attacker/before-logs/README.md` summary ⚠️ **TO DO**

---

## Week 4 — Cilium and Hubble

**Goal:** replace the data plane with Cilium and confirm full observability.

### Install

- [x] Add Cilium Helm repo and update
- [x] Install Cilium 1.15.3 with `kubeProxyReplacement=strict`, `hubble.relay.enabled=true`, `hubble.ui.enabled=true`
- [x] `cilium status` — ✅ all components OK, 10/10 pods managed

### Verify

- [x] `cilium status` — Cilium OK, Operator OK, Hubble Relay OK
- [ ] `cilium connectivity test` ⚠️ **TO DO** — run and note results
- [x] `kubectl get pods -n kube-system | grep cilium` — all Running
- [x] Demo app still works after Cilium install — ✅ confirmed

### Hubble

- [ ] `hubble status` ⚠️ **TO DO** — run and confirm Healthy
- [ ] Open Hubble UI: `cilium hubble ui` ⚠️ **TO DO** — screenshot the UI
- [ ] `hubble observe --follow` — watch live flows ⚠️ **TO DO**
- [ ] Screenshot Hubble showing all-allow traffic (before policies) ⚠️ **TO DO**

---

## Week 5 — Zero-Trust Policies

**Goal:** enforce least-privilege network access; prove the attacker is blocked.

- [x] `policies/00-default-deny.yaml` — written ✅ (not applied yet)
- [x] `policies/01-allow-dns.yaml` — written ✅ (not applied yet)
- [x] `policies/02-allow-podinfo-ingress.yaml` — written ✅ (not applied yet)
- [ ] Apply policies in order and verify app breaks then recovers ⚠️ **TO DO**
- [ ] Re-run attacker — all connections should fail ⚠️ **TO DO**
- [ ] Export dropped flows: `hubble observe --verdict DROPPED` ⚠️ **TO DO**
- [ ] Screenshot Hubble showing dropped attacker flows ⚠️ **TO DO**
- [ ] Screenshot Hubble showing allowed app flows ⚠️ **TO DO**

### Connectivity Matrix

| Source | Destination | Port | Expected | Verified |
|---|---|---|---|---|
| `attacker` | `podinfo` | 9898 | ❌ DENY | [ ] |
| `attacker` | `kube-apiserver` | 6443 | ❌ DENY | [ ] |
| `traefik` | `podinfo` | 9898 | ✅ ALLOW | [ ] |
| any pod | `kube-dns` | 53/UDP | ✅ ALLOW | [ ] |

---

## Week 6 — Documentation

- [x] `README.md` — written ✅
- [x] `requirements.txt` — written ✅
- [x] `scripts/setup.sh` — written ✅ (full cluster rebuild automation)
- [x] `scripts/demo.sh` — written ✅ (live demo walkthrough script)
- [ ] `kubectl apply --dry-run=client -f policies/` — validate all YAMLs ⚠️ **TO DO**
- [ ] Architecture diagram in `docs/` or README ⚠️ **TO DO**
- [ ] Collect all screenshots into `screenshots/` ⚠️ **TO DO**
- [ ] Write report comparing 3 stages ⚠️ **TO DO**
- [ ] Optional: Prometheus + Grafana

---

## Final Week — Demo and Submission

- [ ] Run `bash scripts/setup.sh` from scratch — full rebuild works ⚠️ **TO DO**
- [ ] Run `bash scripts/demo.sh` — full demo flows correctly ⚠️ **TO DO**
- [ ] Rehearse demo at least twice
- [ ] Record screen capture backup
- [ ] Push final code to GitHub
- [ ] Submit report and repo link

---

## If You Fall Behind

- Use **podinfo** instead of Online Boutique — ✅ already doing this
- Use Traefik instead of NGINX Ingress — ✅ already doing this
- Skip Prometheus and Grafana — use Hubble CLI only
- Skip Layer 7 HTTP policy if time is tight
- The **before-and-after attack demo** is non-negotiable — it is the core of the project

---

## Verification Shortcuts

```bash
# After every PC restart — run this first:
bash scripts/setup.sh

# Full live demo:
bash scripts/demo.sh

# Manual checks
kubectl get nodes
kubectl get pods -A
cilium status
hubble status
curl http://localhost:8080
hubble observe --verdict DROPPED
```

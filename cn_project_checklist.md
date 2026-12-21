# Zero-Trust Kubernetes Network

A practical Kubernetes network security project using **k3d, Cilium, Hubble, Helm, and kubectl** to demonstrate network isolation, least-privilege access, and traffic observability.

## Technology Stack

- **Docker** — Container runtime
- **k3d** — Local Kubernetes cluster
- **Kubernetes** — Container orchestration
- **Cilium** — CNI and network policy enforcement
- **Hubble** — Network observability
- **Helm** — Kubernetes package management
- **kubectl** — Kubernetes CLI
- **Python 3.11+** — Supporting scripts and dependencies

---
<<<<<<< HEAD

## Phase 0 — Environment Setup

- [x] Install and configure Docker in WSL2.
- [x] Install k3d.
- [x] Install kubectl.
- [x] Install Helm 3.
- [x] Install Cilium CLI.
- [x] Install Hubble CLI.
- [x] Install Python dependencies.
- [x] Verify available RAM and disk space.
- [x] Create project directory structure.
- [x] Configure `.gitignore`.

### Installation Commands

```bash
# Install k3d
curl -s https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash

# Verify Docker
docker --version
docker compose version

# Verify Kubernetes CLI
kubectl version --client

# Verify Helm
helm version

# Verify Cilium
cilium version

# Verify Python
python3 --version

# Install Python dependencies
pip install -r requirements.txt
```
=======
MADE BY NOTION THROUGH NOTION
## Phase 0 — Setup and Tooling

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
>>>>>>> 1a023cc8c5a0b118457e83106127b30258b241b0

---

## Phase 1 — Docker Networking Baseline

**Objective:** Understand container networking and establish a baseline without network isolation policies.

### Tasks

- [x] Create two containers using Docker's default bridge.
- [x] Test container-to-container communication using IP addresses.
- [x] Test container-name DNS resolution.
- [x] Create a custom Docker bridge network.
- [x] Connect containers using container names.
- [x] Test host-to-container communication using port mapping.
- [x] Inspect network subnet and gateway.
- [x] Document container connectivity.
- [x] Capture TCP and HTTP traffic using tcpdump or Wireshark.

### Commands

```bash
# Create containers
docker run -d --name zt-c1 nginx:alpine
docker run -d --name zt-c2 alpine sleep 3600

# Test connectivity
docker exec zt-c2 wget -qO- http://<container-ip>

# Test DNS
docker exec zt-c2 ping -c 2 zt-c1

# Create custom bridge
docker network create demo-net

# Inspect network
docker network inspect demo-net

# Test port mapping
docker run -d --name nginx-test -p 8888:80 nginx:alpine

# Test from host
curl http://localhost:8888
```

---

## Phase 2 — Kubernetes Cluster and Demo Application

**Objective:** Deploy a multi-node Kubernetes cluster and expose a sample application.

### Cluster Tasks

- [x] Configure `cluster/k3d-config.yaml`.
- [x] Disable Flannel networking.
- [x] Configure pod and service CIDRs.
- [x] Create one server and two agent nodes.
- [x] Create the k3d cluster.
- [x] Verify all nodes are Ready.
- [x] Document cluster networking configuration.

### Commands

```bash
# Create cluster
k3d cluster create --config cluster/k3d-config.yaml

# List clusters
k3d cluster list

# Check nodes
kubectl get nodes -o wide

# Check cluster pods
kubectl get pods -A

# Check k3d containers
docker ps
```

### Application Tasks

- [x] Create the `demo` namespace.
- [x] Deploy podinfo.
- [x] Create a ClusterIP service.
- [x] Create a NodePort service.
- [x] Configure Traefik Ingress.
- [x] Test application access.
- [x] Scale application replicas.
- [x] Verify load balancing.
- [x] Test service discovery using CoreDNS.

### Commands

```bash
# Deploy application
kubectl apply -f app/

# Check deployments
kubectl get deployments -n demo

# Check pods
kubectl get pods -n demo -o wide

# Check services
kubectl get svc -n demo

# Check ingress
kubectl get ingress -n demo

# Scale replicas
kubectl scale deployment podinfo -n demo --replicas=3

# Test application
curl http://localhost:8080

# Test DNS
kubectl exec -n demo <pod-name> -- \
nslookup podinfo.demo.svc.cluster.local
```

---

## Phase 3 — Attacker Pod and Baseline Security Testing

**Objective:** Simulate a compromised workload and identify accessible internal services before applying network policies.

### Tasks

- [x] Create an attacker Dockerfile.
- [x] Install nmap, curl, and netcat.
- [x] Build the attacker image.
- [x] Import the image into k3d.
- [x] Create the `attacker` namespace.
- [x] Deploy the attacker pod.
- [x] Test access to podinfo.
- [x] Test network access to the Kubernetes API.
- [x] Scan the target application using nmap.
- [x] Save command outputs and screenshots.

### Commands

```bash
# Build attacker image
docker build -t attacker:latest attacker/

# Import image
k3d image import attacker:latest -c zt-demo

# Deploy attacker
kubectl apply -f attacker/

# Check attacker pod
kubectl get pods -n attacker

# Test podinfo access
kubectl exec -n attacker attacker -- \
curl http://podinfo.demo.svc.cluster.local:9898

# Test Kubernetes API connectivity
kubectl exec -n attacker attacker -- \
curl -sk https://kubernetes.default.svc:443/api

# Scan podinfo
kubectl exec -n attacker attacker -- \
nmap --open -T4 <podinfo-clusterip>
```

---

## Phase 4 — Cilium and Hubble Installation

**Objective:** Deploy Cilium as the Kubernetes networking and security layer and enable network observability.

### Cilium Tasks

- [x] Add the Cilium Helm repository.
- [x] Install Cilium.
- [x] Configure kube-proxy replacement.
- [x] Enable Hubble Relay.
- [x] Enable Hubble UI.
- [x] Verify Cilium components.
- [x] Run Cilium connectivity tests.
- [x] Verify application connectivity after installation.

### Commands

```bash
# Add repository
helm repo add cilium https://helm.cilium.io/

# Update repositories
helm repo update

# Install Cilium
helm install cilium cilium/cilium \
  --version 1.15.3 \
  --namespace kube-system \
  --set kubeProxyReplacement=strict \
  --set k8sServiceHost=<api-server-ip> \
  --set k8sServicePort=6443 \
  --set hubble.relay.enabled=true \
  --set hubble.ui.enabled=true

# Check Cilium
cilium status

# Run connectivity tests
cilium connectivity test

# Check Cilium pods
kubectl get pods -n kube-system | grep cilium
```

### Hubble Tasks

- [x] Verify Hubble status.
- [x] Open Hubble UI.
- [x] Observe live network flows.
- [x] Identify allowed traffic.
- [x] Capture baseline network traffic.

### Commands

```bash
# Check Hubble
hubble status

# Open Hubble UI
cilium hubble ui

# Observe live flows
hubble observe --follow

# Observe forwarded traffic
hubble observe --verdict FORWARDED

# Observe dropped traffic
hubble observe --verdict DROPPED
```

---

## Phase 5 — Zero-Trust Network Policies

**Objective:** Enforce least-privilege network access and prevent unauthorized communication.

### Policy Tasks

- [x] Create a default-deny policy.
- [x] Create a DNS allow policy.
- [x] Create a podinfo ingress allow policy.
- [x] Validate policy YAML files.
- [x] Apply network policies.
- [x] Verify application connectivity.
- [x] Retest attacker connectivity.
- [x] Inspect dropped traffic through Hubble.
- [x] Capture allowed and denied traffic.

### Policy Files

```text
policies/
├── 00-default-deny.yaml
├── 01-allow-dns.yaml
└── 02-allow-podinfo-ingress.yaml
```

### Commands

```bash
# Validate YAML
kubectl apply --dry-run=client -f policies/

# Apply policies
kubectl apply -f policies/

# List Cilium policies
kubectl get ciliumnetworkpolicies -A

# Inspect policies
kubectl describe ciliumnetworkpolicy -A

# Observe denied traffic
hubble observe --verdict DROPPED

# Observe allowed traffic
hubble observe --verdict FORWARDED

# Test application
curl http://localhost:8080
```

### Connectivity Matrix

| Source | Destination | Port | Expected |
|---|---|---|---|
| Attacker | Podinfo | 9898 | DENY |
| Attacker | Kubernetes API | 6443 | DENY |
| Traefik | Podinfo | 9898 | ALLOW |
| Application pods | CoreDNS | 53 | ALLOW |

Verify each result through actual connectivity tests and Hubble observations.

---

## Phase 6 — Documentation and Automation

**Objective:** Make the project reproducible, understandable, and ready for demonstration.

### Tasks

- [x] Complete project README.
- [x] Document installation requirements.
- [x] Complete setup automation script.
- [x] Complete demonstration script.
- [x] Validate Kubernetes YAML files.
- [x] Create architecture diagram.
- [x] Capture project screenshots.
- [x] Document baseline security results.
- [x] Document zero-trust enforcement results.
- [x] Prepare a comparison report.

### Project Structure

```text
Zero_Trust_Kubernetes_Network/
│
├── docker-lab/
│   ├── commands.md
│   └── network-inspect.json
│
├── cluster/
│   ├── k3d-config.yaml
│   └── cidrs.md
│
├── app/
│   ├── namespace.yaml
│   ├── podinfo-deployment.yaml
│   ├── podinfo-service.yaml
│   ├── podinfo-service-nodeport.yaml
│   └── ingress.yaml
│
├── attacker/
│   ├── Dockerfile
│   ├── namespace.yaml
│   ├── attacker-pod.yaml
│   └── before-logs/
│
├── policies/
│   ├── 00-default-deny.yaml
│   ├── 01-allow-dns.yaml
│   └── 02-allow-podinfo-ingress.yaml
│
├── scripts/
│   ├── setup.sh
│   └── demo.sh
│
├── docs/
├── screenshots/
├── requirements.txt
├── .gitignore
└── README.md
```

---

## Phase 7 — Final Testing and Demonstration


## Quick Verification Commands

```bash
# Cluster status
kubectl get nodes

# All workloads
kubectl get pods -A

# Services
kubectl get svc -A

# Cilium status
cilium status

# Hubble status
hubble status

# Application test
curl http://localhost:8080

# Dropped network traffic
hubble observe --verdict DROPPED

# Forwarded network traffic
hubble observe --verdict FORWARDED

# Cilium policies
kubectl get ciliumnetworkpolicies -A
```

## Setup and Demo

```bash
# Rebuild the local environment
bash scripts/setup.sh

# Run the security demonstration
bash scripts/demo.sh
```

**Note:** The setup script currently performs a fresh cluster rebuild. It deletes the existing `zt-demo` cluster and recreates it.
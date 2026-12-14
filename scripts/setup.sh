#!/bin/bash
# =============================================================================
# Zero Trust Kubernetes — Full Setup Script
# Run this after every PC restart to bring the entire demo back up.
# Usage: bash scripts/setup.sh
# =============================================================================

set -e  # stop immediately if any command fails

KUBECTL=/snap/bin/kubectl
HELM=/snap/bin/helm
PROJECT_DIR="/mnt/d/manjaro_files/projects(progress)/Zero_Trust_Kubernetes_Network"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # no colour

log()  { echo -e "${BLUE}[SETUP]${NC} $1"; }
ok()   { echo -e "${GREEN}[OK]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"; exit 1; }

cd "$PROJECT_DIR" || fail "Could not cd to project directory. Are you running from WSL2?"

# =============================================================================
# STEP 1 — Docker
# =============================================================================
log "Step 1/7 — Checking Docker..."
if ! docker ps > /dev/null 2>&1; then
    warn "Docker not running. Starting it..."
    sudo service docker start
    sleep 3
fi
docker ps > /dev/null 2>&1 && ok "Docker is running" || fail "Docker failed to start"

# =============================================================================
# STEP 2 — Delete any old cluster and create fresh
# =============================================================================
log "Step 2/7 — Creating k3d cluster..."
if k3d cluster list | grep -q "zt-demo"; then
    warn "Old cluster 'zt-demo' found. Deleting it first..."
    k3d cluster delete zt-demo
fi

k3d cluster create --config cluster/k3d-config.yaml
ok "Cluster 'zt-demo' created"

# Wait for API server to be reachable
log "Waiting for API server..."
for i in $(seq 1 20); do
    $KUBECTL get nodes > /dev/null 2>&1 && break
    sleep 3
done
$KUBECTL get nodes > /dev/null 2>&1 || fail "API server not reachable after 60s"

# =============================================================================
# STEP 3 — Install Cilium
# =============================================================================
log "Step 3/7 — Installing Cilium..."
$HELM repo add cilium https://helm.cilium.io/ > /dev/null 2>&1 || true
$HELM repo update > /dev/null 2>&1

$HELM install cilium cilium/cilium --version 1.15.3 \
  --namespace kube-system \
  --set kubeProxyReplacement=strict \
  --set k8sServiceHost=172.19.0.2 \
  --set k8sServicePort=6443 \
  --set hubble.relay.enabled=true \
  --set hubble.ui.enabled=true

# Wait for nodes to go Ready
log "Waiting for nodes to be Ready (this takes ~60 seconds)..."
for i in $(seq 1 30); do
    READY=$($KUBECTL get nodes --no-headers 2>/dev/null | grep -c " Ready " || true)
    TOTAL=$($KUBECTL get nodes --no-headers 2>/dev/null | wc -l || true)
    if [ "$READY" -eq "$TOTAL" ] && [ "$TOTAL" -gt 0 ]; then
        break
    fi
    echo -n "."
    sleep 5
done
echo ""
$KUBECTL get nodes
ok "All nodes Ready"

# =============================================================================
# STEP 4 — Deploy demo app
# =============================================================================
log "Step 4/7 — Deploying demo app..."
$KUBECTL apply -f app/namespace.yaml
$KUBECTL apply -f app/

# Wait for podinfo pod
log "Waiting for podinfo pod..."
$KUBECTL wait --for=condition=ready pod -l app=podinfo -n demo --timeout=120s
ok "podinfo is Running"

=============================================================================
# STEP 5 — Fix Traefik port (map localhost:8080 → NodePort 30080)
# =============================================================================
log "Step 5/7 — Patching Traefik NodePort to 30080..."
sleep 5
$KUBECTL patch svc traefik -n kube-system \
'@
$new = @'
# =============================================================================
# STEP 5 — Fix Traefik port (map localhost:8080 → NodePort 30080)
# =============================================================================
log "Step 5/7 — Patching Traefik NodePort to 30080..."
log "Waiting for Traefik service to exist..."
for i in $(seq 1 30); do
    $KUBECTL get svc traefik -n kube-system > /dev/null 2>&1 && break
    echo -n "."
    sleep 3
done
echo ""
$KUBECTL get svc traefik -n kube-system > /dev/null 2>&1 || fail "Traefik service not found after 90s"
$KUBECTL patch svc traefik -n kube-system \
# =============================================================================
# STEP 6 — Import attacker image and deploy attacker pod
# =============================================================================
log "Step 6/7 — Importing attacker image into cluster..."
k3d image import attacker:latest -c zt-demo > /dev/null 2>&1
ok "attacker:latest imported into all nodes"

$KUBECTL apply -f attacker/namespace.yaml
$KUBECTL apply -f attacker/attacker-pod.yaml

log "Waiting for attacker pod..."
$KUBECTL wait --for=condition=ready pod/attacker -n attacker --timeout=60s
ok "Attacker pod is Running"

# =============================================================================
# STEP 7 — Final verification
# =============================================================================
log "Step 7/7 — Final verification..."
echo ""
echo "=============================="
echo "  CLUSTER STATUS"
echo "=============================="
$KUBECTL get nodes
echo ""
echo "=============================="
echo "  ALL PODS"
echo "=============================="
$KUBECTL get pods -A | grep -v "kube-system\|ingress"
echo ""
echo "=============================="
echo "  CILIUM STATUS"
echo "=============================="
cilium status --brief

# Test localhost:8080
echo ""
log "Testing localhost:8080..."
sleep 2
RESP=$(curl -s --max-time 5 http://localhost:8080 | grep hostname || true)
if [ -n "$RESP" ]; then
    ok "localhost:8080 works — $RESP"
else
    warn "localhost:8080 not responding yet. Run: curl http://localhost:8080"
fi

echo ""
echo -e "${GREEN}============================================${NC}"
echo -e "${GREEN}  SETUP COMPLETE — Demo is ready!${NC}"
echo -e "${GREEN}============================================${NC}"
echo ""
echo "  App:      curl http://localhost:8080"
echo "  Hubble:   cilium hubble ui"
echo "  Demo:     bash scripts/demo.sh"
echo ""

#!/bin/bash
# =============================================================================
# Zero Trust Kubernetes — Full Setup Script (WSL2 + k3d + Cilium)
# Brings the whole demo back up after any restart. Logs to cluster/setup-evidence.txt
# Usage: bash scripts/setup.sh
# =============================================================================

KUBECTL=/snap/bin/kubectl
HELM=/snap/bin/helm
CILIUM=/usr/local/bin/cilium
PROJECT_DIR="/mnt/d/manjaro_files/projects(progress)/Zero_Trust_Kubernetes_Network"
EVID="$PROJECT_DIR/cluster/setup-evidence.txt"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
log()  { echo -e "${BLUE}[SETUP]${NC} $1" | tee -a "$EVID"; }
ok()   { echo -e "${GREEN}[OK]${NC} $1"   | tee -a "$EVID"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1" | tee -a "$EVID"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"   | tee -a "$EVID"; exit 1; }

cd "$PROJECT_DIR" || fail "cd project dir failed"
echo "=== setup run $(date) ===" > "$EVID"

# --- Step 1: Docker ----------------------------------------------------------
log "Step 1/7 — Docker"
if ! docker ps >/dev/null 2>&1; then
    warn "Docker down, starting..."
    sudo service docker start
    sleep 5
fi
docker ps >/dev/null 2>&1 || fail "Docker not running"
ok "Docker running"

# --- Step 2: purge stale state, fixed-subnet network, create cluster ---------
log "Step 2/7 — Cluster"
k3d cluster delete zt-demo >/dev/null 2>&1
docker ps -aq --filter name=k3d-zt-demo | xargs -r docker rm -f >/dev/null 2>&1
for nw in $(docker network ls --format '{{.Name}}' | grep '^k3d-'); do docker network rm $nw >/dev/null 2>&1; done
docker volume rm k3d-zt-demo-images >/dev/null 2>&1
k3d cluster create --config cluster/k3d-config.yaml >/dev/null 2>&1 || fail "cluster create failed"
ok "Cluster zt-demo created"

LBIP=$(docker inspect k3d-zt-demo-serverlb --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
log "LB IP: $LBIP"
[ "$LBIP" = "172.19.0.5" ] || fail "LB IP is $LBIP, expected 172.19.0.5 (tls-san mismatch — rerun setup)"

# sanity: LB must serve the apiserver over TLS
docker run --rm --network k3d-zt-demo alpine:latest sh -c 'apk add --no-cache curl >/dev/null 2>&1; curl -sk --max-time 8 https://'"$LBIP"':6443/version | head -2' | tee -a "$EVID" | grep -q major || fail "apiserver unreachable via LB"

# --- Step 3: Cilium ----------------------------------------------------------
log "Step 3/7 — Cilium"
$HELM repo add cilium https://helm.cilium.io/ >/dev/null 2>&1
$HELM repo update >/dev/null 2>&1
$HELM install cilium cilium/cilium --version 1.15.3 \
  --namespace kube-system \
  --set kubeProxyReplacement=strict \
  --set k8sServiceHost=$LBIP \
  --set k8sServicePort=6443 \
  --set hubble.relay.enabled=true \
  --set hubble.ui.enabled=true >/dev/null 2>&1 || fail "cilium install failed"
log "Waiting for nodes Ready (up to 5 min)..."
for i in $(seq 1 30); do
    R=$($KUBECTL get nodes --no-headers 2>/dev/null | grep -c Ready)
    [ "$R" -ge 3 ] && break
    sleep 10
done
$KUBECTL get nodes | tee -a "$EVID"
$KUBECTL get nodes --no-headers | grep -q NotReady && fail "nodes still NotReady"
ok "All nodes Ready"

# --- Step 4: demo app --------------------------------------------------------
log "Step 4/7 — Demo app"
$KUBECTL apply -f app/namespace.yaml | tee -a "$EVID" >/dev/null
$KUBECTL apply -f app/ | tee -a "$EVID"
$KUBECTL wait --for=condition=ready pod -l app=podinfo -n demo --timeout=180s >/dev/null 2>&1 || fail "podinfo not ready"
ok "podinfo running"

# --- Step 5: Traefik NodePort 30080 ------------------------------------------
log "Step 5/7 — Traefik NodePort patch"
for i in $(seq 1 20); do $KUBECTL get svc traefik -n kube-system >/dev/null 2>&1 && break; sleep 3; done
$KUBECTL get svc traefik -n kube-system >/dev/null 2>&1 || fail "traefik svc missing"
$KUBECTL patch svc traefik -n kube-system --type=json -p=[{op:replace,path:/spec/ports/0/nodePort,value:30080}] >/dev/null 2>&1 || fail "traefik patch failed"
ok "localhost:8080 active"

# --- Step 6: attacker --------------------------------------------------------
log "Step 6/7 — Attacker"
docker image inspect attacker:latest >/dev/null 2>&1 || docker build -t attacker:latest attacker/ >/dev/null 2>&1 || fail "attacker build failed"
k3d image import attacker:latest -c zt-demo >/dev/null 2>&1 || fail "image import failed"
$KUBECTL apply -f attacker/namespace.yaml | tee -a "$EVID" >/dev/null
$KUBECTL delete pod attacker -n attacker >/dev/null 2>&1
$KUBECTL apply -f attacker/attacker-pod.yaml | tee -a "$EVID"
$KUBECTL wait --for=condition=ready pod/attacker -n attacker --timeout=90s >/dev/null 2>&1 || fail "attacker pod not ready"
ok "attacker pod running"

# --- Step 7: verification ----------------------------------------------------
log "Step 7/7 — Verification"
$CILIUM status --brief 2>/dev/null | tee -a "$EVID"
sleep 3
RESP=$(curl -s --max-time 8 http://localhost:8080 | grep hostname || true)
[ -n "$RESP" ] && ok "localhost:8080 ? $RESP" || warn "curl 8080 empty — retry shortly"
echo -e "${GREEN}SETUP COMPLETE${NC}" | tee -a "$EVID"

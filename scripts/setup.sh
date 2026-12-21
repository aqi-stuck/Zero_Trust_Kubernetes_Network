#!/bin/bash
set -e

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

cd "$PROJECT_DIR" || fail "cd to project dir failed"
echo "=== setup run $(date) ===" > "$EVID"

log "Step 1/7 ? Docker"
if ! docker ps >/dev/null 2>&1; then
    warn "Docker not running, starting..."
    sudo service docker start
    sleep 5
fi
docker ps >/dev/null 2>&1 || fail "Docker failed to start"
for i in $(seq 1 12); do
    TS=$(systemctl show docker -p ActiveEnterTimestamp --value 2>/dev/null)
    START=$(date -d "$TS" +%s 2>/dev/null || echo 0)
    NOW=$(date +%s)
    AGE=$((NOW - START))
    [ "$AGE" -ge 120 ] && break
    warn "dockerd up ${AGE}s ? waiting 15s..."
    sleep 15
done
ok "Docker running"

log "Step 2/7 ? Cluster"
k3d cluster delete zt-demo >/dev/null 2>&1 || true
docker ps -aq --filter name=k3d-zt-demo | xargs -r docker rm -f >/dev/null 2>&1 || true
docker network ls --format '{{.Name}}' | grep '^k3d-' | xargs -r docker network rm >/dev/null 2>&1 || true
docker volume rm k3d-zt-demo-images >/dev/null 2>&1 || true
sleep 6
CREATED=0
for attempt in 1 2 3; do
    k3d cluster delete zt-demo >/dev/null 2>&1 || true
    docker ps -aq --filter name=k3d-zt-demo | xargs -r docker rm -f >/dev/null 2>&1 || true
    docker network ls --format '{{.Name}}' | grep '^k3d-' | xargs -r docker network rm >/dev/null 2>&1 || true
    docker volume rm k3d-zt-demo-images >/dev/null 2>&1 || true
    sleep 6
    if k3d cluster create --config cluster/k3d-config.yaml >/tmp/k3d-create.log 2>&1; then
        CREATED=1; break
    fi
    warn "attempt $attempt failed:"
    tail -6 /tmp/k3d-create.log | tee -a "$EVID"
    sleep 10
done
[ "$CREATED" = "1" ] || { tail -20 /tmp/k3d-create.log | tee -a "$EVID"; fail "cluster create failed"; }
ok "Cluster zt-demo created"
LBIP=$(docker inspect k3d-zt-demo-serverlb --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')
log "LB IP: $LBIP"
[ "$LBIP" = "172.19.0.5" ] || fail "LB IP is $LBIP, expected 172.19.0.5 ? rerun"
APIOK=0
for i in $(seq 1 8); do
    RESP=$(docker run --rm --network k3d-zt-demo alpine:latest sh -c \
        'apk add --no-cache curl >/dev/null 2>&1; curl -sk --max-time 8 https://'"$LBIP"':6443/version' 2>/dev/null)
    echo "$RESP" | grep -q -e '"major"' -e 'Unauthorized' && { APIOK=1; break; }
    warn "apiserver warming up ($i/8)..."
    sleep 10
done
[ "$APIOK" = "1" ] || fail "apiserver unreachable via LB"
ok "API server reachable"

log "Step 3/7 ? Cilium"
$HELM repo add cilium https://helm.cilium.io/ >/dev/null 2>&1 || true
$HELM repo update >/dev/null 2>&1
$HELM install cilium cilium/cilium --version 1.15.3 \
  --namespace kube-system \
  --set kubeProxyReplacement=strict \
  --set k8sServiceHost="$LBIP" \
  --set k8sServicePort=6443 \
  --set hubble.relay.enabled=true \
  --set hubble.ui.enabled=true >/dev/null 2>&1 || fail "Cilium install failed"
log "Waiting for nodes Ready (up to 5 min)..."
for i in $(seq 1 30); do
    R=$($KUBECTL get nodes --no-headers 2>/dev/null | grep -c -w Ready || echo 0)
    [ "$R" -ge 3 ] && break
    sleep 10
done
$KUBECTL get nodes | tee -a "$EVID"
$KUBECTL get nodes --no-headers 2>/dev/null | grep -q NotReady && fail "nodes still NotReady"
ok "All nodes Ready"

log "Step 4/7 ? Demo app"
$KUBECTL apply -f app/namespace.yaml >/dev/null
$KUBECTL apply -f app/ | tee -a "$EVID"
$KUBECTL wait --for=condition=ready pod -l app=podinfo -n demo --timeout=180s >/dev/null 2>&1 || fail "podinfo not ready"
$KUBECTL scale deployment podinfo -n demo --replicas=3 >/dev/null 2>&1
ok "podinfo running (3 replicas)"

log "Step 5/7 ? Traefik NodePort"
for i in $(seq 1 20); do
    $KUBECTL get svc traefik -n kube-system >/dev/null 2>&1 && break
    sleep 5
done
$KUBECTL get svc traefik -n kube-system >/dev/null 2>&1 || fail "Traefik svc not found"
$KUBECTL patch svc traefik -n kube-system \
  --type=json \
  -p='[{"op":"replace","path":"/spec/ports/0/nodePort","value":30080}]' >/dev/null 2>&1 || fail "Traefik patch failed"
ok "localhost:8080 active"

log "Step 6/7 ? Attacker"
docker image inspect attacker:latest >/dev/null 2>&1 || \
    docker build -t attacker:latest attacker/ >/dev/null 2>&1 || fail "attacker build failed"
k3d image import attacker:latest -c zt-demo >/dev/null 2>&1 || fail "image import failed"
$KUBECTL apply -f attacker/namespace.yaml >/dev/null
$KUBECTL delete pod attacker -n attacker >/dev/null 2>&1 || true
$KUBECTL apply -f attacker/attacker-pod.yaml >/dev/null
$KUBECTL wait --for=condition=ready pod/attacker -n attacker --timeout=90s >/dev/null 2>&1 || fail "attacker pod not ready"
ok "Attacker pod running"

log "Step 7/7 ? Verification"
$KUBECTL get nodes | tee -a "$EVID"
$KUBECTL get pods -n demo | tee -a "$EVID"
$CILIUM status --brief 2>/dev/null | tee -a "$EVID"
sleep 3
RESP=$(curl -s --max-time 8 http://localhost:8080 | grep hostname || true)
[ -n "$RESP" ] && ok "localhost:8080 ? $RESP" || warn "localhost:8080 empty ? wait 30s and retry"
echo -e "\n${GREEN}SETUP COMPLETE${NC}" | tee -a "$EVID"
echo ""
echo "  App:    curl http://localhost:8080"
echo "  Hubble: cilium hubble ui"
echo "  Demo:   bash scripts/demo.sh"
#!/bin/bash


KUBECTL=/snap/bin/kubectl
CILIUM=/usr/local/bin/cilium
HUBBLE=/usr/local/bin/hubble
CILIUM=/usr/local/bin/cilium
PROJECT_DIR="/mnt/d/manjaro_files/projects(progress)/Zero_Trust_Kubernetes_Network"
LOG="$PROJECT_DIR/attacker/before-logs/demo-transcript.txt"
mkdir -p "$PROJECT_DIR/attacker/before-logs"
cd "$PROJECT_DIR" || exit 1
echo "=== demo run $(date) ===" > "$LOG"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; B='\033[1m'; NC='\033[0m'
step() { echo -e "${B}${CYAN}===== $1 =====${NC}" | tee -a "$LOG"; }
run()  { echo "+ $*" | tee -a "$LOG"; "$@" 2>&1 | tee -a "$LOG"; }

$CILIUM hubble port-forward >/dev/null 2>&1 &
HUBBLE_PF_PID=$!
sleep 4

step "RESET ??? remove policies"
$KUBECTL delete --all ciliumnetworkpolicy -n demo >/dev/null 2>&1
run $KUBECTL get ciliumnetworkpolicy -n demo

step "PART 1 ??? app baseline (localhost:8080)"
run curl -s --max-time 8 http://localhost:8080

step "PART 2 ??? load balancing (6 requests)"
for i in 1 2 3 4 5 6; do curl -s --max-time 8 http://localhost:8080 | grep hostname | tee -a "$LOG"; done

step "PART 3 ??? ATTACK before policies"
echo "+ attacker curl podinfo" | tee -a "$LOG"
$KUBECTL exec -n attacker attacker -- curl -s --max-time 8 http://podinfo.demo.svc.cluster.local:9898 2>&1 | tee -a "$LOG"
echo "+ attacker curl kube-apiserver" | tee -a "$LOG"
$KUBECTL exec -n attacker attacker -- curl -sk --max-time 8 https://kubernetes.default.svc:443/api 2>&1 | head -6 | tee -a "$LOG"

step "PART 4 ??? apply policies"
run $KUBECTL apply -f policies/00-default-deny.yaml
echo "+ wait 3s (app intentionally broken now)" | tee -a "$LOG"; sleep 3
curl -s --max-time 5 http://localhost:8080 | head -2 | tee -a "$LOG"
run $KUBECTL apply -f policies/01-allow-dns.yaml
run $KUBECTL apply -f policies/02-allow-podinfo-ingress.yaml

step "PART 5 ??? legitimate traffic after policies"
sleep 3
run curl -s --max-time 8 http://localhost:8080

step "PART 6 ??? ATTACK after policies (expect timeouts)"
echo "+ attacker curl podinfo" | tee -a "$LOG"
$KUBECTL exec -n attacker attacker -- curl -s --max-time 5 http://podinfo.demo.svc.cluster.local:9898 2>&1 | tee -a "$LOG"
echo "[expected: operation timed out]" | tee -a "$LOG"
echo "+ attacker curl kube-apiserver" | tee -a "$LOG"
$KUBECTL exec -n attacker attacker -- curl -sk --max-time 5 https://kubernetes.default.svc:443/api 2>&1 | tee -a "$LOG"
echo "[expected: operation timed out]" | tee -a "$LOG"

step "PART 7 ??? Hubble dropped/forwarded flows"
$HUBBLE observe --verdict DROPPED --last 15 2>&1 | tee -a "$LOG"
$HUBBLE observe --verdict FORWARDED --last 5 2>&1 | tee -a "$LOG"

kill $HUBBLE_PF_PID >/dev/null 2>&1
step "DEMO COMPLETE ??? transcript at attacker/before-logs/demo-transcript.txt"

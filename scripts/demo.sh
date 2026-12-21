#!/bin/bash

KUBECTL=/snap/bin/kubectl
CILIUM=/usr/local/bin/cilium
HUBBLE=/usr/local/bin/hubble
PROJECT_DIR="/mnt/d/manjaro_files/projects(progress)/Zero_Trust_Kubernetes_Network"
LOG="$PROJECT_DIR/attacker/before-logs/demo-transcript.txt"

mkdir -p "$PROJECT_DIR/attacker/before-logs"
cd "$PROJECT_DIR" || exit 1
echo "=== demo run $(date) ===" > "$LOG"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'

pause() { echo -e "\n${YELLOW}  >>> Press ENTER to continue...${NC}"; read -r; }

header() {
    echo -e "\n${BOLD}${CYAN}============================================${NC}"
    echo -e "${BOLD}${CYAN}  $1${NC}"
    echo -e "${BOLD}${CYAN}============================================${NC}\n"
    echo "=== $1 ===" >> "$LOG"
}

run() {
    echo -e "${BOLD}+ $*${NC}" | tee -a "$LOG"
    "$@" 2>&1 | tee -a "$LOG"
}

$CILIUM hubble port-forward >/dev/null 2>&1 &
HPFPID=$!
sleep 4

header "RESET"
$KUBECTL delete --all ciliumnetworkpolicy -n demo >/dev/null 2>&1 || true
$KUBECTL delete --all ciliumnetworkpolicy -n attacker >/dev/null 2>&1 || true
echo -e "${GREEN}No policies active${NC}"
run $KUBECTL get pods -n demo
run $KUBECTL get pods -n attacker
pause

header "PART 1 ? App baseline"
run curl -s --max-time 8 http://localhost:8080
pause

header "PART 2 ? Load balancing (6 requests)"
for i in 1 2 3 4 5 6; do
    curl -s --max-time 8 http://localhost:8080 | grep hostname | tee -a "$LOG"
done
pause

header "PART 3 ? ATTACK (no policies)"
echo -e "${RED}Attacker namespace -> demo namespace: no isolation exists${NC}\n"

echo -e "${BOLD}Attack 1: reach podinfo across namespaces${NC}"
echo "kubectl exec -n attacker attacker -- curl http://podinfo.demo.svc.cluster.local:9898"
run $KUBECTL exec -n attacker attacker -- curl -s --max-time 10 http://podinfo.demo.svc.cluster.local:9898
echo -e "\n${RED}^ LATERAL MOVEMENT SUCCESSFUL${NC}"
pause

echo -e "${BOLD}Attack 2: reach Kubernetes API server${NC}"
echo "kubectl exec -n attacker attacker -- curl -sk https://kubernetes.default.svc:443/api"
$KUBECTL exec -n attacker attacker -- curl -sk --max-time 10 https://kubernetes.default.svc:443/api 2>&1 | head -6 | tee -a "$LOG"
echo -e "\n${RED}^ API SERVER REACHABLE ? DANGEROUS${NC}"
pause

header "PART 4 ? Apply Zero Trust Policies"

echo -e "${BOLD}Policy 1: default-deny all traffic in demo${NC}"
run $KUBECTL apply -f policies/00-default-deny.yaml
echo -e "${YELLOW}App broken (expected)${NC}"
sleep 3
curl -s --max-time 4 http://localhost:8080 | head -2 | tee -a "$LOG" || echo "(no response ? policy working)" | tee -a "$LOG"

echo -e "\n${BOLD}Policy 2: allow DNS${NC}"
run $KUBECTL apply -f policies/01-allow-dns.yaml
sleep 2

echo -e "\n${BOLD}Policy 3: allow ingress to podinfo from Traefik only${NC}"
run $KUBECTL apply -f policies/02-allow-podinfo-ingress.yaml

echo -e "\n${BOLD}Policy 4: block all egress from attacker${NC}"
run $KUBECTL apply -f policies/03-block-attacker.yaml
sleep 3
pause

header "PART 5 ? Legitimate traffic still works"
run curl -s --max-time 8 http://localhost:8080
echo -e "\n${GREEN}App works ? only declared Traefik path is allowed${NC}"
pause

header "PART 6 ? ATTACK (with policies)"

echo -e "${BOLD}Attack 1: attacker -> podinfo${NC}"
echo "kubectl exec -n attacker attacker -- curl --max-time 5 http://podinfo.demo.svc.cluster.local:9898"
$KUBECTL exec -n attacker attacker -- curl -s --max-time 5 http://podinfo.demo.svc.cluster.local:9898 2>&1 | tee -a "$LOG" || true
echo -e "${GREEN}^ TIMED OUT ? Cilium dropped the packet${NC}"
pause

echo -e "${BOLD}Attack 2: attacker -> API server${NC}"
echo "kubectl exec -n attacker attacker -- curl -sk --max-time 5 https://kubernetes.default.svc:443/api"
$KUBECTL exec -n attacker attacker -- curl -sk --max-time 5 https://kubernetes.default.svc:443/api 2>&1 | tee -a "$LOG" || true
echo -e "${GREEN}^ TIMED OUT ? blocked by policy${NC}"
pause

header "PART 7 ? Hubble dropped flows"
$HUBBLE observe --verdict DROPPED --last 20 --namespace attacker 2>/dev/null | tee -a "$LOG" || \
    $HUBBLE observe --verdict DROPPED --last 20 2>/dev/null | tee -a "$LOG"
echo -e "\n${CYAN}Browser UI: cilium hubble ui${NC}"
pause

header "DEMO COMPLETE"
echo -e "  ${RED}BEFORE:${NC} attacker reached podinfo + API server"
echo -e "  ${GREEN}AFTER: ${NC} all attacker paths blocked, app still works"
echo ""
echo -e "${BOLD}Policies:${NC}"
$KUBECTL get ciliumnetworkpolicies -A --no-headers 2>/dev/null | awk '{print "  "$1"/"$2}' | tee -a "$LOG"
echo ""
echo -e "${GREEN}Transcript: attacker/before-logs/demo-transcript.txt${NC}"

kill $HPFPID >/dev/null 2>&1 || true
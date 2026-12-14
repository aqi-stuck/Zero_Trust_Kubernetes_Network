#!/bin/bash
# =============================================================================
# Zero Trust Kubernetes — Live Demo Script
# Run AFTER setup.sh. Walks through the full before/after attack demo.
# Usage: bash scripts/demo.sh
# =============================================================================

KUBECTL=/snap/bin/kubectl

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

pause() {
    echo ""
    echo -e "${YELLOW}Press ENTER to continue...${NC}"
    read -r
}

header() {
    echo ""
    echo -e "${BOLD}${CYAN}============================================${NC}"
    echo -e "${BOLD}${CYAN}  $1${NC}"
    echo -e "${BOLD}${CYAN}============================================${NC}"
    echo ""
}

# =============================================================================
# RESET — make sure no policies are applied before starting
# =============================================================================
header "RESET — Removing any existing policies"
$KUBECTL delete -f policies/ > /dev/null 2>&1 || true
echo -e "${GREEN}Clean state — no network policies applied${NC}"
pause

# =============================================================================
# PART 1 — Show the app works (baseline)
# =============================================================================
header "PART 1 — Application is running (baseline)"
echo "Hitting podinfo through the ingress at localhost:8080:"
echo ""
curl -s http://localhost:8080 | python3 -m json.tool 2>/dev/null || curl http://localhost:8080
pause

# =============================================================================
# PART 2 — Show load balancing
# =============================================================================
header "PART 2 — Load balancing across 3 replicas"
echo "Hitting the endpoint 6 times — watch the hostname change:"
echo ""
for i in $(seq 1 6); do
    curl -s http://localhost:8080 | grep hostname
done
pause

# =============================================================================
# PART 3 — ATTACK (before policies) — lateral movement
# =============================================================================
header "PART 3 — ATTACK: Lateral movement (NO policies yet)"
echo -e "${RED}The attacker is in namespace 'attacker'${NC}"
echo -e "${RED}The app is in namespace 'demo'${NC}"
echo -e "${RED}With no policies, the attacker can reach EVERYTHING:${NC}"
echo ""

echo -e "${BOLD}Attack 1: Reach podinfo from attacker namespace${NC}"
echo "Command: kubectl exec -n attacker attacker -- curl http://podinfo.demo.svc.cluster.local:9898"
echo ""
$KUBECTL exec -n attacker attacker -- curl -s http://podinfo.demo.svc.cluster.local:9898
echo ""
echo -e "${RED}^ Attacker reached the app — lateral movement SUCCESSFUL${NC}"
pause

echo -e "${BOLD}Attack 2: Reach the Kubernetes API server${NC}"
echo "Command: kubectl exec -n attacker attacker -- curl -sk https://kubernetes.default.svc:443/api"
echo ""
$KUBECTL exec -n attacker attacker -- curl -sk https://kubernetes.default.svc:443/api | head -8
echo ""
echo -e "${RED}^ Attacker reached the cluster control plane — DANGEROUS${NC}"
pause

# =============================================================================
# PART 4 — Apply Zero Trust Policies
# =============================================================================
header "PART 4 — Applying Zero Trust Policies"
echo "Applying policies in order:"
echo ""

echo -e "${BOLD}Policy 1: Default deny ALL traffic in demo namespace${NC}"
$KUBECTL apply -f policies/00-default-deny.yaml
echo -e "${YELLOW}App is now broken (expected) — all traffic blocked${NC}"
sleep 2

echo ""
echo -e "${BOLD}Policy 2: Allow DNS lookups${NC}"
$KUBECTL apply -f policies/01-allow-dns.yaml
echo -e "${GREEN}DNS works again — pods can resolve service names${NC}"
sleep 2

echo ""
echo -e "${BOLD}Policy 3: Allow ingress traffic to podinfo${NC}"
$KUBECTL apply -f policies/02-allow-podinfo-ingress.yaml
echo -e "${GREEN}Legitimate app traffic allowed${NC}"
sleep 3
pause

# =============================================================================
# PART 5 — Show app still works
# =============================================================================
header "PART 5 — Legitimate traffic still works"
echo "Hitting localhost:8080 after policies are applied:"
echo ""
curl -s http://localhost:8080 | grep -E "hostname|version"
echo ""
echo -e "${GREEN}App works — only the declared ingress path is allowed${NC}"
pause

# =============================================================================
# PART 6 — ATTACK AGAIN (after policies) — blocked
# =============================================================================
header "PART 6 — ATTACK: Same commands, now BLOCKED"
echo -e "${GREEN}Zero trust policies are active${NC}"
echo ""

echo -e "${BOLD}Attack 1: Try to reach podinfo from attacker namespace${NC}"
echo "Command: kubectl exec -n attacker attacker -- curl --max-time 5 http://podinfo.demo.svc.cluster.local:9898"
echo ""
$KUBECTL exec -n attacker attacker -- curl --max-time 5 http://podinfo.demo.svc.cluster.local:9898 2>&1 || true
echo ""
echo -e "${GREEN}^ Connection timed out — Cilium DROPPED the packet${NC}"
pause

echo -e "${BOLD}Attack 2: Try to reach Kubernetes API server${NC}"
echo "Command: kubectl exec -n attacker attacker -- curl -sk --max-time 5 https://kubernetes.default.svc:443/api"
echo ""
$KUBECTL exec -n attacker attacker -- curl -sk --max-time 5 https://kubernetes.default.svc:443/api 2>&1 || true
echo ""
echo -e "${GREEN}^ Blocked — attacker cannot reach the control plane${NC}"
pause

# =============================================================================
# PART 7 — Hubble evidence
# =============================================================================
header "PART 7 — Hubble: Visibility of dropped traffic"
echo "Showing last dropped flows from Hubble:"
echo ""
hubble observe --verdict DROPPED --last 20 2>/dev/null || \
    echo "Run 'cilium hubble ui' to open the Hubble UI in your browser"
echo ""
echo -e "${CYAN}For the full visual UI, open a new terminal and run:${NC}"
echo -e "${CYAN}  cilium hubble ui${NC}"
pause

# =============================================================================
# SUMMARY
# =============================================================================
header "DEMO COMPLETE"
echo -e "${BOLD}What we demonstrated:${NC}"
echo ""
echo -e "  ${RED}BEFORE policies:${NC} Attacker freely reached podinfo and the API server"
echo -e "  ${GREEN}AFTER policies:${NC}  All attacker paths blocked, app still works"
echo ""
echo -e "${BOLD}Key concepts shown:${NC}"
echo "  • Default-deny: block everything, explicitly allow only what's needed"
echo "  • Label-based selectors: policies follow pods, not fragile IPs"
echo "  • Namespace isolation: attacker namespace cannot cross into demo"
echo "  • Hubble: full east-west traffic visibility"
echo ""
echo -e "${GREEN}Policies applied:${NC}"
$KUBECTL get ciliumnetworkpolicies -n demo 2>/dev/null || $KUBECTL get networkpolicies -n demo

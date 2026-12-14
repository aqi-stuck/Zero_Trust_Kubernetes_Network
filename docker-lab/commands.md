# Week 1 — Docker Networking Commands Log

All commands run on WSL2 Ubuntu. Run in order.

---

## Setup: Configure Docker mirror (needed because Docker Hub CDN was unreachable)

```bash
# /etc/docker/daemon.json was updated to add registry mirror:
# "registry-mirrors": ["https://mirror.gcr.io"]
sudo systemctl restart docker

docker pull nginx:alpine   # 103 MB
docker pull alpine         # 13 MB
```

---

## Task 1: Default bridge — IP works, name DNS does not

```bash
# Start two containers (land on default bridge automatically)
docker run -d --name zt-c1 nginx:alpine
docker run -d --name zt-c2 alpine sleep 3600

# Get zt-c1's IP
docker inspect -f '{{range.NetworkSettings.Networks}}{{.IPAddress}}{{end}}' zt-c1
# Output: 172.17.0.3

# TEST 1 — connect by IP (WORKS)
docker exec zt-c2 wget -qO- http://172.17.0.3
# Output: nginx welcome HTML ✅

# TEST 2 — connect by name (FAILS — no DNS on default bridge)
docker exec zt-c2 ping -c 2 zt-c1
# Output: ping: bad address 'zt-c1' ❌
```

**Observation:** The default bridge (`172.17.0.0/16`) routes packets by IP but has no embedded DNS.
Any container-to-container communication must use hard-coded IPs — fragile and unscalable.

---

## Task 2: Custom bridge — name DNS works

```bash
# Create the custom bridge
docker network create demo-net
# Subnet assigned: 172.19.0.0/16, Gateway: 172.19.0.1

# Start two containers on the custom bridge
docker run -d --name zt-n1 --network demo-net nginx:alpine
docker run -d --name zt-n2 --network demo-net alpine sleep 3600

# TEST 3 — connect by name (WORKS — custom bridge has embedded DNS)
docker exec zt-n2 ping -c 3 zt-n1
# Output:
# PING zt-n1 (172.19.0.2): 56 data bytes
# 64 bytes from 172.19.0.2: seq=0 ttl=64 time=1.602 ms
# 64 bytes from 172.19.0.2: seq=1 ttl=64 time=0.080 ms
# 64 bytes from 172.19.0.2: seq=2 ttl=64 time=0.092 ms
# 0% packet loss ✅
```

**Observation:** Docker's custom bridge injects an embedded DNS resolver (127.0.0.11) that resolves
container names. This is the same mechanism Kubernetes uses via CoreDNS for pod-to-pod communication.

---

## Task 3: Port mapping

```bash
# Map host port 8888 to container port 80
docker run -d --name zt-pm -p 8888:80 nginx:alpine

# Hit it from the host (WSL2)
wget -qO- http://localhost:8888
# Output: nginx welcome HTML ✅
```

**Observation:** `-p hostPort:containerPort` creates a NAT rule via iptables. The host port is reachable
from outside the container network, which is how `NodePort` services work in Kubernetes.

---

## Task 4: Inspect subnet and gateway

```bash
docker network inspect demo-net
# Key fields:
#   Subnet:  172.19.0.0/16
#   Gateway: 172.19.0.1
#   zt-n1:   172.19.0.2
#   zt-n2:   172.19.0.3
# Full output saved to: docker-lab/network-inspect.json
```

---

## Task 5: Flat network "before" picture

All containers on the same network can reach all others — no isolation, no policy enforcement.
This is the baseline that motivates adding network policies in Week 5.

```
zt-c1 (nginx) ←→ zt-c2 (alpine)   default bridge, IP only
zt-n1 (nginx) ←→ zt-n2 (alpine)   demo-net, IP + name DNS
zt-pm (nginx)                       port-mapped to host :8888
```

---

## Cleanup (run after screenshots are taken)

```bash
docker rm -f zt-c1 zt-c2 zt-n1 zt-n2 zt-pm
docker network rm demo-net
```

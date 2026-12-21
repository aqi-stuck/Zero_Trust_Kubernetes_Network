#!/bin/bash
# Patch Traefik HTTP NodePort to 30080 so k3d's 8080 host mapping reaches it.
/snap/bin/kubectl patch svc traefik -n kube-system --type=json \
  -p='[{"op":"replace","path":"/spec/ports/0/nodePort","value":30080}]'
/snap/bin/kubectl get svc traefik -n kube-system

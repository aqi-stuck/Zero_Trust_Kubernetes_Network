# Zero-Trust Kubernetes Network Project: Checklist

Suggested weeks. Change them to match your real deadline.

## Before You Start: Proposal and Checks

- [ ] Proofread the proposal PDF (name, registration number, date, Sir Ahsan Naseer on the cover)
- [ ] Submit the proposal on Microsoft Teams before the end of the week
- [ ] Check Docker works in WSL: `docker --version` and `docker compose version`
- [ ] Check free RAM (aim for about 6 GB) and free disk space
- [ ] Install kubectl, Helm and kind (or k3d) in WSL
- [ ] Create the GitHub repo with folders: docker-lab, cluster, app, policies, attacker, docs, screenshots
- [ ] Start downloading big images early (slow connection): kindest/node, Cilium images, demo app images
- [ ] Learn Kubernetes basics: pods, deployments, services, namespaces, `kubectl` (KodeKloud course)

## Week 1: Docker Networking Phase

- [ ] Run two containers on the default bridge and test connecting them by IP
- [ ] Show that the default bridge has no container name DNS
- [ ] Create a custom bridge network and show containers finding each other by name
- [ ] Try port mapping (`-p`) and show the host port reaching a container
- [ ] Look at the subnet and gateway with `docker network inspect`
- [ ] Capture a TCP handshake and an HTTP request with tcpdump or Wireshark
- [ ] Show that every container on one network can reach every other (the flat network "before" picture)
- [ ] Save screenshots and commands in `docker-lab/`

## Week 2: Kubernetes Cluster and Demo App

- [ ] Write a kind config for a multi-node cluster (1 control plane, 2 workers) with the default CNI disabled
- [ ] Create the cluster and check with `kubectl get nodes`
- [ ] Run `docker ps` and screenshot the nodes as containers
- [ ] Deploy the demo app (podinfo, or Online Boutique if RAM allows) in its own namespace
- [ ] Expose it with a Service (ClusterIP, then NodePort)
- [ ] Install an Ingress controller and route by host or path
- [ ] Show load balancing across replicas (each response shows the pod name)
- [ ] Show service discovery: resolve a service name from inside a pod (CoreDNS)
- [ ] Note the pod CIDR and service CIDR

## Week 3: The Attacker and the "Before" Demo

- [ ] Write a small attacker Dockerfile (nmap, curl, netcat) and put it in `attacker/`
- [ ] Build the image and load it into the cluster (`kind load docker-image`)
- [ ] Run the attacker pod in the cluster
- [ ] Scan the cluster from the attacker pod and list open services
- [ ] Reach the database (or the backend service) from the attacker pod
- [ ] Save screenshots and logs as the "before" proof

## Week 4: Cilium and Hubble

- [ ] Install Cilium with Helm (check it works on WSL2)
- [ ] If Cilium fails on WSL2, switch to Calico and note why in the report
- [ ] Check Cilium status with `cilium status`
- [ ] Enable Hubble and open the UI or use the Hubble CLI
- [ ] Watch live flows between the demo services
- [ ] Take a Hubble screenshot of normal traffic (all allowed)
- [ ] Confirm the app still works after switching the network layer

## Week 5: Zero-Trust Policies

- [ ] Write a default-deny policy for the namespace
- [ ] Show the app breaks and note which flows get dropped in Hubble
- [ ] Allow DNS traffic (or nothing resolves)
- [ ] Add allow rules only for the needed paths (for example frontend to backend, backend to database)
- [ ] Confirm the app works again
- [ ] Add one Layer 7 rule (allow only specific HTTP methods and paths)
- [ ] Run the attacker again: scan and database access should now fail
- [ ] Take Hubble screenshots of dropped traffic and allowed traffic
- [ ] Keep every policy YAML in `policies/` with a short comment on what it does

## Week 6: Optional Extras and Documentation

- [ ] Optional: Prometheus and Grafana graph of forwarded vs dropped traffic
- [ ] Optional: capture packets again inside the cluster and compare with the Docker phase
- [ ] Write the README (setup steps, commands, how to reproduce)
- [ ] Draw one diagram of the final architecture
- [ ] Write the report comparing three stages: flat Docker network, Kubernetes default allow, zero trust with Cilium
- [ ] Describe limits honestly (local single-machine cluster, simulated attacker, simple demo app)
- [ ] Collect all screenshots into `screenshots/`

## Final Week: Demo and Submission

- [ ] Script the two-minute demo: attack works, apply policy, attack fails, show Hubble
- [ ] Rehearse the demo at least twice
- [ ] Record a screen capture as a backup in case the live demo fails
- [ ] Practice answers to likely questions (what is zero trust, why default deny, what is lateral movement, why labels instead of IPs)
- [ ] Push the final code to GitHub and check the repo opens without errors
- [ ] Do not commit big files or secrets
- [ ] Submit the report and links as the instructor asks

## If You Fall Behind

- [ ] Use podinfo instead of Online Boutique
- [ ] Use a single worker node
- [ ] Switch to Calico if Cilium causes trouble, and skip the Layer 7 rule
- [ ] Skip Prometheus and Grafana
- [ ] Keep the before and after attack demo, because it is the core of the project

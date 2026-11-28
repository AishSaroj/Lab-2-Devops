#!/usr/bin/env bash
# Experiment 1 — Deploy to Minikube with Deployment + Service (+ ConfigMap), verify pods
source "$(dirname "$0")/lib.sh"
start_log exp1-k8s-deploy

section "Cluster"
minikube status >/dev/null 2>&1 || run minikube start --driver=docker
run minikube status
run kubectl cluster-info
run kubectl get nodes -o wide

section "Build the image and load it into Minikube"
k8s_build v1 v1
run "minikube image ls | grep devops-lab2-app"

section "Apply manifests"
run kubectl apply -f k8s/configmap.yaml
run kubectl apply -f k8s/deployment.yaml
run kubectl apply -f k8s/service.yaml
run kubectl rollout status deployment/devops-lab2-deployment --timeout=180s

section "Verify"
run kubectl get configmap devops-lab2-config -o yaml
run kubectl get deployment devops-lab2-deployment -o wide
run kubectl get replicaset -l app=devops-lab2-app
run kubectl get pods -l app=devops-lab2-app -o wide
run kubectl get service devops-lab2-service -o wide
run kubectl get endpointslices -l kubernetes.io/service-name=devops-lab2-service
run kubectl describe deployment devops-lab2-deployment
POD=$(kubectl get pods -l app=devops-lab2-app -o jsonpath='{.items[0].metadata.name}')
run kubectl logs "$POD"
note "Env vars injected from the ConfigMap"
run "kubectl exec $POD -- printenv | grep -E 'NODE_ENV|PORT=|APP_'"

section "Access the Service"
note "From inside the cluster (Service DNS name, load-balanced across pods):"
run "incluster 'for i in 1 2 3 4 5 6; do curl -s http://devops-lab2-service/; echo; done'"
note "From the host via NodePort ($(minikube ip):30080) — on Windows/macOS use: minikube service devops-lab2-service --url"
run "kubectl port-forward service/devops-lab2-service 8081:80 >/dev/null 2>&1 & PF=\$!; sleep 6; curl -s http://localhost:8081/health; echo; kill \$PF 2>/dev/null"

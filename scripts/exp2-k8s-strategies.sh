#!/usr/bin/env bash
# Experiment 2 — Scaling, rolling update, failed update, rollback
source "$(dirname "$0")/lib.sh"
start_log exp2-k8s-strategies

D=deployment/devops-lab2-deployment
versions() { incluster 'for i in 1 2 3 4 5 6 7 8; do curl -s http://devops-lab2-service/; echo; done' | sed -nE 's/.*"version":"([^"]*)".*"hostname":"([^"]*)".*/version=\1  pod=\2/p'; }

section "Starting state"
run kubectl apply -f k8s/
run kubectl rollout status $D --timeout=180s
run "kubectl annotate $D kubernetes.io/change-cause='initial deploy v1' --overwrite"
run kubectl get pods -l app=devops-lab2-app

section "Scaling — manual scale up to 5 replicas"
run kubectl scale $D --replicas=5
run kubectl rollout status $D --timeout=180s
run kubectl get pods -l app=devops-lab2-app -o wide
note "Requests are load-balanced across all 5 pods"
run versions

section "Scaling — scale down to 3 replicas"
run kubectl scale $D --replicas=3
run sleep 5
run kubectl get pods -l app=devops-lab2-app
run kubectl get deployment devops-lab2-deployment

section "Rolling update v1 -> v2 (maxSurge=1, maxUnavailable=0)"
k8s_build v2 v2
run kubectl set image $D app=devops-lab2-app:v2
run "kubectl annotate $D kubernetes.io/change-cause='rolling update to v2' --overwrite"
note "Pods are replaced one at a time; old pods are removed only after new ones are Ready"
run "kubectl get pods -l app=devops-lab2-app -w --request-timeout=45s 2>/dev/null | head -40 & sleep 1; kubectl rollout status $D --timeout=180s; wait"
run kubectl get replicaset -l app=devops-lab2-app
run "kubectl get pods -l app=devops-lab2-app -o custom-columns=POD:.metadata.name,IMAGE:.spec.containers[0].image,STATUS:.status.phase"
run versions
run kubectl rollout history $D

section "Failed update to v3 (image does not exist)"
run kubectl set image $D app=devops-lab2-app:v3-broken
run "kubectl annotate $D kubernetes.io/change-cause='broken update v3' --overwrite"
run "kubectl rollout status $D --timeout=40s || echo 'ROLLOUT STUCK — new pod cannot start'"
run kubectl get pods -l app=devops-lab2-app
note "maxUnavailable=0 keeps all v2 pods serving traffic while v3 is broken:"
run versions

section "Rollback"
run kubectl rollout undo $D
run kubectl rollout status $D --timeout=180s
run kubectl get pods -l app=devops-lab2-app
run versions
run kubectl rollout history $D
note "Roll back further, to a specific revision (v1)"
REV=$(kubectl rollout history $D | awk '/initial deploy v1/ {print $1}' | tail -1)
run kubectl rollout undo $D --to-revision="$REV"
run kubectl rollout status $D --timeout=180s
run versions
run kubectl rollout history $D

section "Autoscaling (HPA) — scale on CPU load"
run minikube addons enable metrics-server
run kubectl -n kube-system rollout status deployment/metrics-server --timeout=180s
note "Waiting for the Metrics API to report pod usage..."
for _ in $(seq 1 24); do kubectl top pods -l app=devops-lab2-app >/dev/null 2>&1 && break; sleep 5; done
run kubectl top pods -l app=devops-lab2-app
run kubectl autoscale $D --cpu=50% --min=2 --max=6
note "Generate load: 3 pods hammering the Service"
run kubectl create deployment load-gen --image=busybox --replicas=3 -- sh -c "'while true; do wget -q -O- http://devops-lab2-service/ >/dev/null; done'"
for i in 1 2 3 4 5 6 7 8; do sleep 15; run kubectl get hpa devops-lab2-deployment --no-headers; done
run kubectl top pods -l app=devops-lab2-app
run kubectl get pods -l app=devops-lab2-app
run kubectl describe hpa devops-lab2-deployment
note "Stop the load — HPA scales back down after its stabilisation window (~5 min)"
run kubectl delete deployment load-gen
run kubectl delete hpa devops-lab2-deployment

section "Restore desired state from manifests"
run kubectl apply -f k8s/
run kubectl rollout status $D --timeout=180s
run kubectl get deploy,rs,pods,svc -l app=devops-lab2-app

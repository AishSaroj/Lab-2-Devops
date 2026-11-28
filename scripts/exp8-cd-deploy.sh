#!/usr/bin/env bash
# Experiment 8 — Continuous deployment: the same steps the GitHub Actions
# "deploy" job runs, executable locally against Minikube.
#   test -> build image tagged with git SHA -> kubectl apply -> set image
#   -> wait for rollout -> smoke test -> auto-rollback on failure
source "$(dirname "$0")/lib.sh"
start_log exp8-cd-deploy
set -o pipefail

D=deployment/devops-lab2-deployment
TAG=$(git rev-parse --short HEAD 2>/dev/null || date +%s)
fail() { echo "DEPLOY FAILED — rolling back"; kubectl rollout undo $D; kubectl rollout status $D --timeout=120s; exit 1; }

section "Stage 1: test"
run npm test -- --silent || exit 1

section "Stage 2: build image devops-lab2-app:$TAG"
k8s_build "$TAG" "$TAG" || exit 1

section "Stage 3: apply manifests"
run kubectl apply -f k8s/
run kubectl set image $D app="devops-lab2-app:$TAG"
run "kubectl annotate $D kubernetes.io/change-cause='CD deploy $TAG' --overwrite"

section "Stage 4: wait for rollout"
run kubectl rollout status $D --timeout=180s || fail

section "Stage 5: smoke test"
run "incluster 'curl -fsS http://devops-lab2-service/health && echo && curl -fsS http://devops-lab2-service/'" || fail
run kubectl get deploy,rs,pods -l app=devops-lab2-app
run kubectl rollout history $D
echo; echo "DEPLOY SUCCEEDED: devops-lab2-app:$TAG"

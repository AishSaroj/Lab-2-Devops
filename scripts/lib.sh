#!/usr/bin/env bash
# Shared helpers: every command is echoed with a "$" prompt and its
# output is captured, so each outputs/*.log is a full transcript.
export MSYS_NO_PATHCONV=1          # stop Git Bash rewriting /paths on Windows
cd "$(dirname "$0")/.." || exit 1
mkdir -p outputs

# Host path usable by docker -v on Windows (C:/...) and Linux/macOS alike
HOST_PWD="$(pwd -W 2>/dev/null || pwd)"

section() { printf '\n==================== %s ====================\n' "$*"; }
run()     { printf '\n$ %s\n' "$*"; eval "$@"; }
note()    { printf '\n# %s\n' "$*"; }

start_log() { exec > >(tee "outputs/$1.log") 2>&1; echo "# $1 — $(date)"; }

# Build an image on the host and load it into Minikube's container runtime
# usage: k8s_build <tag> <app-version>
k8s_build() {
  run docker build -q -t "devops-lab2-app:$1" --build-arg APP_VERSION="$2" . &&
  run minikube image load "devops-lab2-app:$1"
}

# Run a shell snippet in a throwaway curl pod inside the cluster and print
# its output. Returns 0 only if the snippet exited successfully.
incluster() {
  local n="curl-$RANDOM" phase=""
  kubectl run "$n" --restart=Never --image=curlimages/curl --command -- sh -c "$1" >/dev/null || return 1
  for _ in $(seq 1 90); do
    phase=$(kubectl get pod "$n" -o jsonpath='{.status.phase}' 2>/dev/null)
    [ "$phase" = Succeeded ] || [ "$phase" = Failed ] && break
    sleep 1
  done
  kubectl logs "$n"; echo
  kubectl delete pod "$n" --wait=false >/dev/null 2>&1
  [ "$phase" = Succeeded ]
}

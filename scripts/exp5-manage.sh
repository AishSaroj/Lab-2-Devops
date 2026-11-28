#!/usr/bin/env bash
# Experiment 5 — Manage containers & images, tag/push to a registry, Docker Compose
source "$(dirname "$0")/lib.sh"
start_log exp5-manage

docker rm -f lab2-app lab2-registry >/dev/null 2>&1
docker build -q -t devops-lab2-app:v1 . >/dev/null

section "List containers and images"
run docker run -d --name lab2-app -p 3000:3000 devops-lab2-app:v1
run docker ps
run "docker ps -a --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'"
run docker images

section "Stop / start / restart / remove"
run docker stop lab2-app
run "docker ps -a --filter name=lab2-app --format '{{.Names}}: {{.Status}}'"
run docker start lab2-app
run "docker ps -a --filter name=lab2-app --format '{{.Names}}: {{.Status}}'"
run docker restart lab2-app
run "docker ps -a --filter name=lab2-app --format '{{.Names}}: {{.Status}}'"
run docker rm -f lab2-app
run "docker ps -a --filter name=lab2-app"

section "Tag and push to a registry"
note "A private registry (registry:2) runs locally on port 5000"
run docker run -d --name lab2-registry -p 5000:5000 registry:2
run sleep 3
run docker tag devops-lab2-app:v1 localhost:5000/devops-lab2-app:v1
run docker images localhost:5000/devops-lab2-app
run docker push localhost:5000/devops-lab2-app:v1
run curl -s http://localhost:5000/v2/_catalog
run curl -s http://localhost:5000/v2/devops-lab2-app/tags/list
note "Prove the push worked: delete the local copy and pull it back"
run docker rmi localhost:5000/devops-lab2-app:v1
run docker pull localhost:5000/devops-lab2-app:v1
note "Docker Hub uses the same steps: docker login; docker tag devops-lab2-app:v1 <user>/devops-lab2-app:v1; docker push <user>/devops-lab2-app:v1"
note "CI pushes to GitHub Container Registry (ghcr.io) — see .github/workflows/ci-cd.yml"

section "Docker Compose (nginx -> app)"
run cat docker-compose.yml
run docker compose up -d --build --wait --quiet-pull
run docker compose ps
run docker network ls --filter name=lab2
run curl -s http://localhost:8080/
run curl -s http://localhost:8080/health
run docker compose logs --tail 5
run docker compose down
run docker compose ps

section "Cleanup"
run docker rm -f lab2-registry
run docker image prune -f

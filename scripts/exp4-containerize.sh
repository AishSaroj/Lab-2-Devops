#!/usr/bin/env bash
# Experiment 4 — Containerize the app: Dockerfile, build, run, image layers
source "$(dirname "$0")/lib.sh"
start_log exp4-containerize

docker rm -f lab2-app >/dev/null 2>&1

section "Build the image"
run docker build -t devops-lab2-app:v1 .

section "Image details"
run docker images devops-lab2-app
note "Each Dockerfile instruction becomes a layer (0B layers are metadata only)"
run docker history devops-lab2-app:v1
run "docker image inspect devops-lab2-app:v1 --format 'Layers: {{len .RootFS.Layers}}  Size: {{.Size}} bytes  User: {{.Config.User}}'"

section "Run the container"
run docker run -d --name lab2-app -p 3000:3000 devops-lab2-app:v1
run sleep 15
run docker ps --filter name=lab2-app
run curl -s http://localhost:3000/
run curl -s http://localhost:3000/about

section "Container behaviour"
run docker logs lab2-app
run "docker inspect lab2-app --format 'Health: {{.State.Health.Status}}  PID: {{.State.Pid}}  IP: {{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}'"
note "Runs as non-root user defined in the Dockerfile"
run docker exec lab2-app whoami
run docker exec lab2-app ls /app
run docker stats --no-stream lab2-app
note "Hostname inside the container = container ID"
run docker exec lab2-app hostname

#!/usr/bin/env bash
# Experiment 7 — Docker networking: container-to-container by name and by IP
source "$(dirname "$0")/lib.sh"
start_log exp7-network

docker rm -f web client d-web d-client >/dev/null 2>&1
docker network rm lab2-net >/dev/null 2>&1
docker build -q -t devops-lab2-app:v1 . >/dev/null

section "Create a user-defined bridge network"
run docker network create --driver bridge --subnet 172.28.0.0/16 lab2-net
run docker network ls

section "Start two containers on the network"
run docker run -d --name web --network lab2-net devops-lab2-app:v1
run docker run -d --name client --network lab2-net alpine sleep 3600
run sleep 12
run "docker network inspect lab2-net --format '{{range .Containers}}{{.Name}} -> {{.IPv4Address}}{{println}}{{end}}'"
WEB_IP=$(docker inspect -f '{{(index .NetworkSettings.Networks "lab2-net").IPAddress}}' web)
CLIENT_IP=$(docker inspect -f '{{(index .NetworkSettings.Networks "lab2-net").IPAddress}}' client)
echo "web IP = $WEB_IP   client IP = $CLIENT_IP"

section "Communication using the container NAME (Docker embedded DNS)"
run docker exec client nslookup web
run docker exec client ping -c 3 web
run docker exec client wget -qO- http://web:3000/

section "Communication using the container IP ADDRESS"
run docker exec client ping -c 3 "$WEB_IP"
run docker exec client wget -qO- "http://$WEB_IP:3000/health"
note "Reverse direction: web -> client by name"
run docker exec web ping -c 2 client

section "Contrast — default bridge network has no name resolution"
run docker run -d --name d-web devops-lab2-app:v1
run docker run -d --name d-client alpine sleep 3600
D_WEB_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' d-web)
run "docker exec d-client ping -c 2 d-web || echo 'NAME RESOLUTION FAILS on the default bridge'"
run docker exec d-client ping -c 2 "$D_WEB_IP"
note "Isolation: a container on lab2-net cannot reach one on the default bridge"
run "docker exec client ping -c 2 -W 2 $D_WEB_IP || echo 'UNREACHABLE - networks are isolated'"

section "Cleanup"
run docker rm -f web client d-web d-client
run docker network rm lab2-net

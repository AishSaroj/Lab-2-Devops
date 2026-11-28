#!/usr/bin/env bash
# Experiment 6 — Docker storage: container layer vs named volume vs bind mount
source "$(dirname "$0")/lib.sh"
start_log exp6-storage

docker rm -f c-layer c-vol1 c-vol2 c-bind1 c-bind2 >/dev/null 2>&1
docker volume rm lab2-data >/dev/null 2>&1
rm -rf bind-data

section "Part A — data in the container's writable layer is lost"
run docker run -d --name c-layer alpine sleep 3600
run "docker exec c-layer sh -c 'echo \"written at \$(date)\" > /tmp/notes.txt && cat /tmp/notes.txt'"
run docker rm -f c-layer
note "Same image, new container: the file is gone"
run "docker run --rm --name c-layer alpine sh -c 'cat /tmp/notes.txt || echo \"FILE NOT FOUND - data was lost with the container\"'"

section "Part B — Docker named volume survives the container"
run docker volume create lab2-data
run docker volume ls --filter name=lab2-data
run docker volume inspect lab2-data
run "docker run --name c-vol1 -v lab2-data:/data alpine sh -c 'echo \"saved by c-vol1 at \$(date)\" > /data/notes.txt && cat /data/notes.txt'"
run docker rm -f c-vol1
note "c-vol1 is deleted — mount the same volume in a brand-new container"
run "docker run --name c-vol2 -v lab2-data:/data alpine sh -c 'cat /data/notes.txt; echo \"appended by c-vol2\" >> /data/notes.txt; cat /data/notes.txt'"
run docker rm -f c-vol2

section "Part C — bind mount: a host folder mapped into the container"
run mkdir -p bind-data
run "echo 'created on the HOST' > bind-data/host.txt"
run "docker run --name c-bind1 -v '$HOST_PWD/bind-data:/data' alpine sh -c 'cat /data/host.txt; echo \"written by container c-bind1\" > /data/container.txt'"
run docker rm -f c-bind1
note "Container deleted, but the file it wrote is on the host"
run ls -l bind-data
run cat bind-data/container.txt
note "Edit on the host -> visible instantly in a new container"
run "echo 'edited on host' >> bind-data/host.txt"
run "docker run --name c-bind2 -v '$HOST_PWD/bind-data:/data' alpine cat /data/host.txt"
run docker rm -f c-bind2

section "Cleanup"
run docker volume rm lab2-data
run rm -rf bind-data

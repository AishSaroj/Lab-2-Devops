# Containerization & Kubernetes Orchestration — Lab 2 Report

**Roll no:** 2301010320 · **Date:** 28 Nov 2026
**Repository:** `2301010320-devops-lab2`

All command output quoted here is copied from the transcripts in `outputs/`, which the scripts in `scripts/` wrote during the actual runs.

---

## 1. Objective

Containerize a Node.js web application with Docker and manage its images and containers. Show Docker storage and networking. Deploy, scale, update and roll back the application on a Kubernetes (Minikube) cluster, and automate the deployment with a CI/CD pipeline.

## 2. Environment

| Component | Version |
|---|---|
| Host OS | Windows 11 (Docker Desktop on WSL2) |
| Docker Engine / Compose | 29.7.2 / v5.4.0 |
| Minikube | v1.39.0, docker driver, single node, containerd 2.3.4 runtime |
| Kubernetes server / kubectl | v1.37.0 / v1.36.1 |
| Application | Node.js 18 + Express 4 |

## 3. Application

A small REST API with three endpoints:

| Endpoint | Purpose |
|---|---|
| `GET /` | Returns `version` and `hostname`. The hostname is the container ID or pod name, so load balancing and rolling updates show up in the responses |
| `GET /about` | Project metadata |
| `GET /health` | Health check for the Docker `HEALTHCHECK` and the Kubernetes liveness and readiness probes |

The version is baked into each image with `--build-arg APP_VERSION=...`, so every image tag reports its own version.

## 4. Architecture

```
                         ┌───────────────────── GitHub ─────────────────────┐
  git push ─────────────▶│ Actions: test ─▶ build & push (ghcr.io) ─▶ deploy │
                         └──────────────────────────────────┬───────────────┘
                                                            │ kubectl apply / set image
                                                            ▼
┌──────────────────────────── Minikube node (192.168.49.2) ───────────────────────────┐
│                                                                                     │
│   ConfigMap devops-lab2-config ──envFrom──┐                                         │
│                                           ▼                                         │
│   Deployment devops-lab2-deployment ─▶ ReplicaSet ─▶ Pod ─┬─ Pod ─┬─ ... (2..6)     │
│      RollingUpdate maxSurge=1               (image devops-lab2-app:<tag>, :3000)    │
│      maxUnavailable=0                                     ▲       ▲                 │
│                                                           │       │ label           │
│   Service devops-lab2-service (NodePort) ── port 80 ──────┴───────┘ app=devops-lab2-app
│      nodePort 30080                                                                 │
│   HPA (cpu 50%, min 2, max 6)  ──scales──▶ Deployment                               │
└─────────────────────────────────────────────────────────────────────────────────────┘
               ▲
   client ─────┘  minikube service --url  /  kubectl port-forward  /  <node-ip>:30080

Docker Compose (local):   client :8080 ─▶ nginx ──(lab2-net, DNS "app")──▶ app :3000
```

**Kubernetes objects**

| Object | File | Key settings |
|---|---|---|
| ConfigMap | `k8s/configmap.yaml` | `NODE_ENV`, `PORT`, `APP_NAME`, injected with `envFrom` |
| Deployment | `k8s/deployment.yaml` | 2 replicas; `RollingUpdate` with `maxSurge: 1`, `maxUnavailable: 0`; requests 100m CPU / 64Mi; limits 250m / 128Mi; liveness and readiness probes on `/health`; `imagePullPolicy: Never` (image loaded into Minikube) |
| Service | `k8s/service.yaml` | `NodePort`, port 80 → targetPort 3000, nodePort 30080, selector `app=devops-lab2-app` |

---

## 5. Experiment 4 — Containerizing the application

**Dockerfile design** (`Dockerfile`)

- **Multi-stage build.** The `builder` stage runs `npm ci --omit=dev`. The production stage copies only `node_modules`, the source and `package*.json`, so dev tools such as jest and nodemon never reach the image.
- **Base image.** `node:18-alpine` keeps the image small.
- **Non-root user.** The app runs as `nodeuser` (uid 1001).
- **`COPY --chown`.** Ownership is set while copying, instead of in a separate `RUN chown -R` step.
- **Layer caching.** `package*.json` is copied before the source, so dependency layers are reused when only code changes.
- **Health and metadata.** The image declares `HEALTHCHECK`, `EXPOSE 3000` and `LABEL`s.

**Commands**

```bash
docker build -t devops-lab2-app:v1 .
docker history devops-lab2-app:v1
docker run -d --name lab2-app -p 3000:3000 devops-lab2-app:v1
docker ps; docker logs lab2-app; docker exec lab2-app whoami; docker stats --no-stream lab2-app
```

**Image layers** (`docker history`, top = newest)

```
CMD ["node" "src/app.js"]                         0B
HEALTHCHECK {...wget ... /health}                 0B
EXPOSE [3000/tcp]                                 0B
USER nodeuser                                     0B
COPY --chown=nodeuser:nodejs package*.json ./     197kB
COPY --chown=nodeuser:nodejs src/ ./src/          28.7kB
COPY --chown=nodeuser:nodejs /app/node_modules    4.98MB
WORKDIR /app                                      8.19kB
RUN addgroup -g 1001 ... adduser ...              41kB
ENV / ARG / LABEL                                 0B
--- node:18-alpine base layers (node runtime 122MB, alpine rootfs 8.5MB, ...) ---
```

```
Layers: 9  Size: 45712536 bytes  User: nodeuser
```

**Container behaviour**

```
STATUS: Up 16 seconds (healthy)    PORTS: 0.0.0.0:3000->3000/tcp
$ curl -s http://localhost:3000/
{"success":true,...,"version":"v1","hostname":"10f4cb67e53f","environment":"production",...}
$ docker exec lab2-app whoami        -> nodeuser
$ docker stats --no-stream lab2-app  -> CPU 0.00%   MEM 17.47MiB / 7.648GiB   PIDS 7
Health: healthy  IP: 172.17.0.2
```

**Observations**

- Only instructions that change the filesystem (`RUN`, `COPY`, `WORKDIR`) add layers with size. `ENV`, `LABEL`, `EXPOSE`, `USER` and `CMD` are metadata-only layers of 0 B.
- The first version used `RUN chown -R` after the copies. That duplicated `node_modules` into an extra 5.19 MB layer, because a layer stores every file it modifies. Switching to `COPY --chown` removed the layer: 10 → 9 layers, 46.50 MB → 45.71 MB.
- The container's hostname is its short container ID. The status changes from `health: starting` to `healthy` once the `HEALTHCHECK` passes.

> Screenshot: `screenshots/exp4-build-history.png`, `screenshots/exp4-run-curl.png`

---

## 6. Experiment 5 — Managing containers and images

**Lifecycle**

```
$ docker stop lab2-app      -> lab2-app: Exited (137) ...
$ docker start lab2-app     -> lab2-app: Up Less than a second (health: starting)
$ docker restart lab2-app   -> lab2-app: Up Less than a second
$ docker rm -f lab2-app     -> (no longer listed by docker ps -a)
```

**Tag and push to a registry.** A private registry (`registry:2`) runs locally on port 5000:

```
$ docker tag devops-lab2-app:v1 localhost:5000/devops-lab2-app:v1
$ docker push localhost:5000/devops-lab2-app:v1
v1: digest: sha256:e89702c30cf6... size: 856
$ curl -s http://localhost:5000/v2/_catalog                 -> {"repositories":["devops-lab2-app"]}
$ curl -s http://localhost:5000/v2/devops-lab2-app/tags/list -> {"name":"devops-lab2-app","tags":["v1"]}
$ docker rmi localhost:5000/devops-lab2-app:v1 && docker pull localhost:5000/devops-lab2-app:v1
Status: Downloaded newer image for localhost:5000/devops-lab2-app:v1
```

Docker Hub uses the same flow: `docker login` → `docker tag devops-lab2-app:v1 <user>/devops-lab2-app:v1` → `docker push`. The CI pipeline pushes to GitHub Container Registry (`ghcr.io/<owner>/devops-lab2-app:<sha>` and `:latest`).

**Docker Compose** (`docker-compose.yml`): nginx on host port 8080 acts as a reverse proxy to the app on network `lab2-net`. nginx starts only after the app's health check passes (`depends_on: condition: service_healthy`).

```
$ docker compose up -d --build --wait
NAME                             SERVICE   STATUS                   PORTS
2301010320-devops-lab2-app-1     app       Up 7 seconds (healthy)   3000/tcp
2301010320-devops-lab2-nginx-1   nginx     Up 1 second              0.0.0.0:8080->80/tcp
$ curl -s http://localhost:8080/  -> {"version":"v1-compose","hostname":"3af26972f52f",...}
nginx-1 | "GET / HTTP/1.1" 200 241
$ docker compose down   -> containers and network lab2-net removed
```

**Observations**

- `docker stop` sends SIGTERM, then SIGKILL after the grace period. Exit code 137 (128 + 9) means Node was killed, because it does not handle SIGTERM itself.
- A registry push uploads layers. When the image was pulled back, every layer already existed locally, so only the manifest had to be fetched.
- The app port is not published in Compose. Only nginx is reachable from the host, and nginx finds the app through Compose's built-in DNS (`http://app:3000`).

> Screenshot: `screenshots/exp5-lifecycle.png`, `screenshots/exp5-push.png`, `screenshots/exp5-compose.png`

---

## 7. Experiment 6 — Docker storage

| Part | What was done | Result |
|---|---|---|
| A. Container layer | Wrote `/tmp/notes.txt` in container `c-layer`, deleted the container, then started a new one from the same image | `cat: can't open '/tmp/notes.txt': No such file or directory`, so the **data is lost** |
| B. Named volume | `docker volume create lab2-data`; container `c-vol1` wrote `/data/notes.txt` and was deleted; new container `c-vol2` mounted the same volume | `c-vol2` read `saved by c-vol1 at ...` and appended to it, so the **data persisted** |
| C. Bind mount | Mounted host folder `bind-data/` at `/data`; container `c-bind1` wrote `container.txt` and was deleted; the host then edited `host.txt` | `container.txt` remained on the host, and `c-bind2` saw the host's edit straight away. The **data lives on the host** |

```
$ docker volume inspect lab2-data   -> "Mountpoint": "/var/lib/docker/volumes/lab2-data/_data"
$ docker run --name c-vol2 -v lab2-data:/data alpine sh -c 'cat /data/notes.txt; ...'
saved by c-vol1 at Sat Nov 28 14:39:10 UTC 2026
appended by c-vol2
$ docker run -v 'C:/Users/.../bind-data:/data' alpine cat /data/host.txt
created on the HOST
edited on host
```

**Observations**

- The writable container layer belongs to one container, and `docker rm` deletes it.
- **Named volumes** are managed by Docker under `/var/lib/docker/volumes/`, outlive containers, and can be shared between them. They suit databases and application state.
- **Bind mounts** map a specific host path. Changes show up in both directions immediately, which suits source code during development. They depend on the host's directory layout. On Windows the path must be in `C:/...` form.

> Screenshot: `screenshots/exp6-layer-loss.png`, `screenshots/exp6-volume.png`, `screenshots/exp6-bind.png`

---

## 8. Experiment 7 — Docker networking

User-defined bridge network `lab2-net` (subnet 172.28.0.0/16) with containers `web` (the app, 172.28.0.2) and `client` (alpine, 172.28.0.3).

```
$ docker exec client nslookup web            -> Address: 172.28.0.2
$ docker exec client ping -c 3 web           -> 3 packets transmitted, 3 received, 0% loss
$ docker exec client wget -qO- http://web:3000/          -> {"version":"v1","hostname":"7f6dcb2cfcdd",...}
$ docker exec client ping -c 3 172.28.0.2    -> 0% packet loss
$ docker exec client wget -qO- http://172.28.0.2:3000/health -> {"status":"healthy",...}
$ docker exec web ping -c 2 client           -> 0% packet loss (reverse direction)
```

For contrast, two containers on the **default** bridge network:

```
$ docker exec d-client ping -c 2 d-web       -> ping: bad address 'd-web'
$ docker exec d-client ping -c 2 172.17.0.2  -> 0% packet loss
$ docker exec client ping -c 2 172.17.0.2    -> 100% packet loss (different network, isolated)
```

**Observations**

- On a user-defined network, Docker's embedded DNS server (127.0.0.11) resolves container names to IPs. Names stay stable when a container is recreated with a new IP, so applications should use names.
- The default `bridge` network has no name resolution. Containers there can only use IPs (or the legacy `--link`).
- Separate bridge networks are isolated from each other. A container needs to join both networks to talk across them.

> Screenshot: `screenshots/exp7-by-name.png`, `screenshots/exp7-by-ip.png`

---

## 9. Experiment 1 — Deployment to Kubernetes (Minikube)

**Commands**

```bash
minikube start --driver=docker
docker build -t devops-lab2-app:v1 --build-arg APP_VERSION=v1 .
minikube image load devops-lab2-app:v1
kubectl apply -f k8s/configmap.yaml -f k8s/deployment.yaml -f k8s/service.yaml
kubectl rollout status deployment/devops-lab2-deployment
kubectl get deploy,rs,pods,svc,endpointslices -o wide
```

**Results**

```
deployment "devops-lab2-deployment" successfully rolled out

NAME                                      READY   STATUS    RESTARTS   IP           NODE
devops-lab2-deployment-867c7b4c5f-5b4hf   1/1     Running   0          10.244.0.26  minikube
devops-lab2-deployment-867c7b4c5f-j2v7z   1/1     Running   0          10.244.0.27  minikube

NAME                  TYPE       CLUSTER-IP       PORT(S)        SELECTOR
devops-lab2-service   NodePort   10.111.3.64      80:30080/TCP   app=devops-lab2-app

devops-lab2-service-9psld   IPv4   3000   10.244.0.26,10.244.0.27

Replicas:  2 desired | 2 updated | 2 total | 2 available | 0 unavailable
RollingUpdateStrategy:  0 max unavailable, 1 max surge

$ kubectl exec <pod> -- printenv      (from ConfigMap + image)
APP_VERSION=v1  NODE_ENV=production  PORT=3000  APP_NAME=devops-lab2-app
```

Six requests to `http://devops-lab2-service/` from a pod inside the cluster were split across both pods (`...-j2v7z` ×5, `...-5b4hf` ×1; kube-proxy picks a backend at random for each connection, so the split is not strictly round-robin). `GET /health` through `kubectl port-forward` returned `"status":"healthy"`.

**Observations**

- Problem found: `minikube image build --build-opt=build-arg=...` fails on the containerd runtime with `flag provided but not defined: -build-arg`. The pods first went to `ErrImageNeverPull`, because `imagePullPolicy: Never` means Kubernetes will only use an image already on the node. Building on the host and running `minikube image load` fixed it.
- The Service tracks pods through their label, not their IP. The EndpointSlice listed exactly the two Ready pod IPs.
- The readiness probe (10 s initial delay) controls when a pod receives traffic. The rollout went `0 of 2` → `1 of 2` → `successfully rolled out` as each pod passed its probe.

> Screenshot: `screenshots/exp1-apply-pods.png`, `screenshots/exp1-service-curl.png`

---

## 10. Experiment 2 — Deployment strategies and scaling

### 10.1 Manual scaling

| Action | Command | Result |
|---|---|---|
| Scale up | `kubectl scale deploy/devops-lab2-deployment --replicas=5` | 5/5 Running in about 15 s; 8 requests reached 4 different pods |
| Scale down | `kubectl scale ... --replicas=3` | 2 pods `Terminating`; deployment `3/3` |

### 10.2 Rolling update v1 → v2

```bash
docker build -t devops-lab2-app:v2 --build-arg APP_VERSION=v2 . && minikube image load devops-lab2-app:v2
kubectl set image deployment/devops-lab2-deployment app=devops-lab2-app:v2
kubectl rollout status deployment/devops-lab2-deployment
```

Pod watch during the update (3 replicas, `maxSurge=1`, `maxUnavailable=0`):

```
5846fd989d-kzgkw  0/1 ContainerCreating        <- new v2 pod (surge: 4 pods total)
5846fd989d-kzgkw  1/1 Running   (12s)          <- passes readiness
867c7b4c5f-jcs7x  1/1 Terminating              <- only then one v1 pod removed
5846fd989d-gfslx  0/1 -> 1/1 Running (12s)
867c7b4c5f-5b4hf  1/1 Terminating
5846fd989d-52mnr  0/1 -> 1/1 Running (12s)
867c7b4c5f-j2v7z  1/1 Terminating

ReplicaSets after the update:
devops-lab2-deployment-5846fd989d   3 3 3    (v2)
devops-lab2-deployment-867c7b4c5f   0 0 0    (v1, kept for rollback)
```

Afterwards, all 8 sampled requests returned `version=v2`.

### 10.3 Failed update and rollback

```
$ kubectl set image deployment/devops-lab2-deployment app=devops-lab2-app:v3-broken
$ kubectl rollout status ... --timeout=40s   -> error: timed out (ROLLOUT STUCK)
5846fd989d-52mnr  1/1 Running              (v2)
5846fd989d-gfslx  1/1 Running              (v2)
5846fd989d-kzgkw  1/1 Running              (v2)
787848b5ff-kwhtw  0/1 ErrImageNeverPull    (v3, never becomes Ready)
versions sampled during the failure: 8/8 = v2   -> no downtime

$ kubectl rollout undo deployment/devops-lab2-deployment   -> back to v2, broken pod removed
$ kubectl rollout history deployment/devops-lab2-deployment
REVISION  CHANGE-CAUSE
1         initial deploy v1
3         broken update v3
4         rolling update to v2
$ kubectl rollout undo deployment/devops-lab2-deployment --to-revision=1
versions sampled: 8/8 = v1
```

### 10.4 Horizontal Pod Autoscaler

```bash
minikube addons enable metrics-server
kubectl autoscale deployment/devops-lab2-deployment --cpu=50% --min=2 --max=6
kubectl create deployment load-gen --image=busybox --replicas=3 -- sh -c 'while true; do wget -q -O- http://devops-lab2-service/ >/dev/null; done'
```

| Time after HPA created | CPU (avg of requests) | Replicas |
|---|---|---|
| 0 s (idle) | 1m per pod | 3 |
| 16–62 s | `<unknown>` (metrics not yet collected) | 3 |
| 77 s | 169% / 50% | 3 → desired 6 |
| 92 s onwards | 169% / 50% | **6** (max) |

HPA event: `SuccessfulRescale  New size: 6; reason: cpu resource utilization (percentage of request) above target`. Condition `ScalingLimited: TooManyReplicas`, because the desired count (3 × 169/50 ≈ 11) exceeded `max=6`.

**Scaling results summary**

| Scenario | Replicas | Time to Ready | Service availability |
|---|---|---|---|
| Initial deploy | 0 → 2 | about 12 s | n/a |
| Manual scale up | 2 → 5 | about 15 s | uninterrupted |
| Manual scale down | 5 → 3 | immediate (graceful termination) | uninterrupted |
| Rolling update v1→v2 | 3 (peak 4) | about 40 s for all 3 (about 12 s per pod) | uninterrupted, max 4 pods |
| Broken update v3 | 3 + 1 failing | never | uninterrupted (v2 kept serving) |
| Rollback | 3 | about 10 s | uninterrupted |
| HPA under load | 3 → 6 | about 15 s after the metric arrived | uninterrupted |

**Observations**

- With `maxUnavailable: 0` the Deployment never drops below the desired count. A new pod must pass readiness before an old one is removed, so the update has zero downtime. The cost is one extra pod's worth of resources (`maxSurge: 1`) during the update.
- Old pods briefly show `Error` while terminating. Node.js has no SIGTERM handler here, so it exits with code 143 instead of 0. The Service had already removed those pods from its endpoints, so no requests failed. A `process.on('SIGTERM', ...)` handler that closes the server would make shutdown fully graceful.
- Each image change creates a new ReplicaSet. Old ReplicaSets are scaled to 0 but kept (`revisionHistoryLimit`, default 10), which makes `rollout undo` instant: the old ReplicaSet is simply scaled back up.
- A broken image cannot harm availability with this strategy. The rollout stalls and has to be undone. Kubernetes does not roll back automatically; the CI pipeline adds that step.
- Rolling back renumbers revisions: the restored revision gets the next number (1 → 5), and the old number disappears from the history.
- The HPA computes `desired = ceil(current × currentUtil / target)`. It needs resource **requests** on the container, and it waits for metrics-server data before acting, which caused the roughly 60 s of `<unknown>`.

> Screenshot: `screenshots/exp2-scale.png`, `screenshots/exp2-rolling.png`, `screenshots/exp2-broken-rollback.png`, `screenshots/exp2-hpa.png`

---

## 11. Experiment 8 — Continuous deployment

**Pipeline** (`.github/workflows/ci-cd.yml`), triggered on push or PR to `main`:

```
┌────────┐   ┌──────────────────────────┐   ┌──────────────────────────────────────────────┐
│  test  │──▶│ build-push               │──▶│ deploy                                       │
│ npm ci │   │ docker build             │   │ start Minikube on runner                     │
│ npm    │   │ push ghcr.io/...:<sha>   │   │ build image :<sha>                           │
│  test  │   │ and :latest (push only)  │   │ kubectl apply -f k8s/   (all manifests)      │
└────────┘   └──────────────────────────┘   │ kubectl set image ... :<sha> + change-cause  │
                                            │ kubectl rollout status --timeout=180s        │
                                            │ smoke test: curl / and /health               │
                                            │ on failure: kubectl rollout undo             │
                                            └──────────────────────────────────────────────┘
```

- Each deployment is pinned to the **git commit SHA** as the image tag, which makes it traceable and easy to roll back.
- `kubectl apply -f k8s/` is declarative, so changes to any manifest are applied automatically on every push.
- `rollout status` turns a stuck rollout into a failed pipeline, and the failure step rolls back.
- Pushing to GHCR needs only the built-in `GITHUB_TOKEN`; no extra secrets are required.

**Local run of the same stages** (`scripts/exp8-cd-deploy.sh`):

```
Stage 1: test        Tests: 4 passed, 4 total
Stage 2: build       devops-lab2-app:8ef9f30  (loaded into Minikube)
Stage 3: apply       configmap/deployment/service unchanged; image updated; annotated
Stage 4: rollout     deployment "devops-lab2-deployment" successfully rolled out
Stage 5: smoke test  /health -> healthy;  / -> "version":"8ef9f30"
REVISION  CHANGE-CAUSE
6         CD deploy 8ef9f30
DEPLOY SUCCEEDED: devops-lab2-app:8ef9f30
```

**Observations**

- Running Minikube inside the GitHub runner makes the deploy job self-contained, because it needs no access to the lab machine. To deploy to a persistent cluster, swap the "Start Minikube" step for a kubeconfig secret or a self-hosted runner, and the remaining steps stay the same.
- `imagePullPolicy: Never` suits Minikube with pre-loaded images. On a real cluster the manifest would use the `ghcr.io/...:<sha>` image with `IfNotPresent`.

> Screenshot: `screenshots/exp8-actions-run.png` (GitHub Actions page), `screenshots/exp8-local-cd.png`

---

## 12. Conclusions

1. A multi-stage, non-root Alpine image (45.7 MB of content) built from a cache-friendly Dockerfile is small, secure and quick to rebuild.
2. Container filesystems are temporary. Persistent data needs named volumes (managed by Docker) or bind mounts (host paths).
3. User-defined Docker networks provide DNS-based service discovery and isolation, and Compose builds on this.
4. Kubernetes Deployments with `RollingUpdate` (`maxSurge 1`, `maxUnavailable 0`) and readiness probes updated, scaled and rolled back the application with no downtime, including during a deliberately broken release.
5. The HPA scaled the application from 3 to 6 replicas under synthetic load.
6. A CI/CD pipeline that tags images with the commit SHA, applies the manifests and gates on rollout status turns every push into a tested, traceable and reversible deployment.

## Appendix A — Command reference

| Area | Commands used |
|---|---|
| Images | `docker build`, `docker images`, `docker history`, `docker image inspect`, `docker tag`, `docker push`, `docker pull`, `docker rmi`, `docker image prune` |
| Containers | `docker run`, `docker ps [-a]`, `docker stop/start/restart`, `docker rm -f`, `docker logs`, `docker exec`, `docker inspect`, `docker stats` |
| Storage | `docker volume create/ls/inspect/rm`, `-v name:/path`, `-v C:/host/path:/path` |
| Network | `docker network create/ls/inspect/rm`, `--network`, `nslookup`, `ping`, `wget` |
| Compose | `docker compose up -d --build --wait`, `ps`, `logs`, `down` |
| Minikube | `minikube start/status/ip/image load/image ls/addons enable/service --url` |
| kubectl | `apply`, `get`, `describe`, `logs`, `exec`, `run`, `scale`, `set image`, `annotate`, `rollout status/history/undo [--to-revision]`, `autoscale`, `top`, `port-forward`, `delete` |

## Appendix B — Screenshot checklist

Save the screenshots into `docs/screenshots/` with the names used above. Each one should show the terminal running the command together with its output.

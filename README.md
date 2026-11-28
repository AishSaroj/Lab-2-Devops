# DevOps Lab 2 — Containerization & Kubernetes Orchestration

**Roll no:** 2301010320

A Node.js/Express API, containerized with Docker, run with Docker Compose, and deployed, scaled and updated on a Minikube cluster. A GitHub Actions pipeline deploys it automatically.

| Tool | Version used |
|---|---|
| Docker Engine | 29.7.2 |
| Docker Compose | v5.4.0 |
| Minikube | v1.39.0 (docker driver, containerd runtime) |
| Kubernetes / kubectl | v1.37.0 / v1.36.1 |
| Node.js (image) | 18-alpine |

## Repository layout

```
├── src/                      Express app (/, /about, /health)
├── __tests__/                Jest + Supertest tests
├── Dockerfile                Multi-stage, non-root, HEALTHCHECK, APP_VERSION build arg
├── .dockerignore
├── docker-compose.yml        nginx reverse proxy -> app on a user-defined network
├── compose/nginx.conf
├── k8s/
│   ├── configmap.yaml        Environment configuration
│   ├── deployment.yaml       2 replicas, RollingUpdate (maxSurge 1 / maxUnavailable 0), probes, limits
│   └── service.yaml          NodePort 30080 -> 3000
├── .github/workflows/ci-cd.yml   test -> build & push (GHCR) -> deploy to Minikube -> smoke test
├── scripts/                  One script per experiment; each writes a full transcript to outputs/
├── outputs/                  Command transcripts (evidence) from the actual runs
└── docs/REPORT.md            Containerization & orchestration report
```

## Experiments

| # | Experiment | Script | Transcript |
|---|---|---|---|
| 1 | Deploy to Kubernetes (Deployment + Service), verify pods | `scripts/exp1-k8s-deploy.sh` | `outputs/exp1-k8s-deploy.log` |
| 2 | Scaling, rolling update, rollback, HPA | `scripts/exp2-k8s-strategies.sh` | `outputs/exp2-k8s-strategies.log` |
| 3 | Report | — | `docs/REPORT.md` |
| 4 | Containerize: Dockerfile, build, run, layers | `scripts/exp4-containerize.sh` | `outputs/exp4-containerize.log` |
| 5 | Manage containers/images, tag & push, Compose | `scripts/exp5-manage.sh` | `outputs/exp5-manage.log` |
| 6 | Docker storage: container layer vs volume vs bind mount | `scripts/exp6-storage.sh` | `outputs/exp6-storage.log` |
| 7 | Docker networking: by name and by IP | `scripts/exp7-network.sh` | `outputs/exp7-network.log` |
| 8 | Continuous deployment to Kubernetes | `.github/workflows/ci-cd.yml`, `scripts/exp8-cd-deploy.sh` | `outputs/exp8-cd-deploy.log` |
| 9 | Record of all files, commands, observations | this README + `docs/REPORT.md` | `outputs/` |

## Running

Prerequisites: Docker Desktop running, plus `minikube` and `kubectl` on PATH. On Windows, run the scripts from **Git Bash**.

```bash
# Docker experiments
bash scripts/exp4-containerize.sh
bash scripts/exp5-manage.sh
bash scripts/exp6-storage.sh
bash scripts/exp7-network.sh

# Kubernetes experiments (exp1 starts Minikube if needed)
bash scripts/exp1-k8s-deploy.sh
bash scripts/exp2-k8s-strategies.sh
bash scripts/exp8-cd-deploy.sh
```

Run the app locally without Docker: `npm install && npm start`, then open http://localhost:3000. Tests: `npm test`.

Access the Kubernetes service from the host:

```bash
minikube service devops-lab2-service --url      # keep the terminal open on Windows/macOS
# or
kubectl port-forward service/devops-lab2-service 8081:80
```

Cleanup:

```bash
kubectl delete -f k8s/
minikube stop
docker compose down
```

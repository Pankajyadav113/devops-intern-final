# DevOps Intern Final Assessment
![CI](https://github.com/Pankajyadav113/devops-intern-final/actions/workflows/ci.yml/badge.svg?branch=main)

**Pankaj Kumar Yadav | 29 December 2026**

## Architecture

```text
GitHub source (feature branches and PRs)
              |
              v
GitHub Actions: lint -> build -> test -> publish
              |
              v
GHCR: immutable commit SHA + latest
              |
              v
Nomad -> Docker NGINX :8080 -> Consul health check
              |
              v
Allocation stdout -> Promtail -> Loki -> Grafana Explore
```

The same image artifact is built, tested and published by CI. Nomad uses the published commit SHA, and Promtail collects logs from the resulting allocation.

## Prerequisites (tested versions)

- Ubuntu Linux 26.04, x86_64; Git, curl, Python 3, unzip
- Docker Desktop 4.102.0; Docker client 29.10.2, server 29.10.1; Compose 5.8.1
- [Nomad 1.11.3](https://releases.hashicorp.com/nomad/1.11.3/)
- [Consul 1.22.7](https://releases.hashicorp.com/consul/1.22.7/)
- ShellCheck 0.11.0, Hadolint 2.12.0 in CI
- Loki and Promtail 3.4.2; Grafana 11.5.2

## Quick Start (local Docker smoke test)

```bash
git clone https://github.com/Pankajyadav113/devops-intern-final.git
cd devops-intern-final
docker build --build-arg BUILD_SHA="$(git rev-parse HEAD)" -t devops-intern-final:quickstart app
docker run -d --rm --name devops-quickstart -p 127.0.0.1:18080:8080 devops-intern-final:quickstart
./scripts/healthcheck.sh http://127.0.0.1:18080/healthz
curl -fsS http://127.0.0.1:18080/
```

The HTML displays the name, assessment date, and Git commit SHA. Stop this test container with `docker stop devops-quickstart`. Follow tasks 5 and 6 for full orchestration and observability.

## Task 1: Source control

Reference: https://github.com/Azure-Samples/aks-bluegreen-canary (MIT). Upstream commit `df1d6bdf91603f7af44f8f481b53eb49ce2354a7`. The source files were vendored into `app/` and Kubernetes manifests were subsequently replaced with the Nomad job. The upstream license is retained.

```bash
git log --oneline --graph --all
git branch -a
git tag --list
```

Incremental commits cover reference app, Linux scripts, containerization, CI, registry fix, Nomad, monitoring and documentation. [PR #1](https://github.com/Pankajyadav113/devops-intern-final/pull/1) merged the app and CI; [PR #2](https://github.com/Pankajyadav113/devops-intern-final/pull/2) fixed GHCR publishing. Final release tag: `v1.0.0`.

## Task 2: Linux scripting

```bash
shellcheck scripts/*.sh
./scripts/sysinfo.sh
git ls-files --stage scripts/*.sh
```

Both scripts use Bash with `set -euo pipefail`, executable mode 100755, and passed ShellCheck with no errors. Sample sysinfo output (abbreviated):

```text
User: pankaj
UID: 1000
Hostname: pankaj-Vivobook-ASUSLaptop-K3605ZF-K3605ZF
Kernel: 7.0.0-48-generic
Date: 2026-12-29T02:29:27+05:30
Disk usage: /dev/nvme0n1p2 468G 150G 294G 34% /
Memory: 14Gi total, 12Gi used, 2.8Gi available
Docker daemon: running
```

The health-check script accepts a URL, defaults to localhost:8080, and exits nonzero for unreachable endpoints or non-200 responses.

## Task 3: Containerization

```bash
docker build --build-arg BUILD_SHA="$(git rev-parse HEAD)" -t devops-intern-final:local app
docker run -d --rm --name devops-nginx -p 127.0.0.1:8080:8080 devops-intern-final:local
docker image ls devops-intern-final:local
docker exec devops-nginx id
curl -i http://127.0.0.1:8080/
curl -i http://127.0.0.1:8080/healthz
```

Observed: image `e7334b76eb3a` 19.4 MB disk usage, 5.45 MB content size, `uid=101(nginx) gid=101(nginx)`, HTTP 200 for both `/` and `/healthz`. The page displayed the source commit SHA. `/healthz` returned `OK`. The pinned `nginx:1.27.5-alpine-slim` base, non-root runtime, custom configuration and Docker health check keep the image small and reproducible.

## Task 4: Continuous integration

Workflow: `.github/workflows/ci.yml`. On pushes and PRs to main, it lints Bash and Dockerfile, builds with BUILD_SHA, saves an image artifact, loads that same artifact in the test job, starts the container and asserts HTTP 200 plus the expected SHA. Only successful main pushes publish the tested artifact to GHCR. `GITHUB_TOKEN` authenticates with scoped `contents: read` and publish-only `packages: write` permissions. No PAT is committed.

Observed [successful main run #4](https://github.com/Pankajyadav113/devops-intern-final/actions/runs/52377997468): all four jobs green in 1m25s.

![Successful CI pipeline](docs/screenshots/ci-success.png)

```bash
git pull --ff-only origin main
TAG=$(git rev-parse HEAD)
docker pull "ghcr.io/pankajyadav113/devops-intern-final:$TAG"
```

At the tested run, SHA `20e054c7c7789ef05a3ed06b85b07cd00e2bbfbe` was successfully pulled, with digest `sha256:bf13331a0b8e9cff75631a74f3157521e780d289be627a368cdd8966ea2f6a69`.

## Task 5: Nomad orchestration

Install the pinned Nomad and Consul binaries from the official release links above and verify versions with `nomad version` and `consul version`. On Docker Desktop, start Desktop and select its context using `docker desktop start` and `docker context use desktop-linux`.

In terminal 1:

```bash
consul agent -dev -bind=127.0.0.1 -client=127.0.0.1
```

In terminal 2, create the local agent configuration and share the allocation folder in Docker Desktop Settings > Resources > File Sharing (sharing the containing home directory also works):

```bash
mkdir -p "$HOME/devops-nomad-alloc/user-dev"
cat > /tmp/devops-nomad.hcl <<CONFIG
plugin "docker" {
  config {
    endpoint = "$(docker context inspect desktop-linux --format '{{.Endpoints.docker.Host}}')"
  }
}
client {
  network_interface = "lo"
}
consul {
  address = "127.0.0.1:8500"
}
CONFIG
nomad agent -dev -bind=127.0.0.1 -config=/tmp/devops-nomad.hcl -alloc-dir="$HOME/devops-nomad-alloc/user-dev"
```

For this secret-free local demo, Nomad is run without sudo to avoid Docker Desktop VM incompatibility with host tmpfs mounts. On a native Linux Docker Engine, use its Unix socket and a root Nomad client for proper isolation; do not use this dev workaround in production.

In terminal 3 (repository root):

```bash
nomad node status
consul members
TAG=$(git rev-parse origin/main)
nomad job validate -var="image_tag=$TAG" nomad/nginx-app.nomad.hcl
nomad job plan -var="image_tag=$TAG" nomad/nginx-app.nomad.hcl
nomad job run -var="image_tag=$TAG" nomad/nginx-app.nomad.hcl
nomad job status nginx-app
consul catalog services
PORT=$(curl -fsS 'http://127.0.0.1:8500/v1/health/service/nginx-app?passing=true' | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["Service"]["Port"])')
./scripts/healthcheck.sh "http://127.0.0.1:$PORT/healthz"
curl -fsS "http://127.0.0.1:$PORT/"
```

Observed output:

```text
Job validation successful
Scheduler dry-run: All tasks successfully allocated.
Deployment 82f10373 successful
Status: running; desired 1; healthy 1; unhealthy 0
Allocation: bf80b681-9124-40d2-3024-85957cb73183
CPU: 100 MHz; memory usage 7.9 MiB / 64 MiB
Dynamic address: 127.0.0.1:30885 -> 8080
Consul catalog: nginx-app
PASS: http://127.0.0.1:30885/healthz returned HTTP 200
Build SHA: 20e054c7c7789ef05a3ed06b85b07cd00e2bbfbe
```

![Nomad healthy allocation](docs/screenshots/nomad-healthy.png)

The service job uses one Docker task, dynamic HTTP port mapping, Consul HTTP health checking, rolling update with auto-revert, and restart/reschedule policies.

## Task 6: Loki observability

```bash
export NOMAD_ALLOC_DIR="$HOME/devops-nomad-alloc/user-dev"
docker compose -f monitoring/docker-compose.yaml up -d
docker compose -f monitoring/docker-compose.yaml ps
curl -sS http://127.0.0.1:3100/ready
curl -sS -o /dev/null -w 'HTTP %{http_code}\n' "http://127.0.0.1:$PORT/assessment-missing-page"
```

Observed: three containers up, Loki ready, HTTP 404 for the intentionally missing page. Configure Loki in Grafana and run `{job="nginx-app",container="nginx"} |= " 404 "`. Two matching 404 entries were returned, including the intentional missing page, with job, container, service and Nomad allocation ID labels. See [detailed setup and results](monitoring/loki_setup.md).

![Grafana Explore showing NGINX 404 logs](docs/screenshots/grafana-explore.png)

## Task 7: Troubleshooting

1. Initial Git push returned 403: a fine-grained token was read-only. Scoped Contents and Workflows write permissions for this repository fixed it.
2. Docker daemon was unavailable: native `docker.service` did not exist because Docker Desktop was installed. Starting Desktop and selecting `desktop-linux` restored access.
3. Initial image exceeded the 60 MB target (73.6 MB); switching to a pinned Alpine slim base reduced observed disk usage to 19.4 MB.
4. GHCR initially denied publishing after login. The OCI source label and single-platform build without attestations resolved the observed failure; the next main pipeline passed.
5. Nomad mounts initially failed outside Desktop shared folders; a shared home allocation directory fixed that error. A second secrets tmpfs mount failure was resolved for this local demo by running Nomad without sudo.
6. Loki initially waited for ingester readiness. Once ready, ingestion and LogQL queries succeeded.

## Known limitations

This is a single-node, local demonstration, not a production cluster. Nomad and Consul use dev mode and loopback; TLS, ACLs, HA and durable cluster storage are not configured. Non-root Nomad with Docker Desktop is a local workaround, not a production isolation model. The monitoring stack uses local filesystem storage and lacks durable retention guarantees across recreation. Promtail is end-of-life but required for this assessment; Grafana Alloy is the recommended replacement. The pinned images and Actions should be reviewed and updated for security before production use. Only one application replica is deployed; production would use multiple clients and replicas.

## Shutdown

```bash
nomad job stop nginx-app
export NOMAD_ALLOC_DIR="$HOME/devops-nomad-alloc/user-dev"
docker compose -f monitoring/docker-compose.yaml down
```

Stop the foreground Nomad and Consul agents with Ctrl+C when the demonstration is finished.

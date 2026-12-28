# Loki log aggregation

## Start the stack

Run after the Nomad NGINX allocation is healthy. For this Docker Desktop local development setup, Nomad writes its allocation logs under a shared home directory.

```bash
export NOMAD_ALLOC_DIR="$HOME/devops-nomad-alloc/user-dev"
find "$NOMAD_ALLOC_DIR" -name 'nginx.stdout.*'
docker compose -f monitoring/docker-compose.yaml config -q
docker compose -f monitoring/docker-compose.yaml up -d
docker compose -f monitoring/docker-compose.yaml ps
curl -sS http://127.0.0.1:3100/ready
```

Observed: Loki 3.4.2, Promtail 3.4.2 and Grafana 11.5.2 all started; Loki eventually returned `ready`. The Nomad allocation log file was `bf80b681-9124-40d2-3024-85957cb73183/alloc/logs/nginx.stdout.0`.

## Labels and ingestion

Promtail reads NGINX stdout files using a read-only bind mount, rather than mounting the Docker API socket. The filename regex extracts the Nomad allocation ID. Observed labels:

- `job=nginx-app`
- `container=nginx`
- `service=nginx-app`
- `nomad_alloc_id=bf80b681-9124-40d2-3024-85957cb73183`

Loki stores logs using the TSDB schema v13, local filesystem storage, and replication factor 1 for this local demonstration.

## Generate and query logs

```bash
PORT=$(curl -fsS 'http://127.0.0.1:8500/v1/health/service/nginx-app?passing=true' | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["Service"]["Port"])')
curl -sS -o /dev/null -w 'HTTP %{http_code}\n' "http://127.0.0.1:$PORT/"
curl -sS -o /dev/null -w 'HTTP %{http_code}\n' "http://127.0.0.1:$PORT/assessment-missing-page"
curl -fsSG 'http://127.0.0.1:3100/loki/api/v1/query_range' --data-urlencode 'query={job="nginx-app",container="nginx"} |= " 404 "' --data-urlencode 'limit=5' | python3 -m json.tool
```

Observed HTTP responses: 200 and 404. Loki returned `status: success`, with two 404 access-log entries, including:

```text
172.17.0.1 - - [28/Dec/2026:20:50:46 +0000] "GET /assessment-missing-page HTTP/1.1" 404 153 "-" "curl/8.18.0"
```

In Grafana at http://127.0.0.1:3000, sign in using the initial local admin login, change the password, then add a Loki datasource with URL `http://loki:3100`. Save & test, open Explore, select Loki and run the following LogQL in Code mode over the last 15 minutes:

```logql
{job="nginx-app",container="nginx"} |= " 404 "
```

![Grafana Explore showing two 404 access logs](../docs/screenshots/grafana-explore.png)

## Troubleshooting and limitations

Loki initially reported its ingester was waiting for readiness. After startup, queries succeeded and `/ready` returned ready. Docker Desktop uses a VM, so the allocation log directory must be shared from the host. The stack is a single-node local demo, with no TLS/auth for Loki and no durable retention guarantee across container recreation. Promtail is end-of-life; it is used because the assessment requires it. For production, migrate to Grafana Alloy and secure the stack.

# Day 10 Tickets Documentation — ADV146 to ADV153

This document records the **Day 10 work for tickets ADV146–ADV153** in the current project code.

Scope covered:

- Dockerizing backend and frontend;
- wiring full Docker Compose stack;
- Prometheus and Grafana provisioning;
- Liquibase startup verification;
- container healthchecks;
- compose smoke-test script.

## Day 10 goal for ADV146–ADV153

These tickets prepare ReconX to run as a containerized release stack:

- backend runs as a small non-root Java runtime image;
- frontend is built by Node and served by nginx;
- the full stack starts with `docker compose up`;
- Prometheus scrapes backend actuator metrics;
- Grafana auto-loads datasource and dashboard;
- healthchecks prove service readiness;
- a smoke script verifies the main demo path end-to-end.

## Files involved

| Area | File |
|---|---|
| Backend container | `backend/Dockerfile`, `backend/.dockerignore` |
| Frontend container | `frontend/Dockerfile`, `frontend/nginx.conf`, `frontend/.dockerignore` |
| Full stack orchestration | `docker-compose.yml` |
| Prometheus config | `monitoring/prometheus/prometheus.yml` |
| Prometheus alerts | `monitoring/prometheus/alerts.yml` |
| Grafana datasource | `monitoring/grafana/provisioning/datasources/prometheus.yml` |
| Grafana dashboard provider | `monitoring/grafana/provisioning/dashboards/reconx.yml` |
| Grafana dashboard JSON | `monitoring/grafana/provisioning/dashboards/reconx-overview.json` |
| Backend Liquibase config | `backend/src/main/resources/application.yml` |
| Healthcheck verification script | `scripts/check-healthchecks.sh` |
| Smoke-test script | `scripts/smoke-test.sh` |

## Ticket-by-ticket documentation

| Ticket | What was solved / configured | Where | Verification |
|---|---|---|---|
| **ADV146** | Backend multi-stage Dockerfile. Build stage uses Temurin JDK, runtime stage uses small Temurin JRE Alpine image and non-root `reconx` user. | `backend/Dockerfile` | `docker build -t reconx-backend backend/`; final container should contain `/app/app.jar` and run as non-root. |
| **ADV147** | Frontend multi-stage Dockerfile and nginx SPA config. Node builds Vite app; nginx serves `dist/`; unknown routes fall back to `index.html`; `/api/` proxies to backend. | `frontend/Dockerfile`, `frontend/nginx.conf` | `docker build -t reconx-frontend frontend/`; hard refresh on frontend routes should not 404. |
| **ADV148** | Full Docker Compose stack with backend, frontend, Postgres, Zookeeper, Kafka, Prometheus, Grafana, and optional Kafdrop debug profile. | `docker-compose.yml` | `docker compose up -d --build`; then `docker compose ps`. |
| **ADV149** | Prometheus scrape config points to backend actuator Prometheus endpoint inside Compose network. | `monitoring/prometheus/prometheus.yml` | `curl 'http://localhost:9090/api/v1/query?query=up{job="reconx-backend"}'`. |
| **ADV150** | Grafana provisioning for Prometheus datasource and ReconX dashboard. | `monitoring/grafana/provisioning/**` | Open Grafana at `http://localhost:3000`, login `admin/admin`, confirm datasource UID `reconx-prometheus` and dashboard `ReconX Overview`. |
| **ADV151** | Liquibase migrations are enabled on backend startup. | `backend/src/main/resources/application.yml` | Backend logs during startup should show Liquibase changelog execution; `spring.liquibase.enabled: true` is configured. |
| **ADV152** | Healthchecks added/tuned for stack services. Includes Postgres, Zookeeper, Kafka, Backend, Frontend, Prometheus, Grafana, and optional Kafdrop. | `docker-compose.yml`, `scripts/check-healthchecks.sh` | `bash scripts/check-healthchecks.sh`; optional Kafdrop check: `CHECK_DEBUG_PROFILE=1 bash scripts/check-healthchecks.sh`. |
| **ADV153** | Compose smoke-test script added. It starts the stack, waits for backend health, logs in, creates a trade, checks Kafka event, checks audit row, checks Prometheus scrape, and checks Grafana datasource. | `scripts/smoke-test.sh` | `bash scripts/smoke-test.sh`; syntax check: `bash -n scripts/smoke-test.sh`. |

## Implementation details

### ADV146 — Backend Dockerfile

`backend/Dockerfile` uses a two-stage build:

1. **Build stage**
   - Base image: `eclipse-temurin:25-jdk`
   - Copies Maven wrapper and `pom.xml` first for dependency-layer caching.
   - Builds the Spring Boot jar.

2. **Runtime stage**
   - Base image: `eclipse-temurin:25-jre-alpine`
   - Creates non-root `reconx` user.
   - Copies only the built jar to `/app/app.jar`.
   - Exposes port `8080`.

Verification:

```bash
docker build -t reconx-backend backend/
docker run --rm reconx-backend sh -c "id; ls -la /app"
```

### ADV147 — Frontend Dockerfile and nginx config

`frontend/Dockerfile` also uses two stages:

1. **Build stage**
   - Base image: `node:22-alpine`
   - Runs npm install and `npm run build`.

2. **Runtime stage**
   - Base image: `nginx:1.27-alpine`
   - Copies built assets to `/usr/share/nginx/html`.
   - Copies `frontend/nginx.conf` into nginx config.

`frontend/nginx.conf` handles:

- SPA fallback with `try_files $uri /index.html`;
- backend API proxy from `/api/` to `http://backend:8080/api/`;
- disabled proxy buffering for SSE-style traffic.

### ADV148 — Docker Compose stack

`docker-compose.yml` defines the stack:

| Service | Purpose | Host port |
|---|---|---|
| `postgres` | Database | `5432` |
| `zookeeper` | Kafka dependency | internal |
| `kafka` | Event broker | `9092` |
| `backend` | Spring Boot API | `8080` |
| `frontend` | nginx-served React app | `5173` |
| `prometheus` | Metrics scraper | `9090` |
| `grafana` | Dashboards | `3000` |
| `kafdrop` | Optional Kafka UI/debug profile | `9000` |

Run default stack:

```bash
docker compose up -d --build
```

Run with optional Kafdrop:

```bash
docker compose --profile debug up -d --build
```

### ADV149 — Prometheus scrape config

Prometheus is configured at:

```text
monitoring/prometheus/prometheus.yml
```

Important values:

```yaml
job_name: 'reconx-backend'
metrics_path: '/api/actuator/prometheus'
targets: ['backend:8080']
```

Inside Docker Compose, Prometheus must use service DNS name `backend`, not `localhost`.

Verify:

```bash
curl -s 'http://localhost:9090/api/v1/query?query=up{job="reconx-backend"}' | jq
```

Expected value should be `1` when backend is healthy and scrape is working.

### ADV150 — Grafana provisioning

Grafana provisioning files:

```text
monitoring/grafana/provisioning/datasources/prometheus.yml
monitoring/grafana/provisioning/dashboards/reconx.yml
monitoring/grafana/provisioning/dashboards/reconx-overview.json
```

Datasource UID:

```text
reconx-prometheus
```

Dashboard:

```text
ReconX Overview
```

Verify datasource API:

```bash
curl -u admin:admin http://localhost:3000/api/datasources/uid/reconx-prometheus | jq
```

### ADV151 — Liquibase on container startup

Liquibase is enabled in:

```text
backend/src/main/resources/application.yml
```

Relevant config:

```yaml
spring:
  liquibase:
    change-log: classpath:/db/changelog/db.changelog-master.xml
    enabled: true
```

When backend starts in Compose, it connects to Postgres and applies/validates migrations before the app becomes healthy.

Verify with logs:

```bash
docker compose logs backend | grep -i liquibase
```

### ADV152 — Healthchecks

Healthchecks are configured in `docker-compose.yml` for:

- `postgres` using `pg_isready`;
- `zookeeper` using `ruok` 4-letter command;
- `kafka` using `kafka-topics --list`;
- `backend` using `/api/actuator/health`;
- `frontend` using nginx root page;
- `prometheus` using `/-/healthy`;
- `grafana` using `/api/health`;
- optional `kafdrop` using root page check.

A helper script was added:

```text
scripts/check-healthchecks.sh
```

Run default healthcheck verification:

```bash
bash scripts/check-healthchecks.sh
```

Run including optional Kafdrop:

```bash
CHECK_DEBUG_PROFILE=1 bash scripts/check-healthchecks.sh
```

### ADV153 — Smoke-test script

The smoke test lives at:

```text
scripts/smoke-test.sh
```

It performs seven checks:

1. bring stack up with `docker compose up -d --build`;
2. wait for `reconx-backend` to become healthy;
3. login to `/api/auth/login` with `trader@db.com / trader123`;
4. POST a trade to `/api/v1/trades`;
5. consume/check `trade-events` Kafka topic;
6. query Postgres `audit_log` for the smoke trade ref;
7. query Prometheus and Grafana APIs.

Run:

```bash
bash scripts/smoke-test.sh
```

Keep stack running after script:

```bash
KEEP_STACK=1 bash scripts/smoke-test.sh
```

Syntax-only verification:

```bash
bash -n scripts/smoke-test.sh
```

## Full verification checklist

```bash
# Validate compose syntax
docker compose --profile debug config

# Build images
docker build -t reconx-backend backend/
docker build -t reconx-frontend frontend/

# Start stack
docker compose down -v
docker compose up -d --build
docker compose ps

# Healthchecks
bash scripts/check-healthchecks.sh

# Prometheus target
curl -s 'http://localhost:9090/api/v1/query?query=up{job="reconx-backend"}' | jq

# Grafana datasource
curl -u admin:admin http://localhost:3000/api/datasources/uid/reconx-prometheus | jq

# Smoke test
bash scripts/smoke-test.sh
```

## Notes / caveats

- ADV146–ADV153 are Day 10 infrastructure/release tickets only.
- The smoke test depends on earlier application tickets being complete, especially auth login, trade creation, Kafka publishing, and audit logging.
- If teammates are still working on Days 1–9 files, `scripts/smoke-test.sh` may fail at login, trade creation, Kafka, or audit-row verification until those tickets are merged.
- The default project ports are:
  - backend: `http://localhost:8080/api`
  - frontend: `http://localhost:5173`
  - Prometheus: `http://localhost:9090`
  - Grafana: `http://localhost:3000`
  - Kafdrop debug profile: `http://localhost:9000`

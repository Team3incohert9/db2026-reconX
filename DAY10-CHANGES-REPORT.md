# Day 10 Change Report

Branch inspected: `day10-tickets`  
Source instruction file: `day10-solved-files/WHERE-TO-PASTE.md`  
Date generated: 2026-08-03

## Scope

This report compares the Day 10 solved-file instructions with the current project tree. No implementation changes were made in this pass; this file only records what needs to be changed, where, and how to verify it.

## Summary

The Day 10 drop-in infrastructure files are already present in the project and are byte-for-byte identical to `day10-solved-files`:

- `docker-compose.yml`
- `backend/Dockerfile`
- `frontend/Dockerfile`
- `frontend/nginx.conf`
- `monitoring/prometheus/prometheus.yml`
- `monitoring/prometheus/alerts.yml`
- `monitoring/grafana/provisioning/datasources/prometheus.yml`
- `monitoring/grafana/provisioning/dashboards/reconx.yml`
- `monitoring/grafana/provisioning/dashboards/reconx-overview.json`

So the remaining Day 10 work is mostly process/quality/release artifacts: scripts, CI, Checkstyle, k6, screenshots, README/deck/runsheet, release tag, and retrospective.

## Important current-state blockers

The Day 10 smoke test and k6 test assume Days 1-9 are already implemented. In this repo, many earlier `TODO(TICKET-ADV...)` markers still exist, including important runtime paths:

- `backend/src/main/java/com/dbtraining/reconx/controller/AuthController.java` still throws `UnsupportedOperationException("TICKET-ADV072")`.
- `backend/src/main/java/com/dbtraining/reconx/controller/TradeController.java` still has TODOs for list/create/update/status/delete.
- Kafka producer/consumer/topic files still have Day 9 TODOs.
- Frontend pages/services/hooks still have Day 8 TODOs.

Because of this, Day 10 verification commands that login, create trades, inspect Kafka events, or load-test trade creation will fail until the prerequisite tickets are completed or their solved files are applied.

## Exact Day 10 change plan

| Ticket | Current status | Change needed | Where | How to verify |
|---|---|---|---|---|
| ADV146 | Already matches solved file | No content change needed unless rebuilding exposes an issue | `backend/Dockerfile`, `backend/.dockerignore` | `docker build -t reconx-backend backend/`; final stage should be `eclipse-temurin:25-jre-alpine`; `docker run --rm reconx-backend sh -c "id; ls -la /app"` should show non-root user and `/app/app.jar`. |
| ADV147 | Already matches solved file | No content change needed | `frontend/Dockerfile`, `frontend/nginx.conf` | `docker build -t reconx-frontend frontend/`; run stack and hard-refresh `http://localhost:5173/trades`; it should serve the SPA, not nginx 404. |
| ADV148 | Already matches solved file | No content change needed for the provided compose file | `docker-compose.yml` | `docker compose down -v && docker compose up -d --build`; `docker compose ps`; backend should become healthy. Actual project ports are backend `8080`, frontend `5173`, Prometheus `9090`, Grafana `3000`, optional Kafdrop `9000` with `--profile debug`. |
| ADV149 | Already matches solved file | No content change needed | `monitoring/prometheus/prometheus.yml`, `monitoring/prometheus/alerts.yml` | `curl http://localhost:9090/api/v1/targets`; target `reconx-backend` should be `UP`. Note: use query `up{job="reconx-backend"}`, not `up{job="spring-boot"}`. |
| ADV150 | Already matches solved file | No content change needed | `monitoring/grafana/provisioning/**` | Open `http://localhost:3000` (`admin/admin`); datasource UID should be `reconx-prometheus`; dashboard `ReconX Overview` should load. API check: `curl -u admin:admin http://localhost:3000/api/datasources/uid/reconx-prometheus`. |
| ADV151 | Already configured | No content change needed. Liquibase is enabled in `application.yml`. | `backend/src/main/resources/application.yml` | `grep -n "enabled: true" backend/src/main/resources/application.yml`; during compose startup, backend logs should show Liquibase running. |
| ADV152 | Implemented in this branch | Added healthchecks for zookeeper, frontend, prometheus, grafana, and optional kafdrop; tightened Kafka/backend retry budgets; made Kafka/Grafana/Kafdrop wait for healthy dependencies; added helper script. | `docker-compose.yml`, `scripts/check-healthchecks.sh` | `docker compose --profile debug config` validates; `bash scripts/check-healthchecks.sh` verifies default services; `CHECK_DEBUG_PROFILE=1 bash scripts/check-healthchecks.sh` also verifies kafdrop. Note: backend may still fail until prerequisite Day 1-9 backend TODOs are completed. |
| ADV153 | Implemented in this branch | Added an end-to-end smoke test script with repo-specific ports, login response parsing (`token` or `accessToken`), `TradeRequest` payload shape, Prometheus job `reconx-backend`, and Grafana datasource UID `reconx-prometheus`. | `scripts/smoke-test.sh` | `bash -n scripts/smoke-test.sh` passes; once prerequisite Day 1-9 auth/trade/kafka/audit work is complete, run `bash scripts/smoke-test.sh` and expect all 7 checks to exit 0. |
| ADV154 | Missing | Add GitHub Actions workflow with backend verify, frontend lint/test/build, Docker build/push to GHCR on `main` and `v*` tags. | `.github/workflows/ci.yml` | Push branch/PR; Actions should run backend and frontend jobs. Push to `main` or tag should push GHCR images. Verify with `gh run watch` and GHCR package page. |
| ADV155 | Missing because CI is missing | Add Liquibase validate step before backend tests in CI. | `.github/workflows/ci.yml` | Locally: `cd backend && ./mvnw -B liquibase:validate`. CI logs should show `Liquibase validate` before `verify`. |
| ADV156 | Partially present | JaCoCo plugin exists but only `prepare-agent` + `report`; no Maven `check` execution and no CI 85% gate yet. Add either Maven `coverage-gate` or CI CSV parsing set to 85%. | `backend/pom.xml`, `.github/workflows/ci.yml` | `cd backend && ./mvnw -B verify`; confirm `target/site/jacoco/jacoco.csv` exists and coverage gate fails below 85%. CI should fail if line coverage is below 85%. |
| ADV157 | Missing | Add Checkstyle plugin and config. | `backend/pom.xml`, `backend/checkstyle.xml` (optionally `backend/checkstyle-suppressions.xml`) | `cd backend && ./mvnw -B checkstyle:check`; build should fail on violations and pass once fixed/suppressed. |
| ADV158 | Missing | Add k6 load test for 200 concurrent trade creations. Use one path consistently; `WHERE-TO-PASTE.md` names `load-tests/trade-creation.js`. | `load-tests/trade-creation.js` | With stack running: `BASE_URL=http://localhost:8080 k6 run load-tests/trade-creation.js`; thresholds should pass (`http_req_failed` low, p95 within SLA). Requires auth/trade endpoints working. |
| ADV159 | Missing | Capture three Grafana screenshots: baseline, under load, recovery. | `docs/screenshots/grafana-baseline.png`, `docs/screenshots/grafana-under-load.png`, `docs/screenshots/grafana-recovery.png`; update `README.md` to reference them | `ls -lh docs/screenshots/grafana-*.png`; README preview should show all three images. |
| ADV160 | Missing from top-level README | Add runtime architecture and CI/CD Mermaid diagrams. Existing `db/erd.md` has an ERD only; Day 10 needs top-level runtime + CI/CD diagrams. | `README.md` and/or `db/diagrams/` if you want separate diagram files | Preview README on GitHub; Mermaid blocks should render without parse errors and include frontend, backend, Postgres, Kafka, Prometheus, Grafana, CI, GHCR. |
| ADV161 | Starter README exists but is not Day 10 release README | Rewrite/update README with above-the-fold quick start, architecture, tech stack, API docs, monitoring screenshots, Kafka topics, load-test results, CI/CD, deploy runbook, default credentials, troubleshooting. | `README.md` | Open README preview; verify Quick Start is near top, TOC links work, Swagger URL is linked, screenshots render, and deploy runbook has exact commands. |
| ADV162 | Missing | Create demo deck or outline. | `docs/demo-deck.pdf` or `docs/demo-deck.pptx`; optional `docs/demo-deck-outline.md` | Open deck; exactly 10 slides: title, problem, architecture, tech stack, live demo intro, Kafka/recon, CI/CD, monitoring, learnings, Q&A. |
| ADV163 | Missing | Create 20-minute rehearsal runsheet and record two rehearsals. | `docs/demo-runsheet.md` | Open runsheet; it should have minute-by-minute timing, screen switches, owners, fallback notes, and two rehearsal entries. |
| ADV164 | Not to do until everything is green on `main` | After all changes are merged and CI is green, create annotated release tag `v1.0.0` and push it. | Git tag, no source file required | `git tag -l v1.0.0`; `git push origin v1.0.0`; Actions should run on tag and GHCR images should include `v1.0.0`. Do not tag from this WIP branch. |
| ADV165 | Missing | Create retrospective and link it from README. | `docs/retrospective.md`, `README.md` | README Team/Retro link should resolve; retrospective should include What worked, What didn't, What would change, What surprised you, Technical notes, and team roles. |

## Recommended implementation order

1. Confirm/prerequisite: finish or apply Days 1-9 implementations needed for auth, trade creation, Kafka events, frontend flows, and metrics.
2. Add `scripts/smoke-test.sh` and use it as the local release gate.
3. Add `.github/workflows/ci.yml` with Liquibase validate, backend verify, frontend lint/test/build, and GHCR push.
4. Add JaCoCo 85% gate and Checkstyle.
5. Add `load-tests/trade-creation.js`; run k6 against compose.
6. Capture Grafana screenshots and update README with diagrams/results.
7. Add demo deck, runsheet, and retrospective.
8. Merge to `main`, wait for green CI, then tag `v1.0.0`.

## Verification command checklist

```bash
# Infra files already match Day 10 solved versions
for f in \
  docker-compose.yml \
  backend/Dockerfile \
  frontend/Dockerfile \
  frontend/nginx.conf \
  monitoring/prometheus/prometheus.yml \
  monitoring/prometheus/alerts.yml \
  monitoring/grafana/provisioning/datasources/prometheus.yml \
  monitoring/grafana/provisioning/dashboards/reconx.yml \
  monitoring/grafana/provisioning/dashboards/reconx-overview.json; do
  cmp -s "$f" "day10-solved-files/$f" && echo "SAME $f" || echo "DIFF $f"
done

# Backend quality gates
cd backend
./mvnw -B liquibase:validate
./mvnw -B verify
./mvnw -B checkstyle:check
cd ..

# Full stack
docker compose down -v
docker compose up -d --build
docker compose ps
curl -f http://localhost:8080/api/actuator/health
curl -f 'http://localhost:9090/api/v1/query?query=up{job="reconx-backend"}'
curl -u admin:admin http://localhost:3000/api/datasources/uid/reconx-prometheus

# Smoke/load tests after required scripts exist
bash scripts/smoke-test.sh
BASE_URL=http://localhost:8080 k6 run load-tests/trade-creation.js
```

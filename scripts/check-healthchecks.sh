#!/usr/bin/env bash
# ============================================================================
# TICKET-ADV152 — Verify Day 10 container healthchecks in isolation.
# Run from repo root: bash scripts/check-healthchecks.sh
# Optional debug profile check: CHECK_DEBUG_PROFILE=1 bash scripts/check-healthchecks.sh
# ============================================================================
set -euo pipefail

wait_healthy() {
  local container="$1"
  local attempts="$2"
  local sleep_seconds="$3"

  echo "Waiting for ${container} to become healthy..."
  local status="starting"
  for _ in $(seq 1 "$attempts"); do
    status=$(docker inspect --format='{{if .State.Health}}{{.State.Health.Status}}{{else}}no-healthcheck{{end}}' "$container" 2>/dev/null || echo missing)
    if [[ "$status" == "healthy" ]]; then
      echo "  ✓ ${container} healthy"
      return 0
    fi
    sleep "$sleep_seconds"
  done

  echo "  ✗ ${container} not healthy; final status: ${status}"
  echo "  Last healthcheck output:"
  docker inspect --format='{{range .State.Health.Log}}{{println .Output}}{{end}}' "$container" 2>/dev/null | tail -20 || true
  return 1
}

echo "[0/7] Cleaning previous stack state..."
docker compose down -v >/dev/null 2>&1 || true

echo "[1/7] Postgres healthcheck..."
docker compose up -d postgres
wait_healthy reconx-postgres 10 1

echo "[2/7] Zookeeper healthcheck..."
docker compose up -d zookeeper
wait_healthy reconx-zookeeper 12 2

echo "[3/7] Kafka healthcheck..."
docker compose up -d kafka
wait_healthy reconx-kafka 20 3

echo "[4/7] Backend healthcheck..."
docker compose up -d backend
wait_healthy reconx-backend 25 3

echo "[5/7] Prometheus healthcheck..."
docker compose up -d prometheus
wait_healthy reconx-prometheus 12 2

echo "[6/7] Grafana healthcheck..."
docker compose up -d grafana
wait_healthy reconx-grafana 15 2

echo "[7/7] Frontend healthcheck..."
docker compose up -d frontend
wait_healthy reconx-frontend 12 2

if [[ "${CHECK_DEBUG_PROFILE:-0}" == "1" ]]; then
  echo "[debug] Kafdrop healthcheck..."
  docker compose --profile debug up -d kafdrop
  wait_healthy reconx-kafdrop 20 3
fi

echo
echo "All checked Day 10 healthchecks are green."

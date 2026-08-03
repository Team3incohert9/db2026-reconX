#!/usr/bin/env bash
# ============================================================================
# TICKET-ADV153 — End-to-end smoke test for the Day 10 compose stack.
# Run from repo root: bash scripts/smoke-test.sh
#
# Checks:
#   1. Stack starts and backend becomes healthy
#   2. Trader login returns a JWT
#   3. Trade creation returns 201 + id
#   4. trade-events Kafka topic contains the created trade ref
#   5. audit_log contains the created trade ref
#   6. Prometheus is scraping the backend
#   7. Grafana Prometheus datasource is provisioned
# ============================================================================
set -euo pipefail

BASE_URL="${BASE_URL:-http://localhost:8080}"
PROMETHEUS_URL="${PROMETHEUS_URL:-http://localhost:9090}"
GRAFANA_URL="${GRAFANA_URL:-http://localhost:3000}"
GRAFANA_USER="${GRAFANA_USER:-admin}"
GRAFANA_PASSWORD="${GRAFANA_PASSWORD:-admin}"
TRADER_EMAIL="${TRADER_EMAIL:-trader@db.com}"
TRADER_PASSWORD="${TRADER_PASSWORD:-trader123}"

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "✗ Required command not found: $1"
    exit 1
  }
}

wait_for_healthy() {
  local container="$1"
  local attempts="$2"
  local sleep_seconds="$3"
  local status="starting"

  for _ in $(seq 1 "$attempts"); do
    status=$(docker inspect --format='{{if .State.Health}}{{.State.Health.Status}}{{else}}no-healthcheck{{end}}' "$container" 2>/dev/null || echo missing)
    [[ "$status" == "healthy" ]] && return 0
    sleep "$sleep_seconds"
  done

  echo "✗ ${container} did not become healthy; final status=${status}"
  docker compose ps || true
  docker logs --tail=80 "$container" || true
  exit 1
}

require_cmd docker
require_cmd curl
require_cmd jq

SMOKE_SUFFIX=$(date +%S)
TRADE_REF="SMK-20260803-${SMOKE_SUFFIX}01"

cleanup() {
  if [[ "${KEEP_STACK:-0}" != "1" ]]; then
    docker compose down -v >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

echo "▶ 1/7  Bringing the stack up..."
docker compose down -v >/dev/null 2>&1 || true
docker compose up -d --build
wait_for_healthy reconx-backend 30 3
echo "  ✓ backend healthy"

echo "▶ 2/7  Logging in as trader..."
LOGIN_RESPONSE=$(curl -fsS -X POST "${BASE_URL}/api/auth/login" \
  -H 'Content-Type: application/json' \
  -d "{\"email\":\"${TRADER_EMAIL}\",\"password\":\"${TRADER_PASSWORD}\"}")
TOKEN=$(echo "$LOGIN_RESPONSE" | jq -r '.token // .accessToken // empty')
[[ -n "$TOKEN" && "$TOKEN" != "null" ]] || {
  echo "✗ login did not return .token or .accessToken"
  echo "$LOGIN_RESPONSE"
  exit 1
}
echo "  ✓ JWT acquired"

echo "▶ 3/7  Posting trade ${TRADE_REF}..."
TRADE_RESPONSE=$(curl -fsS -X POST "${BASE_URL}/api/v1/trades" \
  -H "Authorization: Bearer ${TOKEN}" \
  -H 'Content-Type: application/json' \
  -d "{\
    \"tradeRef\":\"${TRADE_REF}\",\
    \"instrumentId\":1,\
    \"counterpartyId\":1,\
    \"assetClass\":\"EQUITY\",\
    \"side\":\"BUY\",\
    \"quantity\":100,\
    \"price\":245.50,\
    \"tradeDate\":\"2026-08-03\"\
  }")
TRADE_ID=$(echo "$TRADE_RESPONSE" | jq -r '.id // empty')
[[ -n "$TRADE_ID" && "$TRADE_ID" != "null" ]] || {
  echo "✗ trade creation response did not contain .id"
  echo "$TRADE_RESPONSE"
  exit 1
}
echo "  ✓ trade created with id=${TRADE_ID}"

echo "▶ 4/7  Confirming Kafka event on trade-events..."
sleep 3
if docker exec reconx-kafka kafka-console-consumer \
  --bootstrap-server kafka:29092 \
  --topic trade-events \
  --from-beginning \
  --max-messages 1 \
  --timeout-ms 15000 | grep -q "$TRADE_REF"; then
  echo "  ✓ Kafka trade-events contains ${TRADE_REF}"
else
  echo "✗ no Kafka event found for ${TRADE_REF}"
  exit 1
fi

echo "▶ 5/7  Confirming Postgres audit row..."
AUDIT_COUNT=$(docker exec reconx-postgres psql -U reconx_user -d reconx -tAc \
  "SELECT COUNT(*) FROM audit_log WHERE trade_ref='${TRADE_REF}';" | tr -d '[:space:]')
if [[ "${AUDIT_COUNT}" =~ ^[1-9][0-9]*$ ]]; then
  echo "  ✓ audit row present"
else
  echo "✗ no audit row found for ${TRADE_REF}"
  exit 1
fi

echo "▶ 6/7  Confirming Prometheus scrape..."
curl -fsS -G "${PROMETHEUS_URL}/api/v1/query" \
  --data-urlencode 'query=up{job="reconx-backend"}' \
  | jq -e '.data.result[0].value[1] == "1"' >/dev/null \
  && echo "  ✓ Prometheus is scraping reconx-backend" \
  || { echo "✗ Prometheus target reconx-backend is DOWN"; exit 1; }

echo "▶ 7/7  Confirming Grafana datasource..."
curl -fsS -u "${GRAFANA_USER}:${GRAFANA_PASSWORD}" \
  "${GRAFANA_URL}/api/datasources/uid/reconx-prometheus" \
  | jq -e '.uid == "reconx-prometheus"' >/dev/null \
  && echo "  ✓ Grafana datasource provisioned" \
  || { echo "✗ Grafana datasource reconx-prometheus missing"; exit 1; }

echo
echo "✅ All 7 smoke checks green — stack is demo-ready."

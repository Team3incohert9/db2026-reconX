# Day 6 Tickets Documentation — Observability, Caching, Metrics

This document records the **Day 6 work already applied in the main project code**.  
`day6-solved-files/` was used only as a reference; the documentation below is based on the current project files.

## Day 6 goal

Day 6 adds an SRE/observability layer to ReconX:

- cache hot instrument lookups with Caffeine;
- expose custom business metrics through Micrometer + Prometheus;
- make reconciliation and HTTP performance visible in Grafana;
- add alert rules for operational issues.

## Files involved

| Area | File |
|---|---|
| Application capability flags | `backend/src/main/java/com/dbtraining/reconx/ReconxApplication.java` |
| Instrument cache | `backend/src/main/java/com/dbtraining/reconx/service/InstrumentService.java` |
| Custom metrics | `backend/src/main/java/com/dbtraining/reconx/observability/TradeMetrics.java` |
| Reconciliation timer annotation | `backend/src/main/java/com/dbtraining/reconx/service/ReconciliationEngine.java` |
| Cache + actuator + metrics config | `backend/src/main/resources/application.yml` |
| Profile logging config | `backend/src/main/resources/logback-spring.xml` |
| Prometheus scrape config | `monitoring/prometheus/prometheus.yml` |
| Prometheus alert rules | `monitoring/prometheus/alerts.yml` |
| Grafana datasource/dashboard provisioning | `monitoring/grafana/provisioning/**` |

## Ticket-by-ticket documentation

| Ticket | What was solved / configured | Where | Verification |
|---|---|---|---|
| **ADV081** | Enabled cached instrument lookup using `@Cacheable(value = "instruments", key = "#symbol")`. | `InstrumentService.findBySymbol()` and `@EnableCaching` in `ReconxApplication` | Call the same symbol lookup repeatedly; first call hits DB, later calls should use cache. |
| **ADV082** | Configured Caffeine cache names and expiry policy. | `application.yml` → `spring.cache.cache-names`, `spring.cache.caffeine.spec` | Confirm config has `instruments,counterparties` and `maximumSize=500,expireAfterWrite=5m`. |
| **ADV083** | Added Micrometer counter for created trades: `trade_created_total`. | `TradeMetrics.java` | Scrape `/api/actuator/prometheus` and grep for `trade_created_total`. |
| **ADV084** | Added `@Timed` metric around reconciliation: `reconciliation.duration`, exported to Prometheus as `reconciliation_duration_seconds`. | `ReconciliationEngine.reconcile()` | After reconciliation runs, scrape Prometheus for `reconciliation_duration_seconds`. |
| **ADV085** | Added polled gauge for open recon breaks: `recon_break_count`. | `TradeMetrics.java` | Scrape `/api/actuator/prometheus` and grep for `recon_break_count`. |
| **ADV086** | Added distribution summary for trade notional/value: `trade_value_total`, with percentile histogram enabled. | `TradeMetrics.java` | Scrape `/api/actuator/prometheus` and grep for `trade_value_total`. |
| **ADV087** | Grafana panel for API request rate by endpoint exists. | `monitoring/grafana/provisioning/dashboards/reconx-overview.json` | Open Grafana dashboard and check panel: `API request rate by endpoint (ADV087)`. |
| **ADV088** | Grafana panel for API P95 latency exists. | `reconx-overview.json` | Open Grafana dashboard and check panel: `API P95 latency (ADV088)`. |
| **ADV089** | Grafana panel for trades created per second exists. | `reconx-overview.json` | Open Grafana dashboard and check panel: `Trades created / sec (ADV089)`. |
| **ADV090** | Grafana panel for reconciliation duration histogram exists. | `reconx-overview.json` | Open Grafana dashboard and check panel: `Reconciliation duration histogram (ADV090)`. |
| **ADV091** | Grafana stat panel for open recon breaks exists. | `reconx-overview.json` | Open Grafana dashboard and check panel: `Open recon breaks (ADV091)`. |
| **ADV092** | Not visible in current dashboard JSON as a separate trades-by-status pie chart. | Expected in Grafana dashboard JSON | Add/check if required by trainer. |
| **ADV093** | Prometheus alert for too many open recon breaks exists. | `monitoring/prometheus/alerts.yml` | Alert rule: `TooManyReconBreaks`, expression `recon_break_count > 50`. |
| **ADV094** | Prometheus alert for high API P95 latency exists. | `monitoring/prometheus/alerts.yml` | Alert rule: `HighApiLatencyP95`, threshold `> 0.5` seconds for 3 minutes. |
| **ADV095** | Custom audit starter not visible in current project tree. | Expected separate starter/module if implemented | Needs confirmation if this ticket was in scope for your team. |
| **ADV096** | JMX management beans not visible in current project tree. | Expected JMX/MBean config if implemented | Needs confirmation if this ticket was in scope for your team. |
| **ADV097** | Prometheus scrape config exists for backend metrics endpoint. | `monitoring/prometheus/prometheus.yml` | Query Prometheus target `reconx-backend`; it should be UP. |

## Implementation details

### 1. Caching — ADV081, ADV082

Caching is enabled globally in:

```java
@EnableCaching
public class ReconxApplication { ... }
```

The hot instrument-symbol lookup is cached in:

```java
@Cacheable(value = "instruments", key = "#symbol")
public Instrument findBySymbol(String symbol) {
    return repo.findBySymbol(symbol)
            .orElseThrow(() -> new InvalidTradeException("Unknown instrument symbol: " + symbol));
}
```

Cache configuration lives in `application.yml`:

```yaml
spring:
  cache:
    cache-names: instruments,counterparties
    caffeine:
      spec: maximumSize=500,expireAfterWrite=5m
```

### 2. Custom metrics — ADV083, ADV085, ADV086

`TradeMetrics.java` registers three business metrics:

- `trade_created_total` — `Counter`, incremented when a trade is created.
- `trade_value_total` — `DistributionSummary`, records trade notional values.
- `recon_break_count` — `Gauge`, polls `ReconBreakRepository.countByStatus("OPEN")`.

These metrics are exported through Spring Actuator Prometheus endpoint:

```text
/api/actuator/prometheus
```

### 3. Reconciliation timer — ADV084

`ReconciliationEngine.reconcile()` is annotated with:

```java
@Timed(
  value = "reconciliation.duration",
  description = "Wall time of reconcile()",
  percentiles = {0.5, 0.95, 0.99},
  histogram = true
)
```

Prometheus exports this as metric names like:

```text
reconciliation_duration_seconds_count
reconciliation_duration_seconds_sum
reconciliation_duration_seconds_bucket
```

### 4. Actuator + Prometheus exposure

`application.yml` exposes key actuator endpoints:

```yaml
management:
  endpoints:
    web:
      exposure:
        include: health,info,metrics,prometheus,env,loggers
      base-path: /actuator
```

Prometheus scrapes the backend using:

```yaml
job_name: 'reconx-backend'
metrics_path: '/api/actuator/prometheus'
targets: ['backend:8080']
```

### 5. Grafana dashboard panels

The dashboard file `monitoring/grafana/provisioning/dashboards/reconx-overview.json` includes panels for:

- API request rate by endpoint;
- API P95 latency;
- open recon breaks;
- trades created per second;
- reconciliation duration histogram.

Grafana datasource provisioning uses Prometheus datasource UID:

```text
reconx-prometheus
```

### 6. Alerting — ADV093, ADV094

Prometheus alert rules are defined in:

```text
monitoring/prometheus/alerts.yml
```

Configured alerts:

- `TooManyReconBreaks` when `recon_break_count > 50` for 5 minutes.
- `HighApiLatencyP95` when API P95 latency exceeds 500 ms for 3 minutes.
- `KafkaDlqGrowing` when messages appear in `trade-events-dlq`.

## Verification commands

### Backend compile

```bash
cd backend
./mvnw -q clean compile
```

### Run backend locally

```bash
cd backend
./mvnw spring-boot:run
```

Then check:

```bash
curl -s http://localhost:8080/api/actuator/prometheus \
  | grep -E "trade_created_total|trade_value_total|recon_break_count|reconciliation_duration_seconds"
```

### Run with Docker Compose

```bash
docker compose up -d --build
```

Check Prometheus:

```bash
curl -s 'http://localhost:9090/api/v1/query?query=up{job="reconx-backend"}' | jq
```

Check Grafana datasource:

```bash
curl -u admin:admin http://localhost:3000/api/datasources/uid/reconx-prometheus | jq
```

Open Grafana:

```text
http://localhost:3000
username: admin
password: admin
```

## Notes / caveats

- The Day 6 observability code is present, but some earlier/later business flows in this repo still contain TODOs. Metrics that depend on trade creation or reconciliation only move when those flows actually execute.
- `ReconciliationEngine.reconcile()` currently has the `@Timed` annotation, but its body still contains earlier Day 3 TODOs in this repo. The timer metric will be meaningful only after that method executes successfully.
- `application.yml` exposes `health,info,metrics,prometheus,env,loggers`; it does **not** currently expose `caches`. If `/actuator/caches` is required for demo verification, add `caches` to the exposure list later.
- `ADV092`, `ADV095`, and `ADV096` were not clearly visible in the current codebase during documentation generation and should be confirmed with the team if they were assigned.

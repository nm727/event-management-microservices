# KAN-14 - Monitoring, tracing and load balancing

## Architecture

Java 17, Boot 2.7.18 and Cloud 2021.0.9 remain unchanged. KAN-13 was committed at `d4cf537` before this work; the branch is `feature/event-microservices`. The original monolith is unchanged.

All six Spring applications expose health, info and Prometheus endpoints. Boot's Micrometer registry collects HTTP counts/status/latency histograms and JVM metrics, labelled with `application`. Prometheus adds `service` and `instance` labels to each target. It scrapes seven JVMs (including two Logistics instances), plus itself, every 5 seconds. The Docker Desktop configuration uses `host.docker.internal` to reach the host JVMs.

Dependencies are BOM-managed: Micrometer Prometheus registry **1.9.17**, Spring Cloud Sleuth/Zipkin **3.1.10**. Existing Resilience4j **1.7.0** already includes its Micrometer integration, so no duplicate binder is added. Axon remains **4.9.2**. Sleuth is the compatible Boot 2 tracing integration; no Boot 3 Micrometer Tracing dependency was introduced.

Sleuth instruments Gateway's reactive HTTP flow, Event's servlet requests and OpenFeign, and remote servlet requests. B3 trace context is propagated; completed spans are exported over HTTP to Zipkin. Sampling defaults to 10%, configurable with `TRACING_SAMPLE_PROBABILITY`; the demo uses 100%. `ZIPKIN_URL` overrides the local endpoint. Sleuth adds application/trace/span IDs to normal logs. The opt-in Logistics diagnostic logs only an instance label, not request bodies or query strings.

Existing metrics already describe this workload; no duplicate custom business counters were added. Reserved logistics cost remains the authoritative KAN-12 summary value rather than a high-cardinality per-event metric.

References: [Boot 2.7 Actuator/Micrometer](https://docs.spring.io/spring-boot/docs/2.7.18/reference/html/actuator.html) and [Sleuth setup and log correlation](https://docs.spring.io/spring-cloud-sleuth/docs/3.1.9/reference/html/getting-started.html).

## Ports and local scope

| Component | Address |
| --- | --- |
| Gateway | http://localhost:8080 |
| Event / Participant | http://localhost:8081 / http://localhost:8082 |
| Logistics instances | http://localhost:8083 / http://localhost:8084 |
| Eureka / Config Server | http://localhost:8761 / http://localhost:8888 |
| Axon dashboard / gRPC | http://localhost:8024 / localhost:8124 |
| Prometheus | http://localhost:9091 |
| Grafana dashboard | http://localhost:3000/d/events-observability |
| Zipkin | http://localhost:9411 |

Prometheus uses host **9091**, leaving the original monolith's 9090 alone. Monitoring Docker ports bind only to loopback. Grafana allows anonymous **Viewer** access to the provisioned dashboard; basic authentication, login form and sign-up are disabled. No credential is committed for this local viewer workflow. This is not a production security configuration. Application actuator exposure is restricted to health/info/prometheus; env, heapdump and configprops are not exposed. Metrics are accessed directly on service ports, not routed publicly by Gateway. The demo checks actuator discovery links; Config Server can legitimately answer /actuator/env through its separate /{application}/{profile} configuration route, which is not the actuator env endpoint.

The merged monitoring Compose file also applies a local Axon heap limit of 384 MB; Zipkin uses 256 MB. The live script runs application JVMs with 192 MB heaps and Serial GC, starting them sequentially to reduce memory pressure. These are demonstration settings, not production capacity recommendations. Infrastructure readiness is bounded at five minutes per service and application polling at two minutes. Keep several GB of host RAM available. Always merge the Axon and monitoring Compose files when starting infrastructure.

Prometheus 3.15.0 and Grafana 13.2.3 are pinned by image digest; Zipkin is pinned to 3.4.4. Prometheus and Grafana have separate persistent named volumes. Zipkin deliberately uses in-memory storage: trace data disappears when its container stops, so the demo saves JSON evidence under an ignored target directory. Existing Axon and MySQL volumes are never deleted or recreated.

## Verified metric names and dashboard

Metric names and labels were inspected from the actual application's Prometheus scrape before writing these queries. The provisioned datasource is UID `prometheus`; dashboard UID is `events-observability`.

| Panel | PromQL / interpretation |
| --- | --- |
| Availability | `up{job="spring-services"}`: scrape health, not a full business transaction |
| Requests/second | `sum by (application) (rate(http_server_requests_seconds_count{uri!~"/actuator.*"}[1m]))` |
| HTTP errors/second | `sum by (application,status) (rate(http_server_requests_seconds_count{status=~"4..|5..",uri!~"/actuator.*"}[1m]))` |
| p95 latency | `histogram_quantile(0.95, sum by (le,application) (rate(http_server_requests_seconds_bucket{uri!~"/actuator.*"}[1m])))` |
| JVM heap | `sum by (application,instance) (jvm_memory_used_bytes{area="heap"})` |
| Circuit state | `resilience4j_circuitbreaker_state{application="event-service"}`, labelled by dependency `name` and `state`; 1 means active |
| Retry outcomes | `sum by (name,kind) (rate(resilience4j_retry_calls_total{application="event-service"}[1m]))` |
| Rate-limit permits | `resilience4j_ratelimiter_available_permissions{application="event-service"}` |
| Logistics distribution | `sum by (instance) (rate(http_server_requests_seconds_count{application="logistics-service",uri!~"/actuator.*"}[1m]))` |

Retry metrics count completed logical lookups, classified by success/failure and whether retry occurred; they do not count individual attempts. Rate-limit permits are a gauge, not a rejection counter; HTTP 429 appears in the HTTP error metrics. Idle time series can show zero/NaN for rates/percentiles until there is traffic. Actuator traffic is excluded from business HTTP panels.

KAN-12's 3 attempts, 500 ms wait and 5 logical calls/second per dependency are unchanged. A summary with many IDs can still return 429. No entity IDs or trace IDs are used as metric labels.

## Load balancing

Two instances run from the same Logistics JAR on ports 8083 and 8084, registered as `logistics-service` with distinct instance IDs. They share **logistics_db**, which is correct for replicas of one service; neither accesses Event or Participant databases. Gateway's existing `lb://logistics-service` route uses Eureka and Spring Cloud LoadBalancer.

The `observability` profile enables `X-Service-Instance: logistics-service:<port>` on Logistics API responses. JSON contracts do not change. Outside that profile the diagnostic filter is absent. The demo records 12 successful Gateway requests and requires both instance headers, then stops its second JVM and requires 12 successful requests exclusively from port 8083 after registry refresh.

For a bounded local demonstration only, the script uses 5-second registry fetch/heartbeat intervals, a 15-second lease expiration, a 1-second server eviction interval, disabled Eureka self-preservation and disabled LoadBalancer cache. These are process arguments, not changed production defaults. Immediate zero-error failover is not claimed: stale discovery entries may briefly cause failures before eviction and refresh. No second Event instance is introduced.

## Running

Prerequisites: Java 17 with JAVA_HOME, Docker Desktop, existing MySQL databases on 3308/3309/3310, and free application ports. The managed demo reuses running infrastructure, starts missing containers and owns only those starts. It starts hidden Java processes and deletes only API records it created. CQRS history/tombstones and Docker volumes are retained.

```powershell
foreach ($module in @('discovery-server','config-server','event-service','participant-service','logistics-service','api-gateway')) {
    .\mvnw.cmd -B -f "$module/pom.xml" package '-Dspring.cloud.config.enabled=false'
    if ($LASTEXITCODE -ne 0) { throw "Build failed: $module" }
}
docker compose -f docker-compose.axon.yml -f docker-compose.monitoring.yml config --quiet
.\scripts\Test-KAN14Live.ps1
```

The script verifies health/Eureka registration, seven Prometheus targets, JVM labels, restricted endpoints, Grafana provisioning and datasource access, a real four-service Zipkin trace, two-instance distribution, post-stop survivor routing, and CQRS create/update/delete with Feign summary cost 241.00. It saves scrapes, trace JSON, routing counts and dashboard-query results under `event-service/target/kan14-live-<timestamp>/`. All polling has bounded timeouts; first-time image downloads depend on network speed.

To keep dashboards available after the managed demo, start infrastructure yourself first; the script will reuse it:

```powershell
docker compose -f docker-compose.axon.yml -f docker-compose.monitoring.yml up -d
.\scripts\Test-KAN14Live.ps1
# Inspect dashboard/trace while the demo runs. Afterwards Grafana retains historical metrics.
# Stop only infrastructure you started; do not use down -v or --remove-orphans.
docker compose -f docker-compose.axon.yml -f docker-compose.monitoring.yml stop prometheus grafana zipkin axon-server
```

For manual Logistics replica startup after Eureka, Config Server and the other JVMs are running:

```powershell
& "$env:JAVA_HOME/bin/java.exe" -jar logistics-service/target/logistics-service-1.0.0-SNAPSHOT.jar --spring.profiles.active=cloud,observability --server.port=8084 --eureka.instance.instance-id=logistics-second
```

## Automated verification and regressions

```powershell
.\mvnw.cmd -B -f event-service/pom.xml test
.\mvnw.cmd -B -f participant-service/pom.xml test '-Dspring.cloud.config.enabled=false'
.\mvnw.cmd -B -f logistics-service/pom.xml test '-Dspring.cloud.config.enabled=false'
.\mvnw.cmd -B test
```

On 2026-11-29, all six modules packaged successfully. **Event 38 + Participant 4 + Logistics 5 = 47 microservice tests passed**; **30 original-monolith tests also passed**, giving **77 total, zero failures/errors**. Infrastructure modules currently contain no tests.

The three new Event tests use a real embedded HTTP server, H2 and two controlled remote HTTP servers. They verify endpoint exposure and actual HTTP/JVM/Resilience4j metrics, inbound B3 propagation through real Feign HTTP, and named-client load distribution. External Eureka/Axon/Zipkin are not required; Zipkin export is disabled in unit/integration test profiles. Existing KAN-12 and KAN-13 tests remain intact.

Live verification passed on **2026-11-29**. Final evidence: `event-service/target/kan14-live-20261129-220557/`.

- All seven application targets were UP; all nine provisioned Grafana panel queries returned data through its real datasource.
- Trace `822c45810d6b4de59b6caa79c28fca7a` contains seven exported spans across Gateway, Event, Participant and Logistics. The demo supplies B3 multi-headers and checks Gateway-to-Event span linkage. Saved spans also show Event-to-dependency parent linkage; shared client/server IDs are normal Brave span joining.
- Twelve Gateway requests reached Logistics 8083 seven times and 8084 five times. After stopping 8084 and discovery refresh, twelve consecutive requests reached 8083 successfully.
- CQRS create/update/delete, Feign assignments and summary cost **241.00** passed; remote records survived Event deletion.
- Owned API records, JVMs and infrastructure containers were cleaned up. Persistent volumes, event history and tombstones remain.

The unchanged KAN-12 full live regression passed (`event-service/target/kan12-live-20261129-215939/`): registration, configuration, routing, duplicate assignment protection, Event restart persistence, actual Participant/Logistics JVM outages with repeated 503 responses, and recovery to 241.00.

The unchanged KAN-13 full live regression passed (`event-service/target/kan13-live-20261129-220229/`): create/idempotence, Feign cost, Event restart persistence, update, invalid command rejection without an event, deletion/idempotence and remote-record preservation. Axon was already running for this regression, so its container restart was skipped; this run does not claim to reverify an Axon container restart.

Earlier live attempts exposed an incorrect Config Server endpoint assertion and host memory pressure during startup. The route-aware assertion, bounded waits, sequential startup and local heap limits were applied before the successful final run. No unresolved live-demo failures remain. Browser dashboard layout still requires manual visual inspection.

Full existing live regression commands (Axon must be running):

```powershell
.\scripts\Test-KAN12Live.ps1
.\scripts\Test-KAN13Live.ps1
```

## Teacher demonstration

1. Open Eureka and show both Logistics registrations.
2. Open Prometheus Targets and show seven application targets UP; inspect service/instance labels.
3. Open the provisioned Grafana dashboard and generate requests through Gateway.
4. Run the live script and open its printed trace ID in Zipkin; show Gateway, Event, Participant and Logistics spans sharing the trace.
5. Compare the saved instance counts before/after stopping the second Logistics JVM.
6. Show the same CQRS-created Event participating in Feign assignments and a 241.00 summary, then its update/delete history.

The script verifies provisioning and datasource/query APIs, not the browser's visual rendering. Visual dashboard layout is a manual UI inspection. Zipkin storage is temporary; Grafana and Prometheus persist. Static Prometheus targets are appropriate to this fixed local topology, not dynamic production service discovery. MySQL/Axon exporter deployment, alerting and production monitoring authentication are outside this task.

## Git review

No commit, push or Jira update is performed. Nothing is staged. The exact scope is **15 modified and 9 new files**:

- `api-gateway/pom.xml`
- `api-gateway/src/main/resources/application.yml`
- `config-server/pom.xml`
- `config-server/src/main/resources/application.yml`
- `discovery-server/pom.xml`
- `discovery-server/src/main/resources/application.yml`
- `docker-compose.monitoring.yml`
- `event-service/pom.xml`
- `event-service/src/main/resources/application.yml`
- `event-service/src/test/java/tn/fst/eventservice/ObservabilityIntegrationTest.java`
- `event-service/src/test/resources/application-test.yml`
- `KAN-14-README.md`
- `logistics-service/pom.xml`
- `logistics-service/src/main/java/tn/fst/logisticsservice/observability/InstanceDiagnosticFilter.java`
- `logistics-service/src/main/resources/application.yml`
- `logistics-service/src/test/resources/application-test.yml`
- `monitoring/grafana/dashboards/events.json`
- `monitoring/grafana/provisioning/dashboards/events.yml`
- `monitoring/grafana/provisioning/datasources/prometheus.yml`
- `monitoring/prometheus/prometheus.yml`
- `participant-service/pom.xml`
- `participant-service/src/main/resources/application.yml`
- `participant-service/src/test/resources/application-test.yml`
- `scripts/Test-KAN14Live.ps1`

Final review: git diff --check passed. No credentials or generated artifacts are added; target logs and evidence are ignored. The original monolith, KAN-12/KAN-13 live scripts and other branches remain unchanged. Stage only the files listed above after review.

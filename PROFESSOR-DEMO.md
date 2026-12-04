# Professor demo - one simultaneous environment

> Current memory policy: RAM and swap thresholds emit warnings and do not stop startup. Measurements, sequential startup, readiness timeouts and rollback for actual failures remain enabled. Earlier RAM-blocked attempts below are historical.

> Latest evaluation dashboard: http://localhost:3000/d/professor-evaluation. See the final evaluation verification section for current evidence; earlier dated runs are historical.

## Original verification status (2026-12-04; measurement update below)

**The complete concurrent environment has not been verified on this host.** Preflight correctly blocked startup: about **1.21 GB free Windows RAM**, versus a conservative **7.2 GB startup reserve** for eight missing host processes and seven stopped containers. Docker reported an approximately **7.63 GiB VM limit**, not free memory. Its one running container, the unrelated `events-app`, used about 153.4 MiB and was left alone. No required presentation container or JVM was started, and no outage was injected.

The 7.2 GB value is a safety estimate, **not a measured full-stack footprint**. It includes process/native-memory headroom; Java heap limits do not bound resident memory. No full-stack peak measurement is available.

Verified here: simulated cleanup checks confirm only owned matching identities are stopped and incomplete shutdown retains ownership for retry; all three PowerShell files parse; the lightweight Angular production server serves /, SPA routes and runtime configuration (200), proxies an unavailable Gateway as 502, and rejects traversal (403). Observed Node working set/peak: **33.2 MB** during this limited smoke test, then stopped. Existing reports verify the controlled failure tests below; these were inspected, not rerun. Saved KAN-17 evidence contains all four gates **OK**. Neither Sonar nor Nexus is started.

## Start, verify and stop

Run from the repository root with Java 17/JAVA_HOME, Node 22 and Docker Desktop already available:

```powershell
.\scripts\Start-ProfessorDemo.ps1 -Mode Preflight
.\scripts\Start-ProfessorDemo.ps1
# Later, recheck the SAME session without restarting it:
.\scripts\Start-ProfessorDemo.ps1 -Mode Verify
# Explicit shutdown:
.\scripts\Start-ProfessorDemo.ps1 -Mode Stop
```

Start uses existing packaged JARs and `frontend/dist/events-management-frontend/browser/`. Build/package beforehand if missing or stale; it never runs Maven, npm install, tests or scanners. It serves the production bundle with a 128 MB Node heap and proxies /api to Gateway, preserving runtime configuration and SPA navigation. No backend CORS change is needed.

Default Java heaps: 192 MB each, configurable with `-JavaHeapMB 256`. Startup is sequential. Seven existing containers are required: three named business MySQL containers and the existing Compose project's Axon and Zipkin, plus the original containers named grafana and prometheus. Missing/ambiguous containers or wrong port mappings are errors; the launcher never creates/recreates containers or volumes.

Compatible healthy host processes and running containers are reused. Incompatible occupied ports cause a clear refusal. Existing Angular dev servers are not silently replaced; stop your own dev server before using the production presentation server. Paused/unhealthy or otherwise incompatible resources may need owner intervention.

Ownership, PID creation times, executable paths, exact container IDs, sampled host free RAM and process resident/peak working sets are saved under ignored `target/professor-demo/`. Shutdown affects only resources started by this launcher. A failed startup rolls back only those resources. Reused resources remain running. Do not delete the state file before shutdown; it is the ownership record. Do not run launcher/failure commands concurrently in multiple terminals. A forced parent termination or Windows crash cannot guarantee finally cleanup; retry Stop when available.

The original whole-stack estimate is advisory; the measured per-step admission and strengthened stop conditions are documented in the update below. Docker stats are printed without changing Docker/WSL limits. No browser tabs open automatically.

Low-memory warnings are advisory; startup continues at the user's request. The launcher never substitutes a partial/monitoring-disabled environment. Once resources are sufficient, one Start followed by Verify must pass before claiming presentation readiness.

## URLs and recommended tab order

Open tabs individually to conserve browser memory.

| Order / interface | URL |
| --- | --- |
| 1 Angular | http://127.0.0.1:4200 |
| 2 Eureka (including Logistics 8083 and 8084) | http://localhost:8761 |
| 3 Config Server | http://localhost:8888/event-service/cloud |
| Gateway | http://localhost:8080/api/events |
| Event Swagger | http://localhost:8081/swagger-ui/index.html |
| Participant Swagger | http://localhost:8082/swagger-ui/index.html |
| Logistics Swagger | http://localhost:8083/swagger-ui/index.html |
| Logistics B | http://localhost:8084/api/logistics |
| 4 Axon dashboard (gRPC 8124) | http://localhost:8024 |
| 5 Grafana | http://localhost:3000/d/professor-microservices |
| 6 Prometheus | http://localhost:9090 |
| 7 Zipkin | http://localhost:9411/zipkin/ |

Verify checks all HTTP URLs in one continuing session, Eureka registrations, centralized configuration actually loaded by Event, Gateway and frontend proxy routing, CQRS list queries, Axon TCP 8124, all seven Prometheus targets UP, Grafana login protection and authenticated queries for every provisioned panel, distribution headers from both Logistics replicas and a retrieved Gateway-to-Logistics trace. It creates **no business records**.

A full four-service Feign trace needs your assigned Event; startup does not claim that stronger trace. Logs, readiness timestamps, distribution counts and retrieved spans are stored in target/professor-demo. HTTP checks are a bounded sweep, not a guarantee against a subsequent service failure.

## Manual Angular scenario

1. Create Participant: surname Demo, first name Professor, role **ORGANISATEUR**.
2. Create Logistics: description Projector, **Reserved**, price **120.50**, quantity **2**.
3. Create Event using **CQRS**, a description and valid dates. Wait for projection confirmation. Note numeric Event ID and UUID.
4. Show its persisted MySQL mapping (read-only):
   ` .\scripts\Show-ProfessorFailures.ps1 -Mode Projection -EventId 20 `
   Replace 20 everywhere below with your actual numeric ID.
5. Open Event details; assign both records. Show **reservedCost 241.00**, separate from legacy stored cout.
6. View command history (Created); update the Event through the UI, reopen history (Updated).
7. Capture the real correlated trace:
   ` .\scripts\Show-ProfessorFailures.ps1 -Mode Trace -EventId 20 `
   This GET summary must retrieve spans from Gateway, Event, Participant and Logistics before printing its Zipkin URL.
8. Edit Logistics price to **150.25**, return to Event and refresh cost: **300.50**.
9. Run selected failure demonstrations while the Event still exists. Use one Participant and one Logistics assignment for predictable circuit probes. Pause other summary refreshes while demonstrating state transitions.
10. Delete Event through CQRS. Participants and Logistics must remain listed; their databases are independent. Delete the remote demo records manually afterward if desired. Axon history/tombstones intentionally remain.

## Failures and resilience

All live modes use the numeric Event ID and read the actual baseline cost; recovery must equal that baseline. No records are automatically created/deleted. Monitoring and all non-targeted services remain running.

```powershell
# Live Participant JVM outage: summary 503, local Event/links 200, Logistics still readable.
.\scripts\Show-ProfessorFailures.ps1 -Mode Service -EventId 20
# Live Logistics database outage: summary 503, local links and Participant remain readable.
.\scripts\Show-ProfessorFailures.ps1 -Mode Database -EventId 20
# Stop only Logistics B; Gateway must use A, then both after B restarts.
.\scripts\Show-ProfessorFailures.ps1 -Mode Replica
# Actual burst statuses and rate metrics; 429 is checked, recovery follows.
.\scripts\Show-ProfessorFailures.ps1 -Mode RateLimit -EventId 20
```

Service/Replica controls match PID, creation time and executable. Reused process/container shutdown requires typing its exact key/name at an explicit confirmation prompt. Owned resources are already authorized by the managed demo. Restoration uses the exact saved command and current terminal environment; ensure the same environment credentials are available before approving an outage of a reused process. Database mode targets only the recorded Logistics MySQL container ID; no volumes or SQL data are removed. Its other clients are also affected while stopped.

Restoration is attempted in finally even after an assertion fails. Failed restart/readiness is an error, never a claimed recovery. If interrupted forcibly, restore the exact resource manually and rerun Verify. Avoid deliberately destructive failures when memory is near the safety floor.

Service mode captures real participant circuit gauges before failure, during OPEN, after the first successful HALF_OPEN probe and after the second CLOSED probe. It requires one assigned Participant and fails the evidence check if any gauge was not captured; HTTP 503 alone proves neither retry count nor circuit transitions. Other concurrent summary requests can consume probes.

RateLimit's sequential burst may straddle a one-second window and fail to observe 429; it reports that honestly. Exact permit count and retry gaps are backed by the deterministic controlled tests.

### Controlled HTTP fault evidence (not real-stack corruption)

```powershell
.\scripts\Show-ProfessorFailures.ps1 -Mode Evidence
# Individually selectable saved evidence:
.\scripts\Show-ProfessorFailures.ps1 -Mode Slow
.\scripts\Show-ProfessorFailures.ps1 -Mode Malformed
.\scripts\Show-ProfessorFailures.ps1 -Mode Network
.\scripts\Show-ProfessorFailures.ps1 -Mode Resilience
.\scripts\Show-ProfessorFailures.ps1 -Mode Circuit
# Optional fresh selected test BEFORE presentation, or with >=3 GB spare:
.\scripts\Show-ProfessorFailures.ps1 -Mode Slow -RunControlledTests
```

| Mode | Actual assertions in existing tests |
| --- | --- |
| Slow | 6000 ms upstream delay; HTTP 503, exactly 3 attempted HTTP calls, total under 5500 ms, no link saved. Test-specific faster timeout/retry settings apply. |
| Malformed | Invalid JSON, incomplete price data and mismatched IDs produce 502 with no assignment. |
| Network | Incorrect SimpleDiscoveryClient socket address produces 503 and no valid upstream hit; restoring address produces 200. Real Eureka is not reconfigured. |
| Resilience | Real configuration: 3 attempts, measured >=500 ms gaps; 5 permits/second per dependency; 429 without transport call; refill and independence. Feign transport is mocked in this suite. |
| Circuit | Controlled HTTP calls: 4 logical failures / 12 calls, OPEN rejects without extra calls, two later successful probes recover CLOSED. HALF_OPEN is captured in the live mode, not asserted by this older test. |

Without RunControlledTests these modes display **saved Surefire results and their file dates**, not newly injected failures. They do not claim a current test rerun or that the reports represent later source changes. Fresh selected runs are sequential, bounded to four minutes, use conservative JVM heaps, write separate reports and leave presentation services untouched. They are never launched during startup.

## Monitoring and assignment evidence checklist

| Teacher requirement | Show |
| --- | --- |
| Independent services / MySQL | Three database containers on 3308/3309/3310; Projection command; deleting Event preserves remote records |
| Config / Eureka / Gateway | HTTP URLs above; Event actuator/info configuration=centralized; two Logistics registrations |
| OpenFeign | Manual ID assignments and summary; four-service retrieved trace |
| Retry, RateLimiter, CircuitBreaker, fallback | Controlled settings/counter assertions plus live circuit gauges and explicit HTTP statuses; no synthetic zero cost |
| Service, slow, malformed, network, DB failures | Five modes above, clearly labelled live vs controlled |
| CQRS / Axon / events / aggregate / projection | Event history API and Axon dashboard; event-service/.../cqrs/EventMessages.java, EventAggregate.java, EventProjection.java, EventQueryController.java; read-only MySQL mapping |
| Micrometer / Prometheus / Grafana | Seven UP application targets, real Grafana datasource query and provisioned dashboard |
| Zipkin | Exact trace URL printed only after spans are retrieved; startup two-service trace vs manual four-service summary trace |
| Load balancing / recovery | Saved X-Service-Instance counts for 8083/8084; Replica mode |
| Swagger / Postman | Three Swagger URLs; import postman/KAN-15.postman_collection.json, set Gateway variable, use captured IDs |
| End-to-end business scenario | Manual Angular sequence above with 241.00 then 300.50 cost |
| Automated tests / Git / Jira | Existing test reports, KAN READMEs; git log --oneline; open existing Jira evidence manually (scripts do not update Jira) |
| Frontend excellence | Responsive Angular UI, CQRS-safe writes, loading/error handling; KAN-16 |
| Sonar quality | .\scripts\Test-KAN17Sonar.ps1 -Mode Present; saved four OK gates, no server startup |

Useful Prometheus expressions (also usable in Grafana Explore):

- `up{job="spring-services"}`
- `sum by(application)(http_server_requests_seconds_count)`
- `rate(http_server_requests_seconds_sum[1m]) / rate(http_server_requests_seconds_count[1m])`
- `sum by(application,status)(http_server_requests_seconds_count{status=~"5.."})`
- `jvm_memory_used_bytes`
- `resilience4j_circuitbreaker_state{name="participant"}`
- `resilience4j_retry_calls_total`
- `resilience4j_ratelimiter_available_permissions`

Labels/series can vary by exporter; use the existing Grafana dashboard and the saved raw Event metrics to inspect actual values. A scrape can miss short HALF_OPEN states; the failure helper captures direct metrics between probes. For tracing, use the printed trace ID rather than claiming a trace is present from a request alone.

## Troubleshooting and limitations

- No Docker daemon: start Docker Desktop yourself, wait for readiness, rerun Preflight; the launcher does not change its settings.
- Low RAM: close unused apps yourself; no phased stack or automatic unrelated-process shutdown is offered. Present saved Sonar evidence instead of running its server.
- Missing container or incompatible mappings: correct it outside this launcher after inspecting ownership/data. The launcher deliberately cannot recreate infrastructure.
- Stale Eureka/cache: bounded waits allow registration/eviction. Inspect 8083/8084 registrations and retry Verify; never invent successful distribution.
- Missing tracing/instance headers or fewer than seven Prometheus targets: an existing process may lack the cloud/observability profiles. It is not silently replaced; stop your own incompatible process and rerun.
- Lost state file, changed PID, failed recovery: do not kill by process name. Inspect the saved exact identity/logs and restore manually.
- Production bundle is already built; rebuild separately after frontend source edits. This presentation server is local-only, not an authenticated production hosting system.
- Current live CQRS/Feign, seven-target Grafana, four-service trace, distribution, live outage recovery and concurrent interface results remain **unexecuted in this change because RAM preflight blocked startup**. Existing earlier isolated successes do not substitute for this full-session verification.

Exact staging scope (all new files): `scripts/Start-ProfessorDemo.ps1`, `scripts/ProfessorDemo.Common.ps1`, `scripts/Show-ProfessorFailures.ps1`, `scripts/professor-frontend.cjs`, `PROFESSOR-DEMO.md`. No existing backend/frontend code or configuration changed. Generated state/logs/reports are ignored; do not stage them. No commits, pushes or Jira changes.

## Measured sequential admission update

The former 7.2 GB whole-stack estimate is now **advisory**. It counted the small Angular server as a JVM and used an unmeasured uniform container allowance. It was not proof that 6.59 GB cannot fit; nor is Docker's VM MemAvailable additional Windows RAM.

Start now admits each missing component separately after measuring Windows free RAM, Docker /proc/meminfo MemAvailable and swap usage, WSL resident memory and per-container docker stats. It requires a **1.5 GB Windows reserve plus the next-step budget**: 1 GB for a container, at least 0.65 GB for a JVM (scaled for configured heap), or 0.125 GB for the previously measured production Node server. Initial admission requires 2.5 GB host free and 2 GiB VM available. This authorizes only a reversible measurement attempt, not a claim that all components fit.

Per-stage Windows minimum is strengthened to 1.5 GB; readiness polling aborts below 1 GB. Docker must retain at least 1 GiB available (plus the next container's budget before launch); swap growth over 128 MiB aborts. Original ownership protection and rollback remain. No VM free-memory value is credited against Windows requirements. Host/container measurements are sampled, not continuous peaks; process peak working sets are reported when processes exist.

Actual controlled run: initial host 3.66 GB (the user's earlier 6.59 GB was no longer available), VM available 6.80 GiB, WSL resident 1.02 GiB. Event MySQL sampled maximum 455.6 MiB, Participant 421.3 MiB, Logistics 420.8 MiB. WSL sampled maximum 2.40 GiB; minimum sampled host headroom 2.32 GB; VM available 5.48 GiB; no swap use. All three MySQL health checks succeeded. The guard blocked Axon because the next step required 2.5 GB host free. Rollback completed (state STOPPED, no running containers). No JVMs or other infrastructure were started, so no full-stack peak or simultaneous readiness is claimed.

Minimum immediate blocker: another **0.18 GB free at the Axon step** would have admitted that step only; it is not enough evidence to promise the remaining stack. Restore approximately the originally reported **6.59 GB before retrying Start**, without changing Docker settings or reducing heaps. The revised launcher can attempt that sequentially and will still stop/rollback if actual headroom fails. A higher-capacity machine is needed only if measurements with that restored headroom still block. Runtime state and snapshots are in target/professor-demo; no regression suites were rerun.

## Original monitoring configuration repair (2026-12-04)

Dashboard: **http://localhost:3000/d/professor-microservices** — sign in with your existing Grafana account. Prometheus targets: http://localhost:9090/targets.

The original containers named grafana and prometheus retain their users, data and settings. An additive spring-services scrape job targets host.docker.internal ports 8888, 8761, 8080–8084 at /actuator/prometheus every 5 seconds. The original self-scrape, global settings and other jobs remain intact. promtool validated the merged configuration before SIGHUP reloaded it without restarting Prometheus or deleting data. Original configuration backups are ignored under target/monitoring-original/20261204-152241.

Grafana provisioning adds only the Professor Prometheus datasource (UID professor-prometheus) and Microservices Observability dashboard (UID professor-microservices). Its datasource URL is http://host.docker.internal:9090, verified from inside Grafana. No Docker network changes or new containers are needed. The datasource does not replace an existing default. Login settings and passwords are unchanged. Provisioning files live in the existing container filesystem and survive container restarts, but not container deletion/recreation; keep the source files listed below.

Panels cover availability, HTTP request counts, HTTP errors, p95 response time, JVM heap, circuit states, retry outcomes, available rate permits and Logistics traffic by instance. They reuse the KAN-14 dashboard queries. No simulated measurements or fabricated zero values are used. Exercise the normal business scenario and wait at least a minute for rates/histograms; error and resilience series require relevant traffic.

Configuration is already installed. The one-time repair script refuses to overwrite an existing spring-services job on a subsequent Configure run; inspect the current job before any further change.

```powershell
# After sufficient memory is available, start the simultaneous demo as usual:
.\scripts\Start-ProfessorDemo.ps1
# Or verify monitoring alone when all seven applications are already running:
.\scripts\Configure-ProfessorMonitoring.ps1 -Mode Verify
```

Startup/Verify now requires all seven exact application targets UP and syntactically valid Prometheus responses for dashboard queries; Grafana proxy verification is optional and reported separately. Startup no longer prompts for credentials. Optional authenticated verification is explicit using -GrafanaCredential (Get-Credential); credentials stay in memory. Do not send passwords in chat. Missing targets or invalid PromQL fail verification; empty optional panels are reported and never block startup. Read-only verification evidence goes to ignored target/professor-demo/monitoring-readiness.json. No business records are created by monitoring verification.

Focused results: promtool passed; reload succeeded; self-scrape UP; all seven application targets registered. Grafana logs confirm datasource insertion and successful dashboard provisioning after correcting JSON encoding. A query executed inside Grafana returned the seven real availability series. At that check all values were 0 because the host JVMs were stopped. This does not establish seven UP targets or populated application panels; those remain pending live-stack verification.

Changed for this repair: scripts/Configure-ProfessorMonitoring.ps1 (new), scripts/Start-ProfessorDemo.ps1, monitoring/professor/datasource.yml (new), monitoring/professor/provider.yml (new), monitoring/professor/dashboards/dashboard.json (new), and this document. No business code, credentials, database volumes, existing Compose definitions or original KAN-14 monitoring files changed. No commit or push.

References: [Prometheus configuration reload](https://prometheus.io/docs/prometheus/latest/configuration/configuration/) and [Grafana provisioning](https://grafana.com/docs/grafana/latest/administration/provisioning/).

Latest live attempt: user confirmed the authenticated dashboard opens with panels. Guarded full-stack startup began with about 2.95 GiB free, started Event MySQL, then refused the next container at 2.43 GiB free versus its 2.5 GiB admission requirement. Rollback completed (session STOPPED); only the reused Grafana and Prometheus remain running. No Spring JVM was launched. Restore sufficient host memory and rerun the normal launcher; current seven targets are DOWN and populated application-panel verification is pending. This is an actual memory blocker, not a successful full-stack verification.

## Evaluation dashboard and evidence sequence (latest behavior)

Open **http://localhost:3000/d/professor-evaluation**: **Microservices — Professor Evaluation**. The earlier Microservices Observability dashboard remains intact. Both use the existing datasource UID professor-prometheus at http://host.docker.internal:9090. No users, defaults, passwords, datasource settings or historical series were replaced. New provisioning file: monitoring/professor/dashboards/evaluation.json. It was copied into the original Grafana container's existing watched dashboard directory; no replacement container or domain instrumentation was added.

Sections A–F cover architecture, per-instance Logistics distribution, resilience, failures, metrics/tracing and CQRS evidence. Units are seconds, bytes, requests/second or counts; refresh 5 seconds, recent range 15 minutes. Counter resets indicate JVM restarts. Empty errors are not fabricated zeros. Circuit gauges may miss short HALF_OPEN intervals; use direct helper captures too. Retry metrics count logical outcomes, not physical attempts; no exported dedicated fallback or allowed/rejected limiter counter was found. CQRS panels count REST calls, not Axon command/event publication.

Initial metric schema evidence came from saved raw files under event-service/target/kan15-live-20261203-151842 (metrics-8080.txt through metrics-8888.txt and event-metrics-after-demo.txt). Those files establish metric names and exporter labels; Prometheus adds job/instance labels. Current live schema/query results must be checked separately. Startup traces saved under target/professor-demo contain only Gateway and Logistics. The saved KAN-15 distributed-trace.json contains all four service names and trace ID 6c26c9e6f55c482ba49e54afb292011b; this is historical evidence, not a guarantee Zipkin still retains it. Retrieve a fresh trace with Trace mode before presenting its link.

### Demonstration actions and observable evidence

Use your own demo records; scripts do not modify persistent business data. In examples replace 20 with your numeric Event ID and UUID with its CQRS identifier. F = ./scripts/Show-ProfessorFailures.ps1. All commands below are PowerShell. Current live checks are reported after this table; prior test evidence is not a new live verification.

| Requirement / sequence | Action and direct evidence | Panel / expected observation | Evidence status |
| --- | --- | --- | --- |
| 1. Angular end-to-end / independent databases | Create Participant, reserved Logistics 120.50 × 2 and CQRS Event at localhost:4200; assign both; delete Event last | Summary 241.00, remote records remain; inspect three MySQL containers and Projection mode | Prior documented KAN-15/16; not rerun here |
| Config Server | Open localhost:8888/event-service/cloud and localhost:8081/actuator/info | Property sources and configuration=centralized; A availability | Requires current full-stack check |
| Eureka | Open localhost:8761 | Seven application instances including Logistics 8083/8084; registrations alone are not load-balancing proof | Requires current full-stack check |
| Gateway / REST / Swagger / Postman | GET localhost:8080/api/events; Swagger on 8081/8082/8083; import postman/KAN-15.postman_collection.json | Actual API bodies/statuses; A requests | Prior documented; no authentication inferred |
| 2. OpenFeign | Assign remote IDs, GET /api/events/20/summary via Gateway; F -Mode Trace -EventId 20 | Correct live remote cost; retrieved Gateway → Event → Participant/Logistics spans | Fresh trace required |
| 3. LoadBalancer distribution | ./scripts/Configure-ProfessorMonitoring.ps1 -Mode Distribution -EventId 20 | B ID lookup counters on BOTH 8083 and 8084 increase; saved before/after metrics | New read-only verifier; live result pending |
| 4. Replica loss/recovery | F -Mode Replica; observe B all-API rates and availability; repeat Distribution afterward | Surviving replica continues handling requests; both return after recovery | Live scenario not run in this change |
| 5. Retry 3 attempts / 500 ms | F -Mode Resilience; inspect ResilienceSettingsIntegrationTest assertions | C outcomes for live calls; saved test measures actual attempts/gaps | Saved isolated tests inspected and passed; dashboards cannot prove exact gaps |
| 6. RateLimiter 5/s per dependency | F -Mode RateLimit -EventId 20; also Resilience evidence | C available permits and actual Event 429; refill then successful summary | Exact limit verified in saved isolated test; live burst may straddle windows |
| 7. Circuit Breaker | F -Mode Service -EventId 20 with exactly one Participant | C closed/open/half_open gauges, failures/rejections; helper captures probes; recovery CLOSED | Saved controlled test passed; live transitions not rerun |
| 8. Fallback | Same controlled outage, inspect RemoteLookupService and actual 503 response | C HTTP 503 plus circuit/trace context, never fake zero cost | Isolated assertions passed; no dedicated fallback counter |
| 9. Service unavailable | F -Mode Service -EventId 20 | Participant unavailable, summary 503, local links readable; helper restores JVM and correct baseline cost | Live action available, not rerun |
| 10. Delay >5 seconds | F -Mode Slow; inspect slowUpstreamTimesOutWithBoundedRetries | 6000 ms upstream delay, 3 attempts, 503, bounded elapsed; no live panel change | Saved isolated HTTP test passed; test-specific timeouts apply |
| 11. Corrupt/incorrect response | F -Mode Malformed | Invalid JSON, incomplete/mismatched response → 502, no assignment; no live panel change | Saved isolated HTTP test passed |
| 12. Wrong URL/network | F -Mode Network | Wrong SimpleDiscoveryClient socket → 503; restored address → 200; no live panel change | Saved isolated HTTP test passed; Eureka untouched |
| 13. External database outage | F -Mode Database -EventId 20 | D errors/latency + C circuit; exact Logistics MySQL stop/restart; correct baseline cost returns | Live action available, not rerun; no unique DB-outage metric |
| Micrometer / Prometheus | Open each /actuator/prometheus and localhost:9090/targets | A seven UP, JVM/request series; D duration/error series | Schema checked in saved raw exports; live verification pending |
| Grafana | Open evaluation URL; optional authenticated verifier below | Real datasource query series, optional empty failure panels allowed | Installed separately; live query verification pending |
| 14. CQRS commands/events/aggregate | Swagger command POST/PUT/DELETE, then UUID history; inspect cqrs/EventMessages.java and EventAggregate.java | Created/Updated/Deleted history; F REST request activity | Prior KAN-13 verification, not rerun; REST counters are not event-store evidence |
| Axon Server / event store | Open localhost:8024; inspect history endpoint | Persisted aggregate event sequence | Prior KAN-13; current availability requires live check |
| MySQL projection / @QueryHandler | F -Mode Projection -EventId 20; inspect cqrs/EventProjection.java and EventProjectionState.java | UUID ↔ numeric mapping, checkpoint; QueryGateway-backed GET result | Read-only SQL evidence; prior KAN-13 |
| Separate command/query REST | POST /api/events/cqrs/commands; poll GET /api/events/cqrs/queries/UUID; history suffix /history | 202 command receipt; eventual projected DTO; F REST counts | Prior KAN-13; no automatic business writes in this change |
| 15. Zipkin | F -Mode Trace -EventId 20; open only the returned verified trace URL | Gateway client → Event server, Event client → Participant/Logistics servers, same traceId | Saved four-service trace inspected; fresh trace pending |
| Tests / Git / Jira / quality | F -Mode Evidence; inspect XML/assertions; git log --oneline; existing Jira manually; Test-KAN17Sonar.ps1 -Mode Present | Dated actual tests, commits, existing saved gates | Saved test checks rerun without executing tests; no Jira/commit changes |
| Authentication / authorization | Inspect Gateway security configuration and application APIs | Grafana login exists; application API authentication/authorization is NOT established | Missing if required by assignment; Gateway routing is not security |

No live integration for Slow/Malformed/Network was added: existing isolated evidence remains explicit. If live scraped fault injection is later required, first review a separate proposal for an isolated demo-only upstream fixture; never add destructive production endpoints.

### Verification without repeated login prompts

Normal Start/Verify validates seven exact UP targets and all evaluation PromQL responses directly through Prometheus. It records zero-series panels as empty, not failures. It does not claim authenticated Grafana verification unless explicitly run:

```powershell
# Only after the complete stack is running; credentials stay in memory:
.\scripts\Configure-ProfessorMonitoring.ps1 -Mode Verify -GrafanaCredential (Get-Credential)
# One existing Logistics assignment; pause other traffic during attribution:
.\scripts\Configure-ProfessorMonitoring.ps1 -Mode Distribution -EventId 20
# Repeat GET summary once per second, not a tight burst, during visual inspection.
```

Distribution reads an existing summary 12 times through Gateway and records actual per-instance counter deltas; it creates no records. During Replica mode, use B all-API requests for the helper's collection-GET traffic. For summary-specific failover, repeat summary requests from a separate terminal while that outage is active; allow discovery/cache recovery and do not run two outage helpers concurrently. Safe restoration remains in the existing helper's finally block. Recovery is successful only when baseline cost/traffic actually returns.

### Exact evaluation PromQL

These expressions use metric names found in saved raw exports; live API validation status is separate. All charts use the existing datasource, not synthetic series.

| Panel | Expression |
| --- | --- |
| Seven Spring applications - 1 UP / 0 DOWN | `up{job="spring-services"}` |
| Business request counts by application and instance | `sum by(application,instance) (http_server_requests_seconds_count{job="spring-services",uri!~"/actuator.*"})` |
| JVM heap by application and instance | `sum by(application,instance) (jvm_memory_used_bytes{job="spring-services",area="heap"})` |
| Logistics A 8083 and B 8084 availability | `up{job="spring-services",instance=~".*:808[34]"}` |
| Logistics ID lookup requests - A versus B | `sum by(instance) (http_server_requests_seconds_count{job="spring-services",application="logistics-service",method="GET",uri=~"/api/logistics/.*"})` |
| Logistics ID lookups per second - failover and recovery | `sum by(instance) (rate(http_server_requests_seconds_count{job="spring-services",application="logistics-service",method="GET",uri=~"/api/logistics/.*"}[1m]))` |
| All Logistics API requests by instance | `sum by(instance) (rate(http_server_requests_seconds_count{job="spring-services",application="logistics-service",uri=~"/api/logistics.*"}[1m]))` |
| Retry logical-call outcomes | `resilience4j_retry_calls_total{job="spring-services",application="event-service"}` |
| Rate limiter available permissions | `resilience4j_ratelimiter_available_permissions{job="spring-services",application="event-service"}` |
| Event HTTP 429 responses | `sum by(status,uri) (http_server_requests_seconds_count{job="spring-services",application="event-service",status="429"})` |
| Circuit CLOSED / OPEN / HALF_OPEN | `resilience4j_circuitbreaker_state{job="spring-services",application="event-service",state=~"closed\|open\|half_open"}` |
| Circuit failed logical calls | `resilience4j_circuitbreaker_calls_seconds_count{job="spring-services",application="event-service",kind="failed"}` |
| Circuit rejected calls | `resilience4j_circuitbreaker_not_permitted_calls_total{job="spring-services",application="event-service"}` |
| Event HTTP 503 - inspect cause before calling it fallback | `sum by(uri,status) (http_server_requests_seconds_count{job="spring-services",application="event-service",status="503"})` |
| HTTP errors by service and status | `sum by(application,status) (rate(http_server_requests_seconds_count{job="spring-services",status=~"4..\|5..",uri!~"/actuator.*"}[1m]))` |
| Mean HTTP response duration | `sum by(application) (rate(http_server_requests_seconds_sum{job="spring-services",uri!~"/actuator.*"}[1m])) / sum by(application) (rate(http_server_requests_seconds_count{job="spring-services",uri!~"/actuator.*"}[1m]))` |
| CQRS REST command/query request counts | `sum by(method,uri,status) (http_server_requests_seconds_count{job="spring-services",application="event-service",uri=~"/api/events/cqrs/.*"})` |

### Evaluation verification result (2026-12-04)

- New dashboard: 6 requirement sections, 17 metric panels and 4 explanatory/link panels; existing dashboard and datasource preserved. Grafana provisioning logs show successful loading with no dashboard errors. Datasource provisioning still identifies professor-prometheus at host.docker.internal:9090.
- All 17 PromQL expressions returned success from the running original Prometheus API. Evidence: target/professor-demo/evaluation-query-check.json. Application metric names were also checked against the saved raw KAN-15 exporter output. PowerShell syntax checks passed for both changed scripts. No builds or test suites ran.
- After the first scrape cycle, Prometheus returned seven actual spring-services availability series, all DOWN; self-monitoring was UP. A query from inside Grafana returned a real prometheus_build_info series. This verifies network reachability and query syntax, not populated application charts or authenticated Grafana proxy execution.
- Saved Slow, Malformed, Network, Circuit and Resilience test reports were inspected using Evidence mode: all selected assertions passed in those saved reports (modified 2026-12-04 around 08:39 UTC). They were not rerun and did not inject live faults.
- Full-stack startup was attempted after the user freed RAM and stopped the conflicting events-app container. Initial free Windows RAM was about 5.09 GiB. Three MySQL containers, Axon and Prometheus started sequentially; Grafana admission then failed at 2.49 GiB versus the unchanged 2.5 GiB requirement. Rollback completed. No Spring JVM was launched and no live failure was injected. The original Prometheus and Grafana were subsequently started alone for the focused checks above and remain available.
- Therefore seven UP targets, populated application panels, metric-based load-balancing deltas, fresh four-service traces, and live outage/recovery remain UNVERIFIED in this change. They must be measured in a successful simultaneous session; do not present query validity or saved test results as substitutes. Free more host RAM or use a machine with more headroom, then run the normal launcher. Memory guards were not weakened.
- Changes for this evaluation step only: monitoring/professor/dashboards/evaluation.json (new); scripts/Configure-ProfessorMonitoring.ps1 (credential-free verification, optional explicit authenticated check, read-only Distribution mode); scripts/Start-ProfessorDemo.ps1 (restore monitoring verification); PROFESSOR-DEMO.md. Other untracked professor-demo files predate this step. No business logic, data, credentials, outage restoration code, existing dashboards or datasource settings changed. No commits, pushes, container replacements, SonarQube or Nexus startup.
User confirmed the new evaluation dashboard and sections A–F open successfully using the existing Grafana login. This confirms authenticated UI access; populated application charts remain pending the full-stack session.

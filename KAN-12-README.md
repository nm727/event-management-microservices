# KAN-12 — OpenFeign communication and resilience

## API

All paths also work through Gateway on port 8080.

| Method | Path | Result |
| --- | --- | --- |
| POST | /api/events/{eventId}/participants/{participantId} | Validate remotely, persist the participant ID, return assigned IDs |
| POST | /api/events/{eventId}/logistics/{logisticsId} | Validate remotely, persist the logistics ID, return assigned IDs |
| GET | /api/events/{eventId}/assignments | Read stored IDs without requiring dependent services |
| GET | /api/events/{eventId}/summary | Fetch current remote details and calculate reservedCost |

Assignment success returns 200. Repeating an assignment revalidates the ID and stores no duplicate.

The summary calculates **reserved logistics only**, matching the existing monolith's cost rule:
`sum(prixUnit * quantite)` for items with `reserve=true`.
Example: 120.50 × 2 = **241.00**. Unreserved items contribute zero.
Arithmetic uses BigDecimal throughout. The summary is calculated on demand; it does not overwrite
the legacy float `cout` field returned by existing CRUD endpoints. Use `summary.reservedCost`
for the current remote cost.

| Condition | HTTP status |
| --- | --- |
| Event does not exist | 404 |
| Non-positive assigned ID or upstream ID lookup returns 404 | 400 |
| Local per-dependency rate limit exceeded | 429 |
| Invalid JSON, mismatched ID, or incomplete/invalid logistics data | 502 |
| Remote timeout, connection failure, upstream 5xx after retries, or open circuit | 503 |

A failed remote validation stores no new link. A failed summary returns an error, never a fake
zero cost or partial success. A later deletion in another service can invalidate a stored reference;
reading that summary reports the missing ID. There is no distributed transaction across databases.

## Architecture for the oral evaluation

- OpenFeign clients use the names `participant-service` and `logistics-service`, with no hardcoded
  service addresses. Eureka and Spring Cloud LoadBalancer resolve them.
- Event owns the `event_participants` and `event_logistics` collection tables in **event_db**.
  They contain only the local event ID and a remote ID. There are no remote JPA entities,
  cross-database joins, or cross-database foreign keys.
- EventLinkStore performs short local transactions. Remote HTTP calls occur outside those
  transactions. A local event-row lock and unique pair constraints protect concurrent assignments.
- Deleting an Event removes its local links and never deletes remote participants or logistics.
- Existing Event CRUD JSON remains unchanged; assignment collections are not exposed by JPA serialization.
- RemoteLookupService applies Resilience4j programmatically. The explicit nesting is
  **RateLimiter → CircuitBreaker → Retry → Feign GET**, with fallback/error translation outside.
  Thus one logical lookup consumes one rate permit and contributes one circuit outcome.
  Only the inner GET is retried. No annotation/self-invocation ordering assumptions are needed.
- Participant and Logistics have separate resilience instances. Missing IDs and other upstream
  4xx responses do not count as circuit failures. Malformed successful responses do count as failures.
- Fallback reports unavailability instead of inventing a participant or price.
- Java 17, Boot 2.7.18 and Cloud 2021.0.9 are unchanged. The existing Cloud BOM manages OpenFeign,
  LoadBalancer and Resilience4j versions. Do not independently pin resilience4j-spring-boot2:
  that can mix incompatible Resilience4j module versions.

## Configuration

Defaults are in `event-service/src/main/resources/application.yml`, so Event remains independently
deployable without Config Server. Environment-specific overrides can be supplied by
`config-repo/event-service.yml`; avoid duplicate top-level YAML keys.

| Setting | Default |
| --- | --- |
| Feign connect / read timeout | 1000 / 1500 ms per attempt |
| Retry | 3 total attempts, 500 ms between attempts |
| Retryable failures | Connection/read failures and upstream 5xx; only safe GETs |
| Circuit window / minimum completed lookups | 6 / 4 |
| Circuit failure threshold | 50% |
| Open wait / successful half-open probes | 5 seconds / 2 |
| Rate limit | 5 logical lookups per second **per dependency per Event instance** |
| Rate-limit waiting | None; return 429 immediately |

A summary makes one logical lookup per assigned item, not one permit per Gateway request.
The rate limit does not apply to Event CRUD. A large summary can hit the limit and return 429.
Eureka registration and client caches update asynchronously; startup/restart can temporarily return
503 even when the Eureka server already displays UP. Retry after discovery and the circuit recover.

## Automated verification

From the repository root in PowerShell:

```powershell
.\mvnw.cmd -B -f event-service/pom.xml test
.\mvnw.cmd -B -f participant-service/pom.xml test '-Dspring.cloud.config.enabled=false'
.\mvnw.cmd -B -f logistics-service/pom.xml test '-Dspring.cloud.config.enabled=false'
```

Event has 16 tests: 3 original CRUD tests, 10 HTTP integration tests and 3 resilience-settings tests. The HTTP tests use
real HTTP/JSON through Feign and Spring Cloud LoadBalancer with controlled local HTTP servers;
Eureka is replaced by SimpleDiscoveryClient in this test only. They use H2 for local storage.
The HTTP suite does not mock Feign clients. Its fast retry and generous rate-limit overrides isolate business scenarios; they do not verify production settings.

Coverage includes ID-only persistence, repeated assignments, cost changes, unreserved items,
missing events/IDs, transient retry success, circuit opening and timed recovery, rate rejection,
malformed/mismatched responses, bounded slow-response timeouts, failed-cost behavior,
independent dependency circuits, and local-link cleanup on Event deletion.

The separate ResilienceSettingsIntegrationTest uses the real application resilience configuration and mocked Feign transport. It verifies both dependencies use 3 total attempts with 500 ms gaps and 5 logical calls per second, measures actual retry delays, checks 503 fallback, and verifies 429 rejection, dependency isolation and permit refill after one second.

Participant retains 4 tests and Logistics retains 5. Config Server is disabled before bootstrap
in the Event tests so they cannot silently depend on a running external server.

## Live Eureka / Gateway / MySQL demonstration

Prerequisites: Java 17 with JAVA_HOME set, Maven Wrapper, and the three existing MySQL databases
running on ports 3308, 3309 and 3310. The demo uses the services' existing environment/database
configuration. Ports 8761, 8888, 8080, 8081, 8082 and 8083 must be free.

Package each module (this also runs available tests):

```powershell
foreach ($module in @('discovery-server','config-server','event-service','participant-service','logistics-service','api-gateway')) {
    .\mvnw.cmd -B -f "$module/pom.xml" package '-Dspring.cloud.config.enabled=false'
    if ($LASTEXITCODE -ne 0) { throw "Build failed: $module" }
}
.\scripts\Test-KAN12Live.ps1
```

The script starts its own hidden Java processes and checks:

1. All three business services register UP in Eureka.
2. Event loads centralized configuration, and Gateway routes to all three services.
3. Records can be created and assigned through Gateway; duplicate links are prevented.
4. Remote cost is 241.00.
5. Assignments survive an Event JVM restart, proving MySQL persistence.
6. Stopping Logistics produces repeated 503 summaries while Event CRUD/links remain readable.
7. Restarting Logistics restores the correct cost.
8. Stopping and restarting Participant demonstrates the same failure/recovery behavior.

It finally deletes only the API records it created and stops only its own JVMs. It leaves
Docker/MySQL and the original monolith alone. Logs are generated under
`event-service/target/kan12-live-<timestamp>/` and are ignored by Git.
If cleanup cannot reach a service, it prints the precise demo-record URL for later cleanup.

Slow responses, malformed data, missing-route/ID 404s and database-like upstream 500s are covered
by controlled HTTP tests. Those tests do **not** claim to physically stop a MySQL container or
reconfigure a real remote route. The live demo physically stops and restarts service JVMs.

## Verified on 2026-11-29

- Event package: 16 tests passed (3 existing + 10 HTTP + 3 settings), zero failures/errors.
- Participant: 4 tests passed. Logistics: 5 tests passed. Total: 25 passing tests.
- Full live demo rerun passed with the teacher settings (3 total attempts, 500 ms gaps, 5 logical calls/second per dependency), real Eureka, Config Server, Gateway and all three MySQL databases.
- Cost 241.00, duplicate protection and persistence across Event restart verified.
- Actual Logistics and Participant JVM outages returned 503; both recovered to cost 241.00.
- Demo records and owned JVMs were cleaned up; no commits were created.

## Source and commit scope

The old ZIP installer is not required: implementation files are already in the working tree.
The optional dependency script now follows BOM-managed versions.

Review the Event changes, this README and the demo script before committing. Keep the unrelated
`event-module.zip`, secrets and generated files out of the commit. Use the Jira ID, for example:

`KAN-12 feat: add Feign assignments, remote costs and resilience`

References: [OpenFeign 3.1.9](https://docs.spring.io/spring-cloud-openfeign/docs/3.1.9/reference/html/)
and [Resilience4j Spring Boot configuration](https://resilience4j.readme.io/docs/getting-started-3).
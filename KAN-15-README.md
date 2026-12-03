# KAN-15 ? Final integration and evaluation

KAN-15 packages the existing architecture for evaluation. See [KAN-12](KAN-12-README.md), [KAN-13](KAN-13-README.md) and [KAN-14](KAN-14-README.md) for implementation details. Java 17, Boot 2.7.18, Cloud 2021.0.9 and all REST contracts are preserved.

## Requirement map

| Teacher requirement | Implementation and evidence |
| --- | --- |
| Config, Eureka, Gateway | Existing infrastructure modules; final runner checks configuration, registration and Gateway routes |
| Independent databases | Three existing MySQL containers; Event projection SQL check and Logistics-only database outage |
| Feign/discovery and cost | Named clients, ID assignments, reserved cost 241.00 in the shared live scenario |
| Retry / limiter / circuit / fallback | Unchanged KAN-12 configuration: 3 attempts, 500 ms, 5 logical calls/second per dependency; ResilienceSettingsIntegrationTest and EventAssignmentIntegrationTest |
| CQRS/Axon | Existing cqrs package, Docker Axon Server, command/query/history and SQL projection check |
| Monitoring and tracing | Existing monitoring provisioning; seven targets, nine panel queries, correlated four-service Zipkin trace |
| Load balancing | Two Logistics JVMs; actual response-header distribution and survivor routing |
| Swagger | springdoc-openapi-ui 1.8.0 in the three business POMs; API/UI automated and live checks |
| Postman/business scenario | postman/KAN-15.postman_collection.json; optional Newman verification in final runner |
| Tests and Git/Jira evidence | Maven reports and final transcript; existing commits 39a148c (KAN-12), d4cf537 (KAN-13), 9078b93 (KAN-14) |

## Run the final demonstration

Prerequisites: Docker Desktop running, Java 17/JAVA_HOME, Maven Wrapper and the existing database containers. Ports 8761, 8888, 8080?8084, 8024/8124, 9091, 3000 and 9411 must be available or owned by the reusable infrastructure. Keep several GB of RAM free. The original monolith is left alone.

```powershell
docker start event-service-mysql participant-service-mysql logistics-service-mysql
foreach ($module in @('discovery-server','config-server','event-service','participant-service','logistics-service','api-gateway')) {
    .\mvnw.cmd -B -f "$module/pom.xml" package '-Dspring.cloud.config.enabled=false'
    if ($LASTEXITCODE -ne 0) { throw "Build failed: $module" }
}
.\scripts\Test-KAN15Final.ps1
```

The final script invokes Test-KAN14Live.ps1 with two optional hooks; its default KAN-14 behavior is retained. It reuses startup, bounded polling, tracing, metrics, two replicas and cleanup. Additional checks cover all Swagger endpoints, Config property sources, a read-only SQL join proving UUID/numeric projection mapping, Participant shutdown/recovery and actual Logistics MySQL stop/restart. The SQL uses container environment credentials without printing them. The database is restarted in finally, including on failed assertions. No volumes are removed. CQRS deletion leaves remote records readable, then cleanup removes only demo-owned records. Immutable history/tombstones remain.

Logs and saved traces, OpenAPI documents, Prometheus scrapes and Newman reports are under ignored event-service/target/kan15-* paths. A transcript records outage and recovery assertions. If cleanup warns about an API URL, finish that exact record's cleanup after recovery. An interrupted/killed PowerShell process cannot guarantee finally execution; restore with `docker start logistics-service-mysql` if needed.

## Swagger and Postman

Open http://localhost:8081/swagger-ui/index.html (Event), http://localhost:8082/swagger-ui/index.html (Participant), or http://localhost:8083/swagger-ui/index.html (Logistics) while the JVMs run. Each service exposes /v3/api-docs. Swagger uses direct service ports; the existing Gateway API routes are unchanged. [springdoc's Boot 2 documentation](https://springdoc.org/v1/) specifies the compatible 1.8.0 artifact.

Import `postman/KAN-15.postman_collection.json`. Set collection variable gatewayUrl (default http://localhost:8080). Run the **End-to-end scenario** folder with 300 ms request delay: UUID creation, bounded projection polling, remote records, assignments, 241.00 cost, CQRS update/delete, history and remote preservation/cleanup. Resource IDs are captured automatically. Separate folders cover legacy CRUD/filters and validation errors. Do not run destructive requests against manually supplied production IDs. If a run is interrupted, use its captured IDs for cleanup; collection polling stops after 30 retries.

The manual injected-failure request is skipped by default. Set runInjectedFailure=true only with an existing assigned Event and a deliberately active failure; expectedFailureStatus is 503 (outage), 502 (malformed upstream), or 429 (rate rejection). Postman does not itself inject delays, change network configuration or stop containers. These are covered by the controlled tests and final script below.

Optional executable collection verification (Node.js required; dependencies stay under ignored target):

```powershell
npm.cmd install --prefix event-service/target/kan15-tools newman@6.2.1 --no-audit --no-fund
.\scripts\Test-KAN15Final.ps1 -VerifyPostman
```

Do not rerun old live demos as part of every presentation. This integrated scenario reuses their working checks. To retain dashboards while the script runs, start infrastructure beforehand using the merged Compose command from KAN-14; already-running containers are reused. Application JVMs are stopped when the script finishes.

## Failure evidence

| Scenario | Reproducible check | Expected result |
| --- | --- | --- |
| Service shutdown | Final script stops Participant; KAN-14 shared runner also stops one Logistics replica | Summary 503, Event/local links readable; later recovery to 241.00; replica survivor handles traffic |
| Response delayed over 5 seconds | slowUpstreamTimesOutWithBoundedRetries configures a real HTTP server delay of 6000 ms | Three attempts with test-only 1000 ms read timeout; 503 before delayed response, no link stored |
| Malformed/incorrect response | Existing malformedAndInconsistentLogisticsNeverProduceAssignments | Invalid JSON, incomplete data, mismatched ID each return 502; no links |
| Wrong service/network address | incorrectDiscoveryAddressFailsWithoutAssignmentThenRecovers changes the discovered URI to a reserved non-HTTP local port, then restores it | 503 with no link; correct address succeeds afterwards |
| Database outage | Final runner physically stops existing logistics-service-mysql, then restarts it | Summary 503; Participant and Event links still readable; same Logistics data/cost recover |

The HTTP fault suite uses fast retry/rate settings to isolate scenarios; production 3/500 ms/5 settings remain separately verified by ResilienceSettingsIntegrationTest. A reserved non-HTTP endpoint tests incorrect discovery address/transport timeout, not OS firewall or DNS manipulation. Existing missing-ID/upstream-404 tests cover wrong lookup responses. No fake zero-cost fallback is accepted.

Focused tests:

```powershell
.\mvnw.cmd -B -f event-service/pom.xml test '-Dtest=ObservabilityIntegrationTest,EventAssignmentIntegrationTest'
```

## Evaluation evidence and limitations

Capture Eureka's two registrations, Grafana's dashboard, Zipkin's printed trace ID, Swagger and the Postman run summary. Keep final transcript/metrics/trace/report files locally for evaluation; generated evidence is not source to commit. Show `git log --oneline -5` alongside Jira KAN-12 through KAN-15 and attach evidence manually as appropriate. Existing Jira-keyed commits are verified locally; Jira status/attachments have not been changed or claimed verified. No KAN-15 commit or push is made.

Known inherited limits: asynchronous projection/discovery requires polling; failover is not instantaneous; Zipkin storage is in memory; static local Prometheus targets; Grafana visual layout is a manual browser check. Swagger/Postman UI rendering is not a substitute for executable HTTP assertions. This task does not add authentication, production HA, destructive projection rebuild or event-sourced assignment links.

## CQRS list integration correction

The first Newman run exposed HTTP 400 when listing a non-empty CQRS projection through real Axon transport. A typed internal EventMessages.Views envelope now preserves EventView element types through Jackson; EventQueryController still returns the same REST JSON array. Global serializers and stored event history are unchanged. CqrsWorkflowIntegrationTest verifies the message-serializer round trip and list endpoint. This addresses the [Axon/Jackson collection type issue](https://discuss.axoniq.io/t/responsetypes-multipleinstancesof-type-mismatch/5378). The original local query-bus tests did not cross this serialization boundary.

## Verification results

Verified on **2026-12-03**:

- Focused Event verification: 15 tests passed. Final regression: **Event 41 + Participant 5 + Logistics 6 + monolith 30 = 82 tests**, zero failures/errors/skips. All six modules packaged. Only Event was rebuilt/retested after the integration-discovered list correction.
- Five new tests cover three Swagger/API integrations, incorrect discovery address recovery, and typed CQRS list serialization. The existing slow-response test now delays the upstream by six seconds.
- Newman: **42 requests, 44 assertions, zero failures** across business, CRUD and validation folders. The optional manually injected-failure request was not run by Newman; executable fault evidence comes from the tests and live outage checks.
- Final integrated demo passed: `event-service/target/kan15-live-20261203-151842/`; transcript `event-service/target/kan15-final-20261203-151842.log`.
- Seven Prometheus targets UP, nine Grafana queries returned data, and all three Swagger UIs/OpenAPI documents returned successfully.
- Four-service trace: `6c26c9e6f55c482ba49e54afb292011b`. Logistics distribution: seven requests to 8083, five to 8084; after stopping 8084, twelve consecutive successful requests to 8083.
- SQL confirmed aggregate `8ff73982-6735-49e4-8920-91194d844b61` mapped to Event **19**. Participant shutdown produced five 503 summaries while local reads remained available; recovery restored **241.00**.
- Actual Logistics MySQL shutdown produced 503 summaries while Event links and Participant remained readable. Restart restored the existing Logistics record and **241.00**. CQRS deletion preserved both remote records before final cleanup.
- Cleanup completed: all owned JVMs/monitoring containers stopped, all three existing MySQL containers remain running, no database volumes removed. Read-only SQL confirmed zero remaining final-run Event/Participant/Logistics records. History/tombstones are intentionally retained.

The first integration attempt exposed the CQRS list issue documented above; it was fixed and the affected suite/live run passed. There are no unresolved executable verification failures. UI screenshots/layout and attaching evidence to Jira remain manual evaluation preparation. The transcript includes expected caught HTTP 404/503 messages; these are assertions, not failed final checks.

## Exact change scope

Nothing is staged, committed or pushed. There are 12 modified and 3 new files:

- `event-service/pom.xml`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventMessages.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventProjection.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventQueryController.java`
- `event-service/src/test/java/tn/fst/eventservice/cqrs/CqrsWorkflowIntegrationTest.java`
- `event-service/src/test/java/tn/fst/eventservice/EventAssignmentIntegrationTest.java`
- `event-service/src/test/java/tn/fst/eventservice/ObservabilityIntegrationTest.java`
- `KAN-15-README.md`
- `logistics-service/pom.xml`
- `logistics-service/src/test/java/tn/fst/logisticsservice/LogisticsControllerIntegrationTest.java`
- `participant-service/pom.xml`
- `participant-service/src/test/java/tn/fst/participantservice/ParticipantControllerIntegrationTest.java`
- `postman/KAN-15.postman_collection.json`
- `scripts/Test-KAN14Live.ps1`
- `scripts/Test-KAN15Final.ps1`

git diff --check passed. No credentials, generated artifacts or unrelated changes are included. The monolith and KAN-12/KAN-13 demo scripts are unchanged; the branch remains feature/event-microservices.

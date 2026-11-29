# KAN-13 - Event CQRS with Axon

## Architecture and compatibility

Commands travel through `CommandGateway` and Axon Server to `EventAggregate`. Its command handlers validate description and dates, then apply `Created`, `Updated` or `Deleted`. Event-sourcing handlers reconstruct aggregate state from those immutable events. A tracking event processor asynchronously delivers events to `EventProjection`; JPA transactions update MySQL. `QueryGateway` dispatches `ById` and `All` to the projection's `@QueryHandler` methods, returning `EventView` DTOs.

Axon Server stores the event history in Docker volumes. Event Service's existing **event_db** stores the read model (`events`), UUID mapping/checkpoint/tombstones (`event_cqrs_projection`), Axon tracking tokens, and local assignment tables. Participant and Logistics databases remain independent. The event store and read model serve different purposes: history reconstructs command state; MySQL supplies current query state.

The client supplies a UUID `aggregateId`. The projection generates the existing numeric `idEvent` using MySQL and retains the UUID-to-numeric mapping. Use the UUID for CQRS endpoints and the numeric ID for KAN-12 assignments and summaries. Existing Event JSON does not expose the internal mapping. New CQRS events start with legacy `cout=0`; current remote reserved cost remains `summary.reservedCost`.

Existing legacy-created records retain their CRUD behavior. CQRS-created records are readable through legacy APIs and support all KAN-12 assignments/summaries, but legacy PUT/DELETE returns **409** for these records: use CQRS commands so event history and projection cannot diverge. Existing records are not automatically migrated into Axon. CQRS list queries include only CQRS-created records.

## REST API and consistency

All paths work through Gateway on port 8080.

| Method | Path | Result |
| --- | --- | --- |
| POST | /api/events/cqrs/commands | Create using client-supplied aggregateId; 202 receipt |
| PUT | /api/events/cqrs/commands/{UUID} | Update description/dates; 202 receipt |
| DELETE | /api/events/cqrs/commands/{UUID} | Delete; 202 receipt |
| GET | /api/events/cqrs/queries/{UUID} | Current DTO, or 404 if absent/deleted |
| GET | /api/events/cqrs/queries | List current CQRS projections |
| GET | /api/events/cqrs/queries/{UUID}/history | Event sequence, type and timestamp from Axon |

A 202 means the command completed, not that the asynchronous projection is already visible. Poll the query with a bounded timeout. `version` is the last projected aggregate event sequence, starting at 0. Invalid descriptions/dates return 400; conflicting create requests return 409. Transport/timeouts return 503; after a timeout, query before retrying because the command may have succeeded.

```powershell
$id = [guid]::NewGuid().ToString()
$base = 'http://localhost:8080/api/events/cqrs'
$body = @{aggregateId=$id;description='University event';dateDebut='2027-01-15';dateFin='2027-01-16'} | ConvertTo-Json
Invoke-RestMethod "$base/commands" -Method Post -ContentType 'application/json' -Body $body
# Poll until visible, as implemented in the live script:
Invoke-RestMethod "$base/queries/$id"
Invoke-RestMethod "$base/queries/$id/history"
Invoke-RestMethod "$base/commands/$id" -Method Put -ContentType 'application/json' -Body '{"description":"Updated event","dateDebut":"2027-01-15","dateFin":"2027-01-17"}'
Invoke-RestMethod "$base/commands/$id" -Method Delete
# Eventually GET queries/{id} returns 404; history retains Created, Updated, Deleted.
```

## Retry, replay and projection behavior

An identical create retry against the current live aggregate is a no-op; a conflicting create is rejected. Updating to the current state and repeating deletion append no duplicate events. Deleted aggregates retain a tombstone instead of being recreated. This is state-based idempotence, not a general request-ID deduplication service: a delayed update can overwrite a newer state.

Projection checkpoints ignore already-applied sequences, retain the original numeric ID, and prevent replayed creation from resurrecting a deleted event. Unexpected sequence gaps fail processing. Projection errors propagate so the tracking processor retries instead of silently skipping failed events. Projection writes and its checkpoint are transactional. Deletion removes only the local Event and assignment links; remote records remain intact.

Automated tests exercise event re-delivery against preserved checkpoints and deleted tombstones. There is no destructive full read-model rebuild endpoint. **Do not truncate the read model, mapping or token tables.** KAN-12 assignments are not event-sourced; reconstructing those links from Axon alone is not supported.

## Dependencies and infrastructure

Java 17, Spring Boot 2.7.18 and Spring Cloud 2021.0.9 are preserved. Axon BOM 4.9.3 resolves all Framework modules and fixtures to **4.9.2**, with connector-java 2023.2.0. Boot's Reactor BOM is imported before Axon's to preserve Reactor 3.4.34; Spring remains 5.3.31. Guava is managed at 32.0.1-jre because Eureka otherwise selects 19.0, which cannot initialize the gRPC 1.59.1 transport. A dedicated transport regression test covers this conflict. Dependencies are in Maven's regular dependencies section, with versions managed by BOMs.

`docker-compose.axon.yml` pins Axon Server 2024.2.3. Port 8024 is its dashboard/HTTP API; 8124 is gRPC. Both bind to loopback. Named data/events/config volumes persist across restarts. This is a local standalone development configuration, not an authenticated production deployment. Event connects to `${AXON_SERVER:localhost:8124}`. It uses Jackson serialization and one tracking processor thread.

Prerequisites: Docker Desktop, Java 17 with JAVA_HOME set, and the existing three MySQL databases on ports 3308/3309/3310. Do not recreate those databases. Free ports 8761,8888,8080-8083 are required for the managed demo.

```powershell
# Validate infrastructure; the live script starts Axon if it is not already running.
docker compose -f docker-compose.axon.yml config --quiet
foreach ($module in @('discovery-server','config-server','event-service','participant-service','logistics-service','api-gateway')) {
    .\mvnw.cmd -B -f "$module/pom.xml" package '-Dspring.cloud.config.enabled=false'
    if ($LASTEXITCODE -ne 0) { throw "Build failed: $module" }
}
.\scripts\Test-KAN13Live.ps1
```

The script owns its Java processes. If it starts Axon, it also restarts it during the demonstration and stops it afterward, retaining volumes. If Axon is already running, it is reused and its restart is skipped. The script polls projection state, verifies domain history, duplicate create/delete, numeric ID persistence, Feign cost 241.00, update, invalid command, deletion and preservation of remote records. It cleans up its API records; immutable event history and MySQL mapping tombstones intentionally remain. Logs are ignored under `event-service/target/kan13-live-*`.

For the unchanged KAN-12 live regression, keep Axon available for the newly packaged Event application:

```powershell
docker compose -f docker-compose.axon.yml up -d
.\scripts\Test-KAN12Live.ps1
# Stop only Axon if you started it; never delete the shared project's volumes.
docker compose -f docker-compose.axon.yml stop axon-server
```

## Automated verification

```powershell
.\mvnw.cmd -B -f event-service/pom.xml test
.\mvnw.cmd -B -f participant-service/pom.xml test '-Dspring.cloud.config.enabled=false'
.\mvnw.cmd -B -f logistics-service/pom.xml test '-Dspring.cloud.config.enabled=false'
```

Verified on 2026-11-29: Event package **35 tests**, Participant **4**, Logistics **5**; **44 passed, zero failures/errors**. Event includes 16 existing tests, 11 aggregate fixture tests, 6 CQRS workflow tests 1 asynchronous tracking test and 1 gRPC transport compatibility test. Test-only H2 and in-memory event storage isolate tests from Docker/MySQL/Axon Server. The workflow verifies actual CommandGateway/event/projection/QueryGateway behavior, validation, publication, replay idempotence, serialization and KAN-12 compatibility. The tracking test polls the actual asynchronous processor. External transport and persistence require the live demonstration below.

Live KAN-13 verification passed on 2026-11-29 (`event-service/target/kan13-live-20261129-143545/`): real Axon Server Docker, Eureka, Config Server, Gateway and three MySQL databases. Aggregate `bd5d5936-af99-4247-ad08-becd8705fc4b` mapped to numeric Event ID 7. Create, duplicate create, Feign cost 241.00, Axon container/Event JVM restart persistence, update, invalid command HTTP 400 with no event, deletion and repeated deletion all passed. Remote Participant/Logistics remained readable after Event deletion. Demo records and owned processes were cleaned up; volumes/history/tombstones remain. A direct MySQL read confirmed the deleted mapping at sequence 2, the tracking token, and zero remaining KAN13 Event rows.

The first live run exposed the Guava/gRPC startup conflict; the corrected dependency and transport regression test passed before the successful rerun. A PowerShell JSON-array count assertion was also corrected. There are no unresolved KAN-13 live failures.

KAN-12 full live regression with the new build passed on 2026-11-29 (`event-service/target/kan12-live-20261129-143913/`): Eureka registration, centralized configuration, Gateway routing, duplicate assignments, cost 241.00 and MySQL persistence across Event restart. Actual Logistics and Participant JVM outages each returned repeated 503 summaries while Event reads/assignments remained available; restarting each dependency recovered cost 241.00. Demo records/JVMs were cleaned up and the owned Axon container stopped.

## Teacher demonstration map

| Requirement | Show |
| --- | --- |
| Commands, events, models | `cqrs/EventMessages.java`, `EventView.java`, `EventProjectionState.java` |
| Aggregate and business invariants | `EventAggregate.java` and `EventAggregateTest` |
| Command/event publication | POST command, then GET history; Axon dashboard http://localhost:8024 |
| MySQL projection | `EventProjection.java`, `event_db.events` and `event_db.event_cqrs_projection` |
| QueryHandler / QueryGateway | `EventProjection.java`, `EventQueryController.java` |
| Separate REST interfaces | `EventCommandController.java`, `EventQueryController.java` |
| Durable event history and read model | Live script restarts owned Axon and Event, checks same history and numeric ID |
| Compatibility and independent databases | Assign remote IDs to the projected numeric ID; summary 241.00; delete leaves remote records |

Read-only MySQL inspection after a demo can use:

```sql
SELECT aggregate_id, event_id, last_sequence, deleted FROM event_cqrs_projection;
SELECT id_event, description, cqrs_aggregate_id FROM events;
```

Limits: list/history endpoints are unpaginated demonstration APIs; no optimistic version precondition is exposed for stale client updates; legacy rows are not migrated; full destructive projection rebuild and event-sourced assignments are not implemented. Transport exceptions for commands targeting an unknown aggregate are not normalized into a guaranteed 404 across all remote Axon wrappers; query absence is explicitly 404.

## Review and staging scope

KAN-12 was already committed and pushed at `39a148cfe02ad70e8000f7e46b102bc18e9327ad` before this work. No commit, push or Jira changes are made for KAN-13.

Modified files:
- `event-service/pom.xml`
- `event-service/src/main/java/tn/fst/eventservice/entities/Event.java`
- `event-service/src/main/java/tn/fst/eventservice/services/EventService.java`
- `event-service/src/main/resources/application.yml`
- `event-service/src/test/resources/application-test.yml`

New files to stage:
- `docker-compose.axon.yml`
- `KAN-13-README.md`
- `scripts/Test-KAN13Live.ps1`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/CqrsConfiguration.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/CqrsErrors.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventAggregate.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventCommandController.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventMessages.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventProjection.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventProjectionRepository.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventProjectionState.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventQueryController.java`
- `event-service/src/main/java/tn/fst/eventservice/cqrs/EventView.java`
- `event-service/src/test/java/tn/fst/eventservice/CqrsTestConfiguration.java`
- `event-service/src/test/java/tn/fst/eventservice/cqrs/CqrsTransportCompatibilityTest.java`
- `event-service/src/test/java/tn/fst/eventservice/cqrs/EventAggregateTest.java`
- `event-service/src/test/java/tn/fst/eventservice/cqrs/CqrsWorkflowIntegrationTest.java`
- `event-service/src/test/java/tn/fst/eventservice/cqrs/CqrsTrackingIntegrationTest.java`

Final Git review: 5 modified files and 18 new files, all listed above; nothing staged. No credentials, generated files, original-monolith changes or unrelated changes are included. `git diff --check` passed. Stage only these source/configuration/documentation files after review. Generated target files, logs, credentials and unrelated archives are excluded. Suggested eventual commit title: `KAN-13 feat: add Event CQRS with Axon and MySQL projection`.

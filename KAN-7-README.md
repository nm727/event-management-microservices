# KAN-7 — Eureka discovery server and three Eureka clients

## Contents
- `discovery-server/`: standalone Eureka server on http://localhost:8761
- `event-service/`, `participant-service/`, `logistics-service/`: **only the 3 POMs and six configuration files** modified to add Eureka clients. Existing entities/controllers/services are not included or changed.

**Important:** The provided replacement POM and application YAML files are derived from the prior KAN-8, KAN-9 and KAN-10 starter archives. If you have made extra local edits to those files since, compare before overwriting! Keep a backup or use `git diff` to review changes.

## Setup (Windows PowerShell)
1. Keep all four terminals open, one for Eureka and three for services; ensure databases on 3308/3309/3310 are running.
2. From repository root, verify your branch: `git branch --show-current` (expected `feature/event-microservices`).
3. Extract ZIP to repo root. Inspect: `git diff -- event-service/pom.xml participant-service/pom.xml logistics-service/pom.xml`.
4. Run tests in sequence:
   ```powershell
   .\mvnw.cmd -f discovery-server/pom.xml clean test
   .\mvnw.cmd -f event-service/pom.xml clean test
   .\mvnw.cmd -f participant-service/pom.xml clean test
   .\mvnw.cmd -f logistics-service/pom.xml clean test
   ```
5. Launch Eureka **first** (dedicated terminal):
   ```powershell
   .\mvnw.cmd -f discovery-server/pom.xml spring-boot:run
   ```
   Open http://localhost:8761 (empty registry initially is normal).
6. Restart each business service using one separate terminal per app (stop running processes with Ctrl+C if already started; don't run duplicate ports):
   ```powershell
   .\mvnw.cmd -f event-service/pom.xml spring-boot:run
   .\mvnw.cmd -f participant-service/pom.xml spring-boot:run
   .\mvnw.cmd -f logistics-service/pom.xml spring-boot:run
   ```
7. After registration refreshes, open http://localhost:8761 and verify `EVENT-SERVICE`, `PARTICIPANT-SERVICE`, `LOGISTICS-SERVICE` show UP. Allow time for registry propagation.
8. Verify each service directly as before, e.g.
   ```powershell
   Invoke-RestMethod http://localhost:8081/api/events
   Invoke-RestMethod http://localhost:8082/api/participants
   Invoke-RestMethod http://localhost:8083/api/logistics
   ```

### Common issues
- The three business services must be restarted to load new Eureka client dependencies; `mvn test` alone does not register them.
- If Eureka doesn't list a service: inspect its logs for registration errors and check Eureka is listening on 8761.
- Existing tests use H2; their `application-test.yml` files disable Eureka to keep tests independent of discovery infrastructure.
- Eureka only provides **discovery**, not API routing or interservice calls. Gateway and OpenFeign follow in later milestones.
- If all services run locally, `http://localhost:8761/eureka/` is correct. If later containerized, update EUREKA_URL to the reachable Docker hostname; `localhost` inside a container means that container.
- Do not use `docker compose --remove-orphans` against the original team's compose project.

## Git/Jira
Move KAN-7 to Done **only after** three services show UP and the tests pass. Then review `git status` / `git diff`, stage `discovery-server` and the nine changed files, commit with `KAN-7 feat: configure Eureka service discovery`, and push to your branch. Do not stage any ZIP, local environment files, or build outputs.

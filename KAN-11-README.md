# KAN-11 — Config Server + API Gateway (local development)

## What this adds
- `config-server/` Spring Boot 2.7.18 application, port 8888, native filesystem backend (no external Git repo needed).
- `config-repo/` centrally stored **non-secret** properties, with dynamic Gateway routes.
- `api-gateway/` Spring Cloud Gateway, port 8080, routes by Eureka service IDs using `lb://`.
- Three optional `application-cloud.yml` files for the business services (existing `application.yml` left unchanged).
- One repeatable PowerShell script to add `spring-cloud-starter-config` to the root `<dependencies>` of the three existing service POMs (not `<dependencyManagement>`).

## IMPORTANT: merge, do not replace working code
Extract the ZIP into the Git repository root. It adds new files, including a new `config-server` and `api-gateway` folder. It does **not** replace existing Event/Participant/Logistics source code, `application.yml`, or tests.

## 1. Update Config Client dependencies
From `D:\IGL5-G2-EventsProjetcs`:

```powershell
& .\scripts\KAN11-AddConfigClients.ps1
```

Inspect `git diff -- event-service/pom.xml participant-service/pom.xml logistics-service/pom.xml` afterwards. The script only appends the dependency to each project's **root** `<dependencies>`.

## 2. Tests / builds
```powershell
.\mvnw.cmd -f config-server/pom.xml clean package
.\mvnw.cmd -f api-gateway/pom.xml clean package
.\mvnw.cmd -f event-service/pom.xml clean test
.\mvnw.cmd -f participant-service/pom.xml clean test
.\mvnw.cmd -f logistics-service/pom.xml clean test
```

## 3. Start order (separate terminals)
Ensure three MySQL containers are running. Stop any previously running service process before restarting it (avoid port conflicts).

1. Eureka Server (port 8761):
```powershell
.\mvnw.cmd -f discovery-server/pom.xml spring-boot:run
```
2. Config Server (port 8888), **run from repository root**:
```powershell
& .\scripts\Start-ConfigServer.ps1
```
3. Verify remote config **before starting clients**:
```powershell
Invoke-RestMethod 'http://localhost:8888/api-gateway/default' | ConvertTo-Json -Depth 8
Invoke-RestMethod 'http://localhost:8888/event-service/cloud' | ConvertTo-Json -Depth 8
```
Check that `propertySources` are nonempty and include `api-gateway.yml` and `event-service.yml`, respectively.

4. Start business services with the **cloud profile** (three separate terminals):
```powershell
.\mvnw.cmd -f event-service/pom.xml spring-boot:run '-Dspring-boot.run.profiles=cloud'
.\mvnw.cmd -f participant-service/pom.xml spring-boot:run '-Dspring-boot.run.profiles=cloud'
.\mvnw.cmd -f logistics-service/pom.xml spring-boot:run '-Dspring-boot.run.profiles=cloud'
```
5. Start the API Gateway (another terminal):
```powershell
.\mvnw.cmd -f api-gateway/pom.xml spring-boot:run
```

## 4. Verify routing through Gateway
```powershell
Invoke-RestMethod http://localhost:8080/api/events
Invoke-RestMethod http://localhost:8080/api/participants
Invoke-RestMethod http://localhost:8080/api/logistics
Invoke-RestMethod http://localhost:8080/actuator/info
```
All should return data or an empty collection (not 404/502). The gateway must also register as API-GATEWAY on Eureka. The `/actuator/info` response should include `configuration.source = config-server`.

Create a new event through Gateway (requires service running and database healthy):
```powershell
$body = @{description='Gateway demo event';dateDebut='2027-02-10';dateFin='2027-02-11'} | ConvertTo-Json
Invoke-RestMethod -Uri 'http://localhost:8080/api/events' -Method POST -ContentType 'application/json' -Body $body
```

## 5. Evidence for teacher
- Eureka dashboard: API-GATEWAY, EVENT-SERVICE, PARTICIPANT-SERVICE, LOGISTICS-SERVICE registered.
- Config Server endpoint `http://localhost:8888/api-gateway/default` shows central Gateway route definitions.
- The same business endpoint can be called directly on 8081/8082/8083 or through Gateway on 8080.
- Change a route definition in `config-repo/api-gateway.yml`, restart the Gateway (and Config Server if needed), and validate the centralized change; restore it afterwards.

## Notes
- We deliberately avoid copying database credentials into centralized config. All datasource secrets still come from local environment variables or existing local settings.
- Spring Cloud Config data import via `spring.config.import` is supported on Spring Boot 2.7; the cloud profile is only used at runtime, so test profiles can run independently.
- A successful Eureka registration alone does not prove load balancing; a later task will start multiple Event instances.
- All services use a compatibility-era stack (Boot 2.7.18 / Cloud 2021.0.9). Upgrade later if deploying outside the course environment.

## Git/Jira
After tests and gateway verification:
```powershell
git status --short
git add config-server/ api-gateway/ config-repo/ scripts/KAN11-AddConfigClients.ps1 scripts/Start-ConfigServer.ps1 KAN-11-README.md event-service/pom.xml participant-service/pom.xml logistics-service/pom.xml event-service/src/main/resources/application-cloud.yml participant-service/src/main/resources/application-cloud.yml logistics-service/src/main/resources/application-cloud.yml
git diff --cached --stat
git commit -m 'KAN-11 feat: centralize config and route services via gateway'
git push
```
Move Jira KAN-11 to Done only after successful validation.

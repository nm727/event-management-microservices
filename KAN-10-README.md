# KAN-10 — Standalone Logistics Service

This starter is for your individual `feature/event-microservices` branch and does not change the old monolith or the Event/Participant services.

## Structure
- `logistics-service/`: Spring Boot 2.7.18 / Java 17, REST + JPA + validation + tests
- `docker-compose.logistics.yml`: independent MySQL 8 database on host port 3310

This service preserves the original Logistics JSON fields: `idLog`, `description`, `reserve`, `prixUnit`, and `quantite`. The Java `prixUnit` type uses `BigDecimal` to avoid floating-point rounding when prices are calculated. The HTTP JSON format remains numeric.

## Local commands (from repository root)

```powershell
.\mvnw.cmd -f logistics-service/pom.xml clean test
docker compose -f docker-compose.logistics.yml up -d
docker compose -f docker-compose.logistics.yml ps
.\mvnw.cmd -f logistics-service/pom.xml spring-boot:run
```

Docker status must be healthy before starting the application; `docker compose ... ps` may show `health: starting` briefly.

The application listens on `http://localhost:8083`.

## CRUD example (PowerShell)

```powershell
$body = @{ description = 'Projecteur'; reserve = $true; prixUnit = 120.50; quantite = 2 } | ConvertTo-Json
$item = Invoke-RestMethod -Uri 'http://localhost:8083/api/logistics' -Method POST -ContentType 'application/json' -Body $body
$item
Invoke-RestMethod -Uri "http://localhost:8083/api/logistics/$($item.idLog)" -Method GET
$changed = @{ description = 'Projecteur HD'; reserve = $false; prixUnit = 130; quantite = 3 } | ConvertTo-Json
Invoke-RestMethod -Uri "http://localhost:8083/api/logistics/$($item.idLog)" -Method PUT -ContentType 'application/json' -Body $changed
Invoke-RestMethod -Uri 'http://localhost:8083/api/logistics?reserve=false' -Method GET
Invoke-RestMethod -Uri "http://localhost:8083/api/logistics/$($item.idLog)" -Method DELETE
try { Invoke-WebRequest -Uri "http://localhost:8083/api/logistics/$($item.idLog)" -Method GET -UseBasicParsing } catch { $_.Exception.Response.StatusCode.value__ }
```

Last request should return 404.

## Tests
Five integration tests using H2: full CRUD + reserved filter, blank description, negative price, negative quantity, and missing reservation flag.

## Notes
- This is a standalone service, not yet registered in Eureka or connected to other services. No cross-service JPA associations.
- H2 is used only for automated tests; MySQL is used in local development.
- The local default passwords are development-only. For any shared deployment, replace them using environment variables; do not commit secrets.
- `ddl-auto: update` is for development only.
- Review staged files before committing and do not commit generated `target/` or other local files.

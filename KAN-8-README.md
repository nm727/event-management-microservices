# KAN-8 — Independent Event Service (first working milestone)

This is a **drop-in set of NEW files** to extract into the root of `D:\IGL5-G2-EventsProjetcs` on your `feature/event-microservices` branch. It does not replace the original application or change teammates' source files.

## Why it starts with CRUD
The original `Event` entity has direct JPA relationships to `Participant` and `Logistics`. Those are deliberately **not** copied here. The first milestone validates isolated persistence and Event CRUD. Participant/Logistics calls, Event statistics, cost calculations, Eureka, Gateway, Axon, and resiliency are **not implemented yet**.

## Steps (PowerShell)

```powershell
cd D:\IGL5-G2-EventsProjetcs
git branch --show-current
# Extract ZIP into this folder (merge the event-service directory you previously created).
.\mvnw.cmd -f event-service/pom.xml clean test
# Start independent Event MySQL database (uses port 3308, not the existing 3307).
docker compose -f docker-compose.event.yml up -d
# In a new terminal, from the same repository root:
.\mvnw.cmd -f event-service/pom.xml spring-boot:run
```

In another PowerShell window:
```powershell
$body = @{ description='Hackathon FST'; dateDebut='2027-01-15'; dateFin='2027-01-16' } | ConvertTo-Json
$created = Invoke-RestMethod -Method Post -Uri http://localhost:8081/api/events -ContentType 'application/json' -Body $body
$created | ConvertTo-Json
Invoke-RestMethod -Uri "http://localhost:8081/api/events/$($created.idEvent)"
Invoke-RestMethod -Uri http://localhost:8081/api/events
# Optional cleanup:
# Invoke-RestMethod -Method Delete -Uri "http://localhost:8081/api/events/$($created.idEvent)"
```

Expected: POST returns HTTP 201 and JSON with `idEvent`, `description`, `dateDebut`, `dateFin`, `cout` (initially zero). GET returns the same event. Test suite uses H2 and requires no MySQL.

### Port isolation
- Existing team app: host port **9090** and existing MySQL host port **3307**.
- Independent Event Service: **8081** and independent MySQL **3308**.

### Security / portability
The compose file has **development-only default passwords**. Override `EVENT_DB_PASSWORD` and `EVENT_DB_ROOT_PASSWORD` in your terminal or an ignored `.env` file for shared environments. Do not commit credentials. `ddl-auto: update` is suitable for this exercise baseline only; later use Flyway migrations.

### Git/Jira milestone
Only after tests and CRUD pass:
```powershell
git add event-service docker-compose.event.yml KAN-8-README.md
git commit -m "KAN-8 feat: extract independent Event CRUD service"
git push
```

`event-module.zip` stays untracked; do not add it. Mark KAN-8 Done when the standalone app, DB and CRUD are verified.

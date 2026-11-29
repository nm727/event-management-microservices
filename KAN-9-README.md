# KAN-9 — Independent Participant Microservice

Designed to be extracted into the **root of** `D:\IGL5-G2-EventsProjetcs`, alongside `event-service/`.
Does not modify legacy `src/`, `pom.xml`, or existing Docker Compose files.

## Contents
- `participant-service/` — Spring Boot 2.7.18 / Java 17, Maven module
- `docker-compose.participant.yml` — separate MySQL 8 database on **3309**
- Participant CRUD endpoints on **8082**, including optional `tache` filtering
- JPA entity without Event relationships, validation and H2 integration tests

## 1. Run tests

```powershell
cd D:\IGL5-G2-EventsProjetcs
.\mvnw.cmd -f participant-service/pom.xml clean test
```

## 2. Start the independent MySQL database

```powershell
docker compose -f docker-compose.participant.yml up -d
docker compose -f docker-compose.participant.yml ps
```

The Compose file uses an explicit project name to keep it separate from the original app and Event DB. Do not run `--remove-orphans` on the legacy project.

## 3. Start the application in another terminal

```powershell
cd D:\IGL5-G2-EventsProjetcs
.\mvnw.cmd -f participant-service/pom.xml spring-boot:run
```

The local development defaults in `application.yml` match the Compose defaults. If you set `PARTICIPANT_DB_PASSWORD` for Docker, set it in the application terminal as well. Never commit real credentials.

## 4. Test the API

```powershell
$body = @{ nom = 'Tounsi'; prenom = 'Ahmed'; tache = 'ORGANISATEUR' } | ConvertTo-Json
$participant = Invoke-RestMethod -Uri 'http://localhost:8082/api/participants' -Method POST -ContentType 'application/json' -Body $body
$participant
Invoke-RestMethod -Uri "http://localhost:8082/api/participants/$($participant.idPart)"
Invoke-RestMethod -Uri 'http://localhost:8082/api/participants?tache=ORGANISATEUR'
$update = @{ nom = 'Tounsi'; prenom = 'Amine'; tache = 'ANIMATEUR' } | ConvertTo-Json
Invoke-RestMethod -Uri "http://localhost:8082/api/participants/$($participant.idPart)" -Method PUT -ContentType 'application/json' -Body $update
Invoke-RestMethod -Uri "http://localhost:8082/api/participants/$($participant.idPart)" -Method DELETE
try { Invoke-WebRequest -UseBasicParsing -Uri "http://localhost:8082/api/participants/$($participant.idPart)" } catch { $_.Exception.Response.StatusCode.value__ }
```

Expected final GET: **404**.

## 5. Commit once verified

```powershell
git status --short
git add participant-service/ docker-compose.participant.yml KAN-9-README.md
git diff --cached --stat
git commit -m 'KAN-9 feat: extract independent Participant CRUD microservice'
git push
```

Note: the old Event and Participant relationship will later become a REST/Feign communication mechanism; this starter does **not** yet link participants to events. Local development defaults are for demonstration only, not production security settings.

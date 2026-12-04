# KAN-16 - Angular Event workspace

## Reuse and scope

The targeted local-history search initially found no Angular project. A remote branch inspection found the Angular **20.3** standalone application on `origin/feature/feedback` at `4c1c5b5` (frontend commits `12d99d7`, `373c144`). Its CLI/Vitest setup, TypeScript configuration, bootstrap, application shell class, runtime API configuration and typed-service patterns were reused. Its statistics/feedback pages called monolith endpoints unavailable in this branch, so those screens and contracts were adapted rather than importing unrelated backend functionality. The other inspected frontend, on `feature/ds-microservices-logistics`, uses Angular 22 and was not selected.

No branch was merged or switched. No backend, monolith, Java, Boot, Cloud, Axon or Resilience4j code/version was changed. The existing KAN-15 backend build is used.

Angular remains on 20.3; the lock resolves exact versions. Node **22.14.0** is the tested runtime. jsdom was adjusted to **26.1.0** and Node typings to version 22 because the inherited jsdom 30 test environment used APIs unavailable in Node 22.14. Playwright was added only for browser verification. Non-breaking npm audit fixes were applied; no forced major upgrade was performed.

## Installation and startup

From the repository root:

```powershell
npm.cmd ci --prefix frontend
npm.cmd start --prefix frontend
```

Open **http://127.0.0.1:4200**. The backend must already be running: Config Server (8888), Eureka (8761), Gateway (8080), Event (8081), Participant (8082), Logistics (8083), Axon Server (8124/8024) and the existing three MySQL containers. Monitoring containers are optional for frontend use.

For a managed local presentation with free application ports, the helper starts the existing packaged services and Angular, then waits for Enter before stopping its own processes:

```powershell
# Start only the existing databases. Never delete or recreate their volumes.
docker start event-service-mysql participant-service-mysql logistics-service-mysql
.\scripts\Test-KAN16Frontend.ps1 -Interactive
```

Prerequisites: Java 17/JAVA_HOME, Docker Desktop and the six existing packaged JARs. If a JAR is absent, package that module with `mvnw.cmd -B -f <module>/pom.xml package -Dspring.cloud.config.enabled=false`. There is no reason to rerun the previous KAN-12 through KAN-15 demonstrations for frontend-only edits. Keep several GB of memory available; the helper starts JVMs sequentially with 192 MB heaps and runs one browser worker.

The helper reuses the existing local JVM/discovery/configuration conventions, adds no backend configuration, and starts only Axon infrastructure if missing. It leaves MySQL running and retains volumes/history. Interactive records are user-owned and are not automatically deleted.

## API configuration and CORS

`public/runtime-config.json` supplies `apiBaseUrl: "/api"` through the existing `API_BASE_URL` injection token. All Angular services use this token; no component calls direct service ports.

The development proxy forwards **/api/** from port 4200 to **http://127.0.0.1:8080**. The browser sees one origin, so no permissive backend CORS configuration is required. The dev server binds only to loopback.

`nginx.conf` is a production same-origin reverse-proxy example: serve the built browser files, preserve SPA routes, and route /api/ to Gateway. Adjust its upstream to the actual Gateway hostname in your deployment. This example was not deployed or verified as production infrastructure. Do not point runtime configuration at individual microservices.

## Screens and behavior

- **Events:** searchable register, descriptions/dates/stored costs, creation with CQRS (default) or legacy workflow, validated edits and confirmed deletion.
- **Participants:** name, surname and role; create/edit/delete.
- **Logistics:** reservation status, price and quantity; create/edit/delete.
- **Event details:** persisted assignment IDs, remote participant/logistics details, assignment selectors, current remote reservedCost, explicit loading/error states and CQRS event history.
- Responsive navigation, forms, tables, empty states, focus styles, success/error feedback and delete confirmation.

Workflow classification reads Event rows followed by the CQRS projection mapping. Mutations resolve this mapping again immediately before choosing an endpoint. CQRS-managed records use command endpoints; legacy records use their existing CRUD endpoints. If classification fails, writes fail closed. The backend's existing 409 guard remains a final protection.

CQRS commands are followed by query polling every 750 ms, bounded at 30 seconds. Individual HTTP requests are bounded at 15 seconds. A create command uses one UUID; an ambiguous failure retains that UUID in the current screen and provides **Check creation status**, preventing a second automatic creation. Do not navigate away or refresh the browser while creation is unconfirmed; pending state is currently held in component memory. Command writes are never automatically retried.

Event updates poll the requested description/dates rather than assuming every command increments the version (unchanged commands can be no-ops). Deletion waits for query absence. Legacy cout is labelled **Stored cost**; only the summary's **reservedCost** is shown as live cost. Failed summaries clear the displayed live value instead of presenting stale or invented zero cost. Stored links remain visible during dependency failures.

HTTP 400, 404, 409, 429, 502, 503 and network errors have distinct guidance. Assignments are ID-only and remotely validated by the existing backend. Deleting a participant/logistics record can invalidate existing references; the confirmation explains this and the summary reports the error.

## Professor demonstration

1. Create a Participant with a role.
2. Create a reserved Logistics item at **120.50**, quantity **2**.
3. Create a CQRS Event; wait for projection confirmation and note its CQRS badge.
4. Open the event, assign the two records and show **241.00** live reserved cost.
5. View history, edit the event and show its Updated event.
6. Change the Logistics price and refresh the event summary to show a remote recalculation.
7. Demonstrate a legacy Event separately; explain the different write endpoints.
8. Delete the CQRS Event and show that the remote records still exist.
9. Resize to a mobile viewport. Optionally stop a dependent service manually to show unavailable cost and retained assignment IDs, then restore it.

## Verification commands

```powershell
npm.cmd test --prefix frontend
npm.cmd run build --prefix frontend
# Install the browser once:
node frontend/node_modules/playwright/cli.js install chromium
# Managed, focused browser test against real Gateway/Axon/MySQL:
.\scripts\Test-KAN16Frontend.ps1
```

The browser test creates only its own uniquely named records, checks CQRS and legacy endpoints, CRUD, assignments, cost updates, history, remote preservation and mobile overflow, then cleans up its records in finally. The runner stops only owned JVMs and Axon starts. Logs, screenshots, traces and reports are ignored under target/kan16-*.

## Results and limitations

Verified on **2026-12-04**, with Angular **20.3.34**, Node **22.14.0** and Vitest **3.2.7**:

- **24 unit/component tests passed**, zero failures (17 API tests + 7 component tests). Includes safe CQRS/legacy routing, bounded polling, error messages, dependency-unavailable cost display, validation and rejected/ambiguous command handling. Log: `target/kan16-final-tests.log`.
- **Production build passed**: 366.63 kB initial raw bundle, 97.79 kB estimated transfer; within configured budgets. Output: `frontend/dist/events-management-frontend/browser/`. Log: `target/kan16-final-build.log`.
- **Real Chromium integration passed**, 1 workflow, 16.2 seconds (38.7 seconds including web-server setup), using actual Gateway, Config Server, Eureka, Axon and three MySQL databases. Run: `target/kan16-live-20261204-083618/`; report: `target/kan16-browser-results.json`.
- Browser verification covered Participant/Logistics create/edit/delete, CQRS create/update/delete/history and projection polling, legacy create/update/delete, Feign assignments, reserved cost **241.00**, remote price change to **300.50**, and remote-record preservation after Event deletion. Captured requests confirmed no legacy PUT/DELETE for the CQRS Event. No browser page errors were reported.
- Desktop (1440 px) and mobile (390 px) screenshots were inspected; mobile document overflow assertion passed. Local evidence: `target/kan16-desktop.png`, `target/kan16-mobile.png`.
- The first browser run exposed an exact-label test selector mismatch on the Role dropdown. The selector was corrected to its accessible combobox name, action timeouts were bounded, and cleanup received an independent request context. Its one leftover owned participant was verified by exact test name and removed. The successful run cleaned its API records and owned JVMs/Axon; MySQL volumes and unrelated records were preserved. Axon history/tombstones intentionally remain.

No old KAN-12 through KAN-15 demonstration was rerun. Frontend outage rendering is covered by controlled HTTP/component tests; no additional physical dependency-outage browser run is claimed. Angular 20's inherited unit-test builder emits an experimental-builder notice; the final test and build commands exited successfully.

The local UI has no authentication, matching the backend. Lists are unpaginated because current APIs are unpaginated. There is no unassign endpoint, so the UI does not invent one. Projection/history reconstruction limitations remain as documented in KAN-13. No production deployment, authentication or browser matrix beyond Chromium is claimed.

The inherited Angular 20/Vitest 3 development toolchain still has npm audit findings that require broader major upgrades to fully resolve. `npm audit --omit=dev` reported **zero production dependency vulnerabilities** during implementation. The dev server is loopback-only and tests run once without exposing a Vitest UI. This is a local evaluation frontend, not a declaration of production security readiness. A coordinated Angular/toolchain upgrade should be separate from the backend-preserving integration task.

No commits, pushes or Jira changes are made.

## Exact staging scope

All changes are new files; no tracked backend or monolith files were modified. Nothing is staged.

```text
KAN-16-README.md
frontend/.editorconfig
frontend/.gitignore
frontend/angular.json
frontend/e2e/gateway.spec.ts
frontend/nginx.conf
frontend/package-lock.json
frontend/package.json
frontend/playwright.config.ts
frontend/proxy.conf.json
frontend/public/runtime-config.json
frontend/src/app/app.config.ts
frontend/src/app/app.html
frontend/src/app/app.routes.ts
frontend/src/app/app.scss
frontend/src/app/app.ts
frontend/src/app/core/api-base-url.ts
frontend/src/app/core/api-error.ts
frontend/src/app/core/events-api.service.ts
frontend/src/app/core/gateway-api.spec.ts
frontend/src/app/core/logistics-api.service.ts
frontend/src/app/core/models.ts
frontend/src/app/core/participant-api.service.ts
frontend/src/app/core/ui-state.ts
frontend/src/app/features/event-detail.component.ts
frontend/src/app/features/event-detail.html
frontend/src/app/features/events-list.component.ts
frontend/src/app/features/events-list.html
frontend/src/app/features/resources.component.ts
frontend/src/app/features/resources.html
frontend/src/app/features/workspace.spec.ts
frontend/src/index.html
frontend/src/main.ts
frontend/src/styles.scss
frontend/tsconfig.app.json
frontend/tsconfig.json
frontend/tsconfig.spec.json
scripts/Test-KAN16Frontend.ps1
```

Stage only the files listed above after review. node_modules, dist, .angular, logs, screenshots and reports are ignored. No credentials or generated artifacts belong in this commit. Suggested later commit title: KAN-16 feat: add Angular microservices workspace.

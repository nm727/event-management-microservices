# KAN-17 - SonarQube quality analysis

## Scope and current result

Four separate Sonar projects: `igl5-g2-event-service`, `igl5-g2-participant-service`, `igl5-g2-logistics-service`, `igl5-g2-frontend`. Analysis runs from this branch; no commercial branch-analysis feature is assumed. These keys use each project's default Sonar branch. Other branches should not publish to these keys.

**No real Sonar analysis has completed in this session. All four Quality Gates and server metrics are UNKNOWN.** Prepare stopped before starting Sonar because `SONAR_TOKEN` was absent. Do not present local test coverage as a Sonar metric or claim a passing gate.

The existing container `sonarqube` is reused, never recreated. Inspection found it stopped, port 9000 mapped, image label 24.04, and existing data/extensions/logs/temp volumes. No service stack, Nexus, container, volume or Docker setting was changed.

## Commands and private authentication

```powershell
.\scripts\Test-KAN17Sonar.ps1 -Mode Preflight
```

Preflight starts no services. Requires Docker already available; inspects only the existing Sonar container with a 15-second deadline. Conservative minimum free **host** RAM: **4 GB if stopped**, **2.5 GB if already running**. These checks do not guarantee sufficient Docker VM memory.

Install locked frontend dependencies beforehand, from its directory:

```powershell
Push-Location frontend
npm.cmd ci
Pop-Location
```

Use Java 17/JAVA_HOME and the existing Maven wrapper. If Sonar is stopped and you need to create a token, first pass Preflight, then manually start only `docker start sonarqube`, open http://localhost:9000, and use your existing account to generate a user analysis token with Analyze/Create Projects permissions for the four keys. Do not reset accounts or use default credentials. If you started it manually, you own stopping it afterward; Prepare leaves already-running containers alone.

Enter the token in a private terminal prompt, not in chat, a committed file or a command argument:

```powershell
$credential = Get-Credential -UserName token -Message 'Enter your Sonar token in the password field'
$env:SONAR_TOKEN = $credential.GetNetworkCredential().Password
try {
    .\scripts\Test-KAN17Sonar.ps1 -Mode Prepare
} finally {
    Remove-Item Env:SONAR_TOKEN -ErrorAction SilentlyContinue
    $credential = $null
}
```

Prepare validates prerequisites before starting anything. It runs Event, Participant, Logistics and Angular **sequentially**. Each Java module runs its tests with opt-in `-Psonar-coverage verify`, producing `target/site/jacoco/jacoco.xml`; normal builds are unchanged. Angular uses `npm run test:coverage`, generating `coverage/lcov.info`. The normalizer validates and maps Angular 20 temporary test-output paths to real source paths; it never changes coverage counts.

The existing Maven wrapper also invokes the pinned Sonar Maven scanner for Angular through its analysis-only `sonar-pom.xml`; no second scanner installation or application architecture change is needed. Token is passed through the environment. Scanner uses a separately auto-provisioned runtime selected by SonarQube; Maven and business-service builds remain on Java 17.

Conservative limits: Maven 384 MB heap, one test JVM at 384 MB, scanner 512 MB, Node/JS analyzer 768 MB, one Angular build worker and one Vitest worker. Before each module at least 2 GB must remain; an active child step is aborted below 0.5 GB. Bounds: Sonar readiness 240 seconds, Java verification 1200 seconds, Angular coverage/scanning 900 seconds each, compute-engine wait 300 seconds. These are limits, not promised runtimes.

On failure or timeout, only owned child process trees are terminated. If Prepare started Sonar, it stops that same container in finally; if already running it is left running. No volumes are removed. Abruptly killing the parent PowerShell process or a host crash cannot guarantee finally cleanup.

## Presentation without heavy processes

```powershell
.\scripts\Test-KAN17Sonar.ps1 -Mode Present
```

Present reads saved JSON under ignored `target/kan17-sonar/`. It starts **no Docker, Maven, Node, Sonar or application service**. It makes only a bounded HTTP readiness check and prints a dashboard link if already UP; it does not launch a browser automatically.

A successful Prepare saves per-project analysis/task IDs, retrieval timestamps, actual gate status and conditions, plus ncloc, bugs, vulnerabilities, code smells, coverage, duplication and security hotspots returned by Sonar's APIs. Gate status is fetched using the completed **analysis ID**, not inferred from scanner exit success. Metrics are the project's values at retrieval time. Avoid concurrent submissions to the same keys.

`latest-success.json` means all four analyses completed, **not** that their gates passed. ERROR/NONE/OK statuses are preserved. `latest-attempt.json` and timestamped run folders retain incomplete attempts and any available partial results. Present explicitly distinguishes saved evidence and newer failed attempts. Keep the local target evidence until after evaluation; a repository-root clean can remove it.

For the professor: show saved timestamp/commit, all four gates and conditions, then the metrics. Open a printed dashboard link only if already running. Never start an analysis during the presentation on this RAM-constrained host.

## Focused verification on 2026-12-04

| Check | Actual result |
| --- | --- |
| Initial free RAM | About 2.54 GB; below stopped-container startup minimum |
| Later preflight | 4.06 GB, container stopped, port mapping valid; safe resource check |
| Prepare | At 4.49 GB, blocked by missing SONAR_TOKEN before any container/build start |
| Present | Offline saved blocked attempt displayed; no heavy service launched |
| Angular coverage | 24 tests passed; 87.1% lines/statements, 58% branches, 58.53% functions across 9 reported source files |
| LCOV normalization | All 9 paths validated against real frontend source files |
| Participant JaCoCo | 5 tests passed; XML report generated, 52/54 lines covered (96.30%), 1/2 branches covered |
| XML/script checks | Four analysis/build XML files parsed; PowerShell parsed; git diff --check passed |
| Sonar metrics / gates | Not available for any of the four projects; authentication blocker |

Evidence: `target/kan17-angular-coverage.log`, `target/kan17-participant-coverage.log`, `target/kan17-sonar/20261204-090837/results.json`. Sonar remained stopped; its start timestamp was unchanged. The first Angular attempt rejected a reporter CLI flag; moving it into the named configuration corrected it before the passing run.

Event/Logistics coverage profiles share the verified configuration but their suites were not rerun during this focused check. Prepare will run them before submission. No old end-to-end demonstrations were repeated. Angular's percentage covers files instrumented by its tests, not every frontend file; Sonar can report a lower whole-project percentage.

## Limitations and follow-up

- Supply a private Sonar token, pass Preflight, and run Prepare to obtain actual analysis and gate results. Authentication, analyzer/runtime compatibility with the installed server, all four submissions and gate retrieval still require this live run.
- Existing server quality profiles and gates are preserved; no thresholds are relaxed and no passing result is fabricated. New-code gates may have insufficient baseline data on first analysis.
- Host memory fluctuates; Docker VM capacity is not changed or inferred. No forced startup bypass is provided.
- Existing Angular/Vitest development-tool audit debt remains. After adding matching coverage-v8 3.2.7, npm reported 17 findings (14 moderate, 1 high, 2 critical); no unrelated major upgrade was made.
- No commits, pushes or Jira updates.

Changed files: three business-service `pom.xml` files; `frontend/angular.json`, `frontend/package.json`, `frontend/package-lock.json`; new `frontend/sonar-pom.xml`, `frontend/scripts/normalize-coverage.cjs`, `scripts/Test-KAN17Sonar.ps1`, and this README. Business source files, REST behavior, monolith and backend versions are unchanged. Generated reports/logs remain ignored; credentials stay outside Git.

References: [JaCoCo Maven plugin](https://www.jacoco.org/jacoco/trunk/doc/maven.html), [Sonar Maven scanner](https://docs.sonarsource.com/sonarqube-community-build/analyzing-source-code/scanners/sonarscanner-for-maven), [LCOV import](https://docs.sonarsource.com/sonarqube-server/analyzing-source-code/test-coverage/javascript-typescript-test-coverage).

## Event scanner failure diagnosis (2026-12-04)

The later run `20261204-092807/event-service-scan.log` reached SonarQube **26.9.0.129388**, then failed with a closed-pipe error. Its stderr file contains the inherited JDK_JAVA_OPTIONS notice and PowerShell progress XML, not an out-of-memory exception.

**Confirmed cause: scanner-engine runtime incompatibility.** Running the already-cached `sonar-scanner-engine-community-13.7.0.4455.jar` directly with Java 17 and a 64 MB heap exited with the explicit message: "Java 17 is not supported. Please upgrade to Java 21 or newer, or use JRE auto-provisioning". The engine exits before Maven's subprocess communication completes; the old scanner wrapper reports the closed pipe. Successful downloads/server communication and this local reproduction rule out a network failure as the cause of this error. Sonar container inspection reported OOMKilled=false; this alone does not exclude host memory pressure, but no memory exhaustion is needed to explain the reproduced failure.

Small fix: `sonar.scanner.skipJreProvisioning=false`. Maven plugin 5.0 already supports downloading/caching the server-selected scanner runtime separately. JAVA_HOME, Java 17 business builds and project POM Java versions remain unchanged; no plugin upgrade or global JDK change. The scanner retains its 512 MB heap cap. Initial runtime download requires access to the server's provisioning endpoint.

Added a focused retry that reuses Event's existing compiled classes and JaCoCo report, performs **no builds/tests**, and scans no other module:

```powershell
# Set SONAR_TOKEN privately as above, then:
.\scripts\Test-KAN17Sonar.ps1 -Mode Prepare -EventScanOnly
```

It preserves the existing RAM checks, container ownership cleanup, task polling and actual gate retrieval. Its successful evidence goes to `latest-event-success.json`, never overwriting the four-project `latest-success.json`. Inspect the timestamped results JSON for the focused result. Rebuild Event separately first if source files have changed since its existing compilation.

Focused verification: PowerShell parsed successfully; Java 17 engine rejection reproduced without starting services. The focused retry was safely blocked at **1.50 GB free versus 4 GB required** (`20261204-093625/results.json`); this terminal also lacks SONAR_TOKEN. **A successful corrected scan and its Quality Gate are not yet verified.** Sonar remained stopped and the full Prepare workflow was not rerun. Retry only Event after sufficient RAM and private authentication are available.

[Official scanner runtime requirements](https://docs.sonarsource.com/sonarqube-server/analyzing-source-code/scanners/scanner-environment/general-requirements) distinguish scanner Java requirements from the version of the code being analyzed; Java 17 scanner support ended in July 2026.

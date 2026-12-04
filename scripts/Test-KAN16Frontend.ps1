# Focused frontend integration only: no KAN-12 through KAN-15 scenario reruns.
[CmdletBinding()]
param([switch]$Interactive)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$runDir = Join-Path $root ('target/kan16-live-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
$java = Join-Path $env:JAVA_HOME 'bin/java.exe'
if (-not (Test-Path $java)) { throw 'Set JAVA_HOME to Java 17.' }
foreach ($port in @(8080,8081,8082,8083,8761,8888,4200)) {
    if (Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue) { throw "Port $port is occupied; this runner starts its own application processes." }
}
foreach ($db in @('event-service-mysql','participant-service-mysql','logistics-service-mysql')) {
    $state = docker inspect --format '{{.State.Running}}' $db
    if ($LASTEXITCODE -ne 0 -or $state -ne 'true') { throw "Start the existing $db container first; never recreate its volumes." }
}
$modules = @('config-server','discovery-server','participant-service','logistics-service','event-service','api-gateway')
foreach ($module in $modules) {
    if (-not (Test-Path (Join-Path $root "$module/target/$module-1.0.0-SNAPSHOT.jar"))) { throw "Package $module first." }
}
New-Item -ItemType Directory -Force $runDir | Out-Null
$owned = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()
$axonOwned = $false
$compose = @('-f',(Join-Path $root 'docker-compose.axon.yml'),'-f',(Join-Path $root 'docker-compose.monitoring.yml'))
function Wait-Ready([string]$url,[int]$seconds=150) {
    $deadline = (Get-Date).AddSeconds($seconds)
    do {
        try { $v = Invoke-RestMethod $url -TimeoutSec 8; if ($v.status -ne 'DOWN') { return } } catch {}
        foreach ($p in $owned) { if ($p.HasExited) { throw "Owned process exited; see $runDir" } }
        Start-Sleep -Seconds 1
    } while ((Get-Date) -lt $deadline)
    throw "Readiness timed out: $url"
}
try {
    $existing = @(docker compose @compose ps --status running -q axon-server)
    if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect Axon' }
    if (-not $existing.Count) {
        $axonOwned = $true
        docker compose @compose up -d axon-server
        if ($LASTEXITCODE -ne 0) { throw 'Cannot start Axon' }
    }
    Wait-Ready 'http://localhost:8024/actuator/health' 300
    $ports = @{'config-server'=8888;'discovery-server'=8761;'event-service'=8081;'participant-service'=8082;'logistics-service'=8083;'api-gateway'=8080}
    foreach ($module in $modules) {
        $jar = Join-Path $root "$module/target/$module-1.0.0-SNAPSHOT.jar"
        $arguments = @('-Xms32m','-Xmx192m','-XX:+UseSerialGC','-jar',('"' + $jar + '"'),'--logging.level.root=WARN','--spring.zipkin.enabled=false','--eureka.instance.prefer-ip-address=true','--eureka.instance.ip-address=127.0.0.1','--eureka.client.registry-fetch-interval-seconds=5')
        if ($module -eq 'config-server') {
            $uri = 'file:///' + (Join-Path $root 'config-repo').Replace('\','/') + '/'
            $arguments += ('"--spring.cloud.config.server.native.search-locations=' + $uri + '"')
        } elseif ($module -ne 'discovery-server') { $arguments += '--spring.profiles.active=cloud' }
        $p = Start-Process $java -ArgumentList $arguments -WorkingDirectory $root -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $runDir "$module.log") -RedirectStandardError (Join-Path $runDir "$module-error.log")
        $owned.Add($p)
        Wait-Ready "http://localhost:$($ports[$module])/actuator/health"
        Write-Host "READY $module"
    }
    foreach ($path in @('events','participants','logistics','events/cqrs/queries')) { Wait-Ready "http://localhost:8080/api/$path" }
    Push-Location (Join-Path $root 'frontend')
    try {
        if ($Interactive) {
            $p = Start-Process (Get-Command node).Source -ArgumentList @('node_modules/@angular/cli/bin/ng.js','serve','--host','127.0.0.1','--proxy-config','proxy.conf.json') -WorkingDirectory (Get-Location).Path -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $runDir 'angular.log') -RedirectStandardError (Join-Path $runDir 'angular-error.log')
            $owned.Add($p)
            Write-Host 'Open http://127.0.0.1:4200 once Angular has compiled. Records you create manually are retained.'
            Read-Host 'Press Enter when finished to stop this runner''s application processes' | Out-Null
        } else {
            & node node_modules/@playwright/test/cli.js test
            if ($LASTEXITCODE -ne 0) { throw 'Browser integration failed; inspect target/kan16-browser-results.json' }
            Write-Host 'KAN-16 REAL FRONTEND / GATEWAY VERIFICATION PASSED'
        }
    } finally { Pop-Location }
} finally {
    for ($i=$owned.Count-1; $i -ge 0; $i--) { if (-not $owned[$i].HasExited) { Stop-Process -InputObject $owned[$i] } }
    if ($axonOwned) { docker compose @compose stop axon-server }
    Write-Host "Owned processes stopped. MySQL and volumes preserved. Logs: $runDir"
}

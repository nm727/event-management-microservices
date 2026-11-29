# Run from any directory after packaging the six services. Requires Java 17 and the three MySQL containers.
# Owns only the Java processes and API records it creates; always cleans them up.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path $PSScriptRoot -Parent
$runDir = Join-Path $repoRoot ('event-service/target/kan12-live-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
# Use the actual JVM, not the Windows javapath launcher which spawns a child process.
if (-not $env:JAVA_HOME) { throw 'Set JAVA_HOME to your Java 17 JDK directory.' }
$javaExecutable = Join-Path $env:JAVA_HOME 'bin/java.exe'
if (-not (Test-Path $javaExecutable)) { throw 'JAVA_HOME/bin/java.exe does not exist.' }
$modules = @('discovery-server','config-server','event-service','participant-service','logistics-service','api-gateway')
foreach ($port in @(8761,8888,8080,8081,8082,8083)) {
    if (Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue) {
        throw "Port $port is already occupied. Stop your local microservice processes before this managed demo."
    }
}
foreach ($module in $modules) {
    if (-not (Test-Path (Join-Path $repoRoot "$module/target/$module-1.0.0-SNAPSHOT.jar"))) {
        throw "Package $module first with .\mvnw.cmd -f $module/pom.xml package"
    }
}
[System.IO.Directory]::CreateDirectory($runDir) | Out-Null
$owned = [System.Collections.Generic.List[System.Diagnostics.Process]]::new()
$running = @{}
$created = [System.Collections.Generic.List[string]]::new()

function Start-ServiceProcess([string]$module) {
    $jar = Join-Path $repoRoot "$module/target/$module-1.0.0-SNAPSHOT.jar"
    $arguments = @('-Xmx256m','-jar',('"' + $jar + '"'),'--logging.level.root=WARN','--debug=false',
        '--eureka.instance.ip-address=127.0.0.1','--eureka.instance.prefer-ip-address=true')
    if ($module -eq 'config-server') {
        $configUri = 'file:///' + (Join-Path $repoRoot 'config-repo').Replace('\','/') + '/'
        $arguments += ('"--spring.cloud.config.server.native.search-locations=' + $configUri + '"')
    } elseif ($module -ne 'discovery-server') {
        $arguments += '--spring.profiles.active=cloud'
    }
    $index = $owned.Count
    $process = Start-Process -FilePath $javaExecutable -ArgumentList $arguments -WorkingDirectory $repoRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $runDir "$module-$index.log") -RedirectStandardError (Join-Path $runDir "$module-$index-error.log")
    $owned.Add($process)
    $running[$module] = $process
    Write-Host "Started $module (PID $($process.Id))"
}

function Stop-ServiceProcess([string]$module) {
    $process = $running[$module]
    if ($process -and -not $process.HasExited) {
        Stop-Process -InputObject $process
        $process.WaitForExit(10000) | Out-Null
    }
}

function Wait-Json([string]$url, [scriptblock]$condition = { param($value) $true }) {
    $deadline = (Get-Date).AddSeconds(120)
    do {
        try {
            $value = Invoke-RestMethod $url -TimeoutSec 8 -Headers @{Accept='application/json'}
            if (& $condition $value) { return $value }
        } catch { }
        foreach ($name in $running.Keys) {
            if ($running[$name].HasExited) { throw "$name exited. Inspect $runDir" }
        }
        Start-Sleep -Milliseconds 1000
    } while ((Get-Date) -lt $deadline)
    throw "Timed out waiting for $url. Inspect $runDir"
}

function Send-Json([string]$method, [string]$path, [string]$body = '') {
    $params = @{ Uri = "http://localhost:8080$path"; Method = $method; TimeoutSec = 15 }
    if ($body) { $params.ContentType = 'application/json'; $params.Body = $body }
    Invoke-RestMethod @params
}

function Wait-Assignment([string]$path) {
    # Eureka server registration and each client's registry/cache refresh are asynchronous.
    # Retrying this ID assignment is safe because storage is idempotent.
    $deadline = (Get-Date).AddSeconds(120)
    do {
        try { return Send-Json POST $path }
        catch {
            if (-not $_.Exception.Response -or [int]$_.Exception.Response.StatusCode -notin @(429,503)) { throw }
        }
        Start-Sleep -Seconds 1
    } while ((Get-Date) -lt $deadline)
    throw "Discovery did not become ready for assignment $path"
}
function Assert-Status([string]$url, [int]$expected) {
    try {
        $response = Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 15
        $actual = [int]$response.StatusCode
    } catch {
        if (-not $_.Exception.Response) { throw }
        $actual = [int]$_.Exception.Response.StatusCode
    }
    if ($actual -ne $expected) { throw "Expected HTTP $expected from $url, got $actual" }
    Write-Host "PASS HTTP $actual $url"
}

try {
    Start-ServiceProcess 'config-server'
    Start-ServiceProcess 'discovery-server'
    Wait-Json 'http://localhost:8888/actuator/health' | Out-Null
    Wait-Json 'http://localhost:8761/actuator/health' | Out-Null
    foreach ($module in @('participant-service','logistics-service','event-service','api-gateway')) {
        Start-ServiceProcess $module
    }
    foreach ($port in @(8081,8082,8083,8080)) {
        Wait-Json "http://localhost:$port/actuator/health" { param($v) $v.status -eq 'UP' } | Out-Null
    }
    foreach ($name in @('EVENT-SERVICE','PARTICIPANT-SERVICE','LOGISTICS-SERVICE')) {
        Wait-Json "http://localhost:8761/eureka/apps/$name" { param($v) @($v.application.instance | Where-Object status -eq 'UP').Count -gt 0 } | Out-Null
    }
    Write-Host 'PASS all three business services registered UP in Eureka'
    foreach ($route in @('events','participants','logistics')) {
        Wait-Json "http://localhost:8080/api/$route" | Out-Null
    }
    $info = Wait-Json 'http://localhost:8081/actuator/info'
    if ($info.service.configuration -ne 'centralized') { throw 'Event did not load centralized configuration' }
    Write-Host 'PASS Config Server and Gateway routing'

    $p = Send-Json POST '/api/participants' '{"nom":"KAN12","prenom":"Demo","tache":"ORGANISATEUR"}'
    $created.Add("http://localhost:8082/api/participants/$($p.idPart)")
    $l = Send-Json POST '/api/logistics' '{"description":"KAN12 Projecteur","reserve":true,"prixUnit":120.50,"quantite":2}'
    $created.Add("http://localhost:8083/api/logistics/$($l.idLog)")
    $e = Send-Json POST '/api/events' '{"description":"KAN12 Demo","dateDebut":"2027-01-15","dateFin":"2027-01-16"}'
    $created.Add("http://localhost:8081/api/events/$($e.idEvent)")
    $eventPath = "/api/events/$($e.idEvent)"
    Wait-Assignment "$eventPath/participants/$($p.idPart)" | Out-Null
    Wait-Assignment "$eventPath/logistics/$($l.idLog)" | Out-Null
    $links = Wait-Assignment "$eventPath/logistics/$($l.idLog)"
    if (@($links.logisticsIds).Count -ne 1) { throw 'Duplicate assignment was stored' }
    $summary = Send-Json GET "$eventPath/summary"
    if ([decimal]$summary.reservedCost -ne [decimal]241.00) { throw 'Incorrect reserved cost' }
    Write-Host 'PASS ID assignments, duplicate protection, remote cost = 241.00'
    $summary | ConvertTo-Json -Depth 6

    Stop-ServiceProcess 'event-service'
    Start-ServiceProcess 'event-service'
    Wait-Json 'http://localhost:8081/actuator/health' | Out-Null
    Wait-Json "http://localhost:8080$eventPath/summary" { param($v) [decimal]$v.reservedCost -eq 241.00 } | Out-Null
    Write-Host 'PASS assignments survive Event Service restart (MySQL persistence)'

    foreach ($dependency in @('logistics-service','participant-service')) {
        Stop-ServiceProcess $dependency
        for ($attempt = 0; $attempt -lt 5; $attempt++) {
            Assert-Status "http://localhost:8080$eventPath/summary" 503
        }
        Assert-Status "http://localhost:8080$eventPath" 200
        Assert-Status "http://localhost:8080$eventPath/assignments" 200
        Write-Host "PASS $dependency outage: summary fails honestly; Event CRUD and stored links remain available"
        Start-ServiceProcess $dependency
        $port = if ($dependency -eq 'logistics-service') { 8083 } else { 8082 }
        Wait-Json "http://localhost:$port/actuator/health" | Out-Null
        Wait-Json "http://localhost:8080$eventPath/summary" { param($v) [decimal]$v.reservedCost -eq 241.00 } | Out-Null
        Write-Host "PASS $dependency recovery: summary cost returns to 241.00"
    }
    Write-Host 'KAN-12 LIVE DEMO PASSED'
} finally {
    # Reverse creation order removes Event links before their remote resources.
    for ($i = $created.Count - 1; $i -ge 0; $i--) {
        try { Invoke-RestMethod $created[$i] -Method Delete -TimeoutSec 10 | Out-Null }
        catch { Write-Warning "Could not clean up demo record $($created[$i]); remove it after recovery." }
    }
    for ($i = $owned.Count - 1; $i -ge 0; $i--) {
        if (-not $owned[$i].HasExited) { Stop-Process -InputObject $owned[$i] }
    }
    Write-Host "Demo processes stopped. Logs: $runDir"
}
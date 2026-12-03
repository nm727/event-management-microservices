# Run from any directory after packaging the six services. Requires Java 17 and the three MySQL containers.
# Owns only the resources it starts; audit history and persistent volumes are retained.
[CmdletBinding()]
param(
    [ValidateSet('KAN14','KAN15')][string]$Scenario = 'KAN14',
    [scriptblock]$AfterReady,
    [scriptblock]$BeforeDeletion
)
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path $PSScriptRoot -Parent
$runDir = Join-Path $repoRoot ('event-service/target/' + $Scenario.ToLower() + '-live-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
# Use the actual JVM, not the Windows javapath launcher which spawns a child process.
if (-not $env:JAVA_HOME) { throw 'Set JAVA_HOME to your Java 17 JDK directory.' }
$javaExecutable = Join-Path $env:JAVA_HOME 'bin/java.exe'
if (-not (Test-Path $javaExecutable)) { throw 'JAVA_HOME/bin/java.exe does not exist.' }
$modules = @('discovery-server','config-server','event-service','participant-service','logistics-service','api-gateway')
foreach ($port in @(8761,8888,8080,8081,8082,8083,8084)) {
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

function Start-ServiceProcess([string]$module, [string]$key = $module, [int]$port = 0) {
    $jar = Join-Path $repoRoot "$module/target/$module-1.0.0-SNAPSHOT.jar"
    $arguments = @('-Xms32m','-Xmx192m','-XX:+UseSerialGC','-jar',('"' + $jar + '"'),'--logging.level.root=WARN','--debug=false',
        '--eureka.instance.ip-address=127.0.0.1','--eureka.instance.prefer-ip-address=true')
    if ($module -eq 'config-server') {
        $configUri = 'file:///' + (Join-Path $repoRoot 'config-repo').Replace('\','/') + '/'
        $arguments += ('"--spring.cloud.config.server.native.search-locations=' + $configUri + '"')
    } elseif ($module -ne 'discovery-server') {
        $arguments += '--spring.profiles.active=cloud,observability'
    }
    $arguments += @("--spring.sleuth.sampler.probability=1.0","--spring.cloud.loadbalancer.cache.enabled=false","--eureka.client.registry-fetch-interval-seconds=5","--eureka.instance.lease-renewal-interval-in-seconds=5","--eureka.instance.lease-expiration-duration-in-seconds=15","--logging.level.tn.fst.logisticsservice.observability=INFO")
    if ($port) { $arguments += "--server.port=$port"; $arguments += "--eureka.instance.instance-id=$key" }
    if ($module -eq "discovery-server") { $arguments += @("--eureka.server.enable-self-preservation=false","--eureka.server.eviction-interval-timer-in-ms=1000") }
    $index = $owned.Count
    $process = Start-Process -FilePath $javaExecutable -ArgumentList $arguments -WorkingDirectory $repoRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput (Join-Path $runDir "$module-$index.log") -RedirectStandardError (Join-Path $runDir "$module-$index-error.log")
    $owned.Add($process)
    $running[$key] = $process
    Write-Host "Started $module (PID $($process.Id))"
}

function Stop-ServiceProcess([string]$module) {
    $process = $running[$module]
    if ($process -and -not $process.HasExited) {
        Stop-Process -InputObject $process
        $process.WaitForExit(10000) | Out-Null
    }
    $running.Remove($module)
}

function Wait-Json([string]$url, [scriptblock]$condition = { param($value) $true }, [int]$timeoutSeconds = 120) {
    $deadline = (Get-Date).AddSeconds($timeoutSeconds)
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


function Wait-NotFound([string]$url) {
    $deadline = (Get-Date).AddSeconds(60)
    do {
        try { Invoke-WebRequest $url -UseBasicParsing -TimeoutSec 8 | Out-Null }
        catch {
            if ($_.Exception.Response -and [int]$_.Exception.Response.StatusCode -eq 404) { return }
        }
        Start-Sleep -Milliseconds 250
    } while ((Get-Date) -lt $deadline)
    throw "Projection was not deleted: $url"
}

$infraFiles = @('-f', (Join-Path $repoRoot 'docker-compose.axon.yml'), '-f', (Join-Path $repoRoot 'docker-compose.monitoring.yml'))
$ownedContainers = [System.Collections.Generic.List[string]]::new()
$aggregateId = $null
function Prom-Query([string]$expression, [string]$base = 'http://localhost:9091/api/v1/query') {
    Invoke-RestMethod ($base + '?query=' + [uri]::EscapeDataString($expression)) -TimeoutSec 10
}
function Wait-Distribution([int]$expected, [string]$only = '') {
    $deadline = (Get-Date).AddSeconds(120)
    do {
        $hits = @{}
        $valid = $true
        for ($i = 0; $i -lt 12; $i++) {
            try {
                $response = Invoke-WebRequest "http://localhost:8080/api/logistics/$($l.idLog)" -UseBasicParsing -TimeoutSec 8
                $instance = [string]$response.Headers['X-Service-Instance']
                if (-not $instance -or ($only -and $instance -ne $only)) { $valid = $false; break }
                $hits[$instance] = 1 + [int]$hits[$instance]
            } catch { $valid = $false; break }
        }
        if ($valid -and $hits.Count -eq $expected) { return $hits }
        Start-Sleep -Seconds 1
    } while ((Get-Date) -lt $deadline)
    throw 'Gateway did not distribute requests to the expected live instances'
}
try {
    foreach ($service in @('axon-server','prometheus','grafana','zipkin')) {
        $existing = @(docker compose @infraFiles ps --status running -q $service)
        if ($LASTEXITCODE -ne 0) { throw "Cannot inspect $service" }
        if ($existing.Count -eq 0) {
            # Record ownership before launch so partial startup failures are also cleaned up.
            $ownedContainers.Add($service)
            docker compose @infraFiles up -d $service
            if ($LASTEXITCODE -ne 0) { throw "Cannot start $service" }
        }
        $readyUrl = switch ($service) {
            "axon-server" { "http://localhost:8024/actuator/health" }
            "prometheus" { "http://localhost:9091/api/v1/status/buildinfo" }
            "grafana" { "http://localhost:3000/api/health" }
            "zipkin" { "http://localhost:9411/api/v2/services" }
        }
        Wait-Json $readyUrl { param($v) if ($v.status -eq "DOWN") { $false } else { $true } } 300 | Out-Null
        Write-Host "PASS infrastructure ready: $service"
    }
    Wait-Json 'http://localhost:8024/actuator/health' { param($v) $v.status -eq 'UP' } | Out-Null
    Wait-Json 'http://localhost:3000/api/health' { param($v) $v.database -eq 'ok' } | Out-Null
    Wait-Json 'http://localhost:9411/api/v2/services' | Out-Null
    Start-ServiceProcess 'config-server'
    Start-ServiceProcess 'discovery-server'
    Wait-Json 'http://localhost:8888/actuator/health' | Out-Null
    Wait-Json 'http://localhost:8761/actuator/health' | Out-Null
    $ports = @{ "participant-service"=8082; "logistics-service"=8083; "event-service"=8081; "api-gateway"=8080 }
    foreach ($module in @("participant-service","logistics-service","event-service","api-gateway")) {
        Start-ServiceProcess $module
        Wait-Json "http://localhost:$($ports[$module])/actuator/health" { param($v) $v.status -eq "UP" } | Out-Null
    }
    Start-ServiceProcess 'logistics-service' 'logistics-second' 8084
    foreach ($port in @(8080,8081,8082,8083,8084)) {
        Wait-Json "http://localhost:$port/actuator/health" { param($v) $v.status -eq 'UP' } | Out-Null
    }
    foreach ($name in @('EVENT-SERVICE','PARTICIPANT-SERVICE','LOGISTICS-SERVICE')) {
        Wait-Json "http://localhost:8761/eureka/apps/$name" { param($v) @($v.application.instance | Where-Object status -eq 'UP').Count -gt 0 } | Out-Null
    }
    Wait-Json 'http://localhost:8761/eureka/apps/LOGISTICS-SERVICE' { param($v) @($v.application.instance | Where-Object status -eq 'UP').Count -eq 2 } | Out-Null
    foreach ($route in @('events','participants','logistics')) { Wait-Json "http://localhost:8080/api/$route" | Out-Null }
    Write-Host 'PASS six services healthy; both Logistics instances registered under one Eureka name'

    $promUrl = 'http://localhost:9091/api/v1/query?query=' + [uri]::EscapeDataString('count(up{job="spring-services"} == 1)')
    Wait-Json $promUrl { param($v) $v.status -eq 'success' -and [int]$v.data.result[0].value[1] -eq 7 } | Out-Null
    Write-Host 'PASS Prometheus scrapes all seven application instances'
    foreach ($port in @(8080,8081,8082,8083,8084,8761,8888)) {
        $scrape = (Invoke-WebRequest "http://localhost:$port/actuator/prometheus" -UseBasicParsing -TimeoutSec 10).Content
        if ($scrape -notmatch 'jvm_memory_used_bytes' -or $scrape -notmatch 'application=') { throw "Missing metrics on $port" }
        [IO.File]::WriteAllText((Join-Path $runDir "metrics-$port.txt"), $scrape)
        $actuator = Invoke-RestMethod "http://localhost:$port/actuator" -TimeoutSec 10
        if ($actuator._links.env -or $actuator._links.heapdump -or $actuator._links.configprops) { throw "Sensitive actuator endpoint exposed on $port" }
        if (-not $actuator._links.prometheus -or -not $actuator._links.health -or -not $actuator._links.info) { throw "Missing actuator endpoint on $port" }
        # Config Server maps /{application}/{profile}; /actuator/env is not an actuator exposure test there.
        if ($port -ne 8888) { Assert-Status "http://localhost:$port/actuator/env" 404 }
    }
    $dashboard = Wait-Json 'http://localhost:3000/api/dashboards/uid/events-observability'
    if ($dashboard.dashboard.panels.Count -lt 7) { throw 'Grafana dashboard not provisioned' }
    $grafana = Prom-Query 'count(up{job="spring-services"} == 1)' 'http://localhost:3000/api/datasources/proxy/uid/prometheus/api/v1/query'
    if ($grafana.status -ne 'success' -or [int]$grafana.data.result[0].value[1] -ne 7) { throw 'Grafana cannot query Prometheus' }
    Write-Host 'PASS provisioned Grafana dashboard and real data-source query'

    if ($AfterReady) { . $AfterReady }

    $p = Send-Json POST '/api/participants' '{"nom":"KAN14","prenom":"Demo","tache":"ORGANISATEUR"}'
    $created.Add("http://localhost:8082/api/participants/$($p.idPart)")
    $l = Send-Json POST '/api/logistics' '{"description":"KAN14 Projecteur","reserve":true,"prixUnit":120.50,"quantite":2}'
    $created.Add("http://localhost:8083/api/logistics/$($l.idLog)")
    $aggregateId = [guid]::NewGuid().ToString()
    $body = @{aggregateId=$aggregateId;description='KAN14 Demo';dateDebut='2027-01-15';dateFin='2027-01-16'} | ConvertTo-Json
    Wait-Json 'http://localhost:8080/api/events/cqrs/queries' | Out-Null
    Send-Json POST '/api/events/cqrs/commands' $body | Out-Null
    $query = "/api/events/cqrs/queries/$aggregateId"
    $view = Wait-Json "http://localhost:8080$query" { param($v) $v.description -eq 'KAN14 Demo' }
    $eventPath = "/api/events/$($view.idEvent)"
    Wait-Assignment "$eventPath/participants/$($p.idPart)" | Out-Null
    Wait-Assignment "$eventPath/logistics/$($l.idLog)" | Out-Null
    Wait-Json "http://localhost:8080$eventPath/summary" { param($v) [decimal]$v.reservedCost -eq 241.00 } | Out-Null

    $traceId = [guid]::NewGuid().ToString('N')
    $spanId = [guid]::NewGuid().ToString('N').Substring(0,16)
    $deadline = (Get-Date).AddSeconds(60)
    do {
        try {
            $summary = Invoke-RestMethod "http://localhost:8080$eventPath/summary" -Headers @{'X-B3-TraceId'=$traceId;'X-B3-SpanId'=$spanId;'X-B3-Sampled'='1'} -TimeoutSec 15
            if ([decimal]$summary.reservedCost -eq 241.00) { break }
        } catch { }
        Start-Sleep -Seconds 1
    } while ((Get-Date) -lt $deadline)
    $trace = Wait-Json "http://localhost:9411/api/v2/trace/$traceId" {
        param($v)
        $names = @($v | ForEach-Object { $_.localEndpoint.serviceName } | Select-Object -Unique)
        @('api-gateway','event-service','participant-service','logistics-service' | Where-Object { $_ -notin $names }).Count -eq 0
    }
    if (@($trace | Where-Object kind -eq 'CLIENT').Count -lt 2 -or @($trace | Where-Object kind -eq 'SERVER').Count -lt 3) { throw 'Trace lacks HTTP client/server spans' }
    $gatewayClient = @($trace | Where-Object { $_.localEndpoint.serviceName -eq "api-gateway" -and $_.kind -eq "CLIENT" })[0]
    $eventServer = @($trace | Where-Object { $_.localEndpoint.serviceName -eq "event-service" -and $_.kind -eq "SERVER" })[0]
    if ($eventServer.id -ne $gatewayClient.id -and $eventServer.parentId -ne $gatewayClient.id) { throw "Trace lacks Gateway-to-Event parent/child linkage" }
    $trace | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $runDir 'distributed-trace.json')
    Write-Host "PASS correlated Gateway -> Event -> Participant + Logistics trace: $traceId"

    $hits = Wait-Distribution 2
    $hits | ConvertTo-Json | Set-Content (Join-Path $runDir 'load-distribution.json')
    Write-Host ('PASS Gateway distribution: ' + ($hits | ConvertTo-Json -Compress))
    Stop-ServiceProcess 'logistics-second'
    Wait-Json 'http://localhost:8761/eureka/apps/LOGISTICS-SERVICE' { param($v) @($v.application.instance | Where-Object status -eq 'UP').Count -eq 1 } | Out-Null
    $survivor = Wait-Distribution 1 'logistics-service:8083'
    Write-Host ('PASS after discovery refresh: ' + ($survivor | ConvertTo-Json -Compress))
    Wait-Json "http://localhost:8080$eventPath/summary" { param($v) [decimal]$v.reservedCost -eq 241.00 } | Out-Null

    # Generate a bounded error metric without changing stored data.
    Assert-Status 'http://localhost:8080/api/events/9223372036854775807' 404
    Send-Json PUT "/api/events/cqrs/commands/$aggregateId" '{"description":"KAN14 Updated","dateDebut":"2027-01-15","dateFin":"2027-01-17"}' | Out-Null
    Wait-Json "http://localhost:8080$query" { param($v) $v.description -eq 'KAN14 Updated' -and $v.version -eq 1 } | Out-Null
    if ($BeforeDeletion) { . $BeforeDeletion }
    Send-Json DELETE "/api/events/cqrs/commands/$aggregateId" | Out-Null
    Wait-NotFound "http://localhost:8080$query"
    $history = Send-Json GET "$query/history"
    if (@($history).Count -ne 3) { throw 'CQRS history mismatch' }
    Assert-Status "http://localhost:8082/api/participants/$($p.idPart)" 200
    Assert-Status "http://localhost:8083/api/logistics/$($l.idLog)" 200
    $metrics = (Invoke-WebRequest 'http://localhost:8081/actuator/prometheus' -UseBasicParsing).Content
    foreach ($name in @('http_server_requests_seconds_count','http_server_requests_seconds_bucket','resilience4j_retry_calls_total','resilience4j_circuitbreaker_state','resilience4j_ratelimiter_available_permissions')) {
        if ($metrics -notmatch $name) { throw "Missing metric: $name" }
    }
    [IO.File]::WriteAllText((Join-Path $runDir 'event-metrics-after-demo.txt'), $metrics)
    Write-Host 'PASS KAN-12 summary and KAN-13 create/update/delete; remote records preserved'

    # Evaluate the exact provisioned PromQL through Grafana's real datasource proxy.
    $checks = @()
    foreach ($panel in $dashboard.dashboard.panels) {
        foreach ($target in $panel.targets) {
            $result = Prom-Query $target.expr 'http://localhost:3000/api/datasources/proxy/uid/prometheus/api/v1/query'
            if ($result.status -ne 'success') { throw "Dashboard query failed: $($panel.title)" }
            $checks += @{panel=$panel.title;series=@($result.data.result).Count}
        }
    }
    $checks | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $runDir 'dashboard-query-checks.json')
    Write-Host "$Scenario LIVE DEMO PASSED"
} finally {
    if ($aggregateId) {
        try {
            Invoke-RestMethod "http://localhost:8081/api/events/cqrs/commands/$aggregateId" -Method Delete -TimeoutSec 15 | Out-Null
            Wait-NotFound "http://localhost:8081/api/events/cqrs/queries/$aggregateId"
        } catch { Write-Warning "Retry CQRS cleanup for $aggregateId after recovery" }
    }
    for ($i = $created.Count - 1; $i -ge 0; $i--) {
        try { Invoke-RestMethod $created[$i] -Method Delete -TimeoutSec 10 | Out-Null }
        catch { Write-Warning "Cleanup required: $($created[$i])" }
    }
    for ($i = $owned.Count - 1; $i -ge 0; $i--) {
        if (-not $owned[$i].HasExited) { Stop-Process -InputObject $owned[$i] }
    }
    foreach ($service in $ownedContainers) { docker compose @infraFiles stop $service }
    Write-Host "Owned processes stopped; volumes and event history retained. Evidence: $runDir"
}

# Run from any directory after packaging the six services. Requires Java 17 and the three MySQL containers.
# Owns only the resources it starts; audit history and persistent volumes are retained.
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path $PSScriptRoot -Parent
$runDir = Join-Path $repoRoot ('event-service/target/kan13-live-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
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
    $running.Remove($module)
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


# Axon is reused if already running; otherwise this script owns its start/stop, never its volumes.
$compose = Join-Path $repoRoot 'docker-compose.axon.yml'
$ownsAxon = $false
$aggregateId = $null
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

try {
    $existing = @(docker compose -f $compose ps --status running -q axon-server)
    if ($LASTEXITCODE -ne 0) { throw 'Cannot inspect Axon Docker infrastructure' }
    if ($existing.Count -eq 0) {
        docker compose -f $compose up -d
        if ($LASTEXITCODE -ne 0) { throw 'Cannot start Axon Server' }
        $ownsAxon = $true
    }
    Wait-Json 'http://localhost:8024/actuator/health' { param($v) $v.status -eq 'UP' } | Out-Null
    Write-Host 'PASS Axon Server Docker health'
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
    foreach ($route in @('events','participants','logistics')) {
        Wait-Json "http://localhost:8080/api/$route" | Out-Null
    }
    # Proves QueryGateway routing is registered with Axon Server before dispatching commands.
    Wait-Json 'http://localhost:8080/api/events/cqrs/queries' | Out-Null
    $aggregateId = [guid]::NewGuid().ToString()
    $command = "/api/events/cqrs/commands/$aggregateId"
    $query = "/api/events/cqrs/queries/$aggregateId"
    $body = @{aggregateId=$aggregateId;description='KAN13 Demo';dateDebut='2027-01-15';dateFin='2027-01-16'} | ConvertTo-Json
    $accepted = Send-Json POST '/api/events/cqrs/commands' $body
    if ($accepted.aggregateId -ne $aggregateId) { throw 'Wrong command receipt' }
    $view = Wait-Json "http://localhost:8080$query" { param($v) $v.description -eq 'KAN13 Demo' -and $v.version -eq 0 }
    $numericId = $view.idEvent
    if (-not $numericId) { throw 'Missing numeric MySQL Event ID' }
    $history = Send-Json GET "$query/history"
    if (@($history).Count -ne 1 -or $history[0].type -ne 'Created') { throw 'Created domain event not found in Axon' }
    Write-Host "PASS CommandGateway -> Created event -> MySQL projection -> QueryGateway (UUID $aggregateId, Event ID $numericId)"

    Send-Json POST '/api/events/cqrs/commands' $body | Out-Null
    $history = Send-Json GET "$query/history"
    if (@($history).Count -ne 1) { throw 'Create retry appended duplicate events' }
    Write-Host 'PASS idempotent create retry'

    $p = Send-Json POST '/api/participants' '{"nom":"KAN13","prenom":"Demo","tache":"ORGANISATEUR"}'
    $created.Add("http://localhost:8082/api/participants/$($p.idPart)")
    $l = Send-Json POST '/api/logistics' '{"description":"KAN13 Projecteur","reserve":true,"prixUnit":120.50,"quantite":2}'
    $created.Add("http://localhost:8083/api/logistics/$($l.idLog)")
    Wait-Assignment "/api/events/$numericId/participants/$($p.idPart)" | Out-Null
    Wait-Assignment "/api/events/$numericId/logistics/$($l.idLog)" | Out-Null
    Wait-Json "http://localhost:8080/api/events/$numericId/summary" { param($v) [decimal]$v.reservedCost -eq 241.00 } | Out-Null
    Write-Host 'PASS KAN-12 Feign assignments and cost on CQRS-created Event'

    Stop-ServiceProcess 'event-service'
    if ($ownsAxon) {
        docker compose -f $compose restart axon-server
        if ($LASTEXITCODE -ne 0) { throw 'Axon restart failed' }
        Wait-Json 'http://localhost:8024/actuator/health' { param($v) $v.status -eq 'UP' } | Out-Null
        Write-Host 'PASS owned Axon Server restarted with persistent volumes'
    } else { Write-Host 'Reusing existing Axon Server; its restart is intentionally skipped.' }
    Start-ServiceProcess 'event-service'
    Wait-Json 'http://localhost:8081/actuator/health' { param($v) $v.status -eq 'UP' } | Out-Null
    $view = Wait-Json "http://localhost:8080$query" { param($v) $v.idEvent -eq $numericId }
    Wait-Json "http://localhost:8080$query/history" { param($v) @($v).Count -eq 1 } | Out-Null
    Write-Host 'PASS event history, UUID mapping and MySQL read model survive restart'

    Send-Json PUT $command '{"description":"KAN13 Updated","dateDebut":"2027-01-15","dateFin":"2027-01-17"}' | Out-Null
    Wait-Json "http://localhost:8080$query" { param($v) $v.description -eq 'KAN13 Updated' -and $v.version -eq 1 -and $v.idEvent -eq $numericId } | Out-Null
    $history = Send-Json GET "$query/history"
    if (@($history).Count -ne 2 -or $history[1].type -ne 'Updated') { throw 'Updated domain event missing' }
    Write-Host 'PASS update command rehydrates aggregate from event history and updates projection'

    $invalidStatus = 0
    try { Send-Json PUT $command '{"description":"Invalid","dateDebut":"2027-01-18","dateFin":"2027-01-17"}' | Out-Null }
    catch {
        if (-not $_.Exception.Response) { throw }
        $invalidStatus = [int]$_.Exception.Response.StatusCode
    }
    if ($invalidStatus -ne 400) { throw "Invalid command expected 400, got $invalidStatus" }
    $history = Send-Json GET "$query/history"
    if (@($history).Count -ne 2) { throw 'Invalid command published an event' }
    Write-Host 'PASS invalid command -> HTTP 400, no new domain event'

    Send-Json DELETE $command | Out-Null
    Wait-NotFound "http://localhost:8080$query"
    Wait-NotFound "http://localhost:8080/api/events/$numericId"
    $history = Send-Json GET "$query/history"
    if (@($history).Count -ne 3 -or $history[2].type -ne 'Deleted') { throw 'Deleted domain event missing' }
    Assert-Status "http://localhost:8082/api/participants/$($p.idPart)" 200
    Assert-Status "http://localhost:8083/api/logistics/$($l.idLog)" 200
    Send-Json DELETE $command | Out-Null
    $history = Send-Json GET "$query/history"
    if (@($history).Count -ne 3) { throw 'Delete retry appended duplicate event' }
    Write-Host 'PASS delete projection and local links; remote records preserved; repeated delete is idempotent'
    Write-Host 'KAN-13 LIVE DEMO PASSED'
} finally {
    if ($aggregateId) {
        try {
            Invoke-RestMethod "http://localhost:8081/api/events/cqrs/commands/$aggregateId" -Method Delete -TimeoutSec 15 | Out-Null
            Wait-NotFound "http://localhost:8081/api/events/cqrs/queries/$aggregateId"
        } catch { Write-Warning "CQRS cleanup needs retry for aggregate $aggregateId after recovery." }
    }
    for ($i = $created.Count - 1; $i -ge 0; $i--) {
        try { Invoke-RestMethod $created[$i] -Method Delete -TimeoutSec 10 | Out-Null }
        catch { Write-Warning "Could not clean up demo record $($created[$i])." }
    }
    for ($i = $owned.Count - 1; $i -ge 0; $i--) {
        if (-not $owned[$i].HasExited) { Stop-Process -InputObject $owned[$i] }
    }
    if ($ownsAxon) { docker compose -f $compose stop axon-server }
    Write-Host "Demo JVMs stopped. Logs: $runDir"
    Write-Host 'Axon audit history and MySQL mapping tombstones are retained intentionally; no volumes were deleted.'
}

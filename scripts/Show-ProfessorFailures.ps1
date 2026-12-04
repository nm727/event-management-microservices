[CmdletBinding()]
param(
 [ValidateSet('Evidence','Slow','Malformed','Network','Resilience','Circuit','Service','Database','Replica','RateLimit','Trace','Projection')][string]$Mode='Evidence',
 [long]$EventId=0,[switch]$RunControlledTests)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/ProfessorDemo.Common.ps1"
$cases=@{
 Slow=@('EventAssignmentIntegrationTest','slowUpstreamTimesOutWithBoundedRetries','Controlled HTTP delay=6000 ms; expected 503, exactly 3 upstream calls, elapsed <5500 ms; no link persisted. Test-specific timeout/retry overrides apply.')
 Malformed=@('EventAssignmentIntegrationTest','malformedAndInconsistentLogisticsNeverProduceAssignments','Controlled malformed JSON, missing fields and mismatched ID; expected 502, no assignments. No real database data corrupted.')
 Network=@('EventAssignmentIntegrationTest','incorrectDiscoveryAddressFailsWithoutAssignmentThenRecovers','Controlled SimpleDiscoveryClient address points to non-HTTP socket; expected 503, zero valid upstream calls, restored address gives 200. Real Eureka configuration is unchanged.')
 Circuit=@('EventAssignmentIntegrationTest','opensCircuitFailsFastAndRecoversAfterWait','Controlled HTTP failure: 4 logical failures / 12 attempted calls; OPEN rejects without extra HTTP calls; after wait two probes recover CLOSED. HALF_OPEN is captured separately by live Service metrics.')
 Resilience=@('ResilienceSettingsIntegrationTest','bothDependenciesUseTeacherSettings+exhaustedRetryMakesThreeAttemptsWith500msGapsThenFallsBack+fivePermitsRejectNextLookupIndependentlyAndRefillAfterOneSecond','Real application settings / mocked Feign transport: 3 attempts, measured >=500 ms gaps, 5 permits/second, 429 with no upstream call, refill and dependency isolation.')
}
function Show-Case([string]$Name){
    $spec=$cases[$Name]
    Write-Host $spec[2]
    $directory=Join-Path $DemoRoot 'event-service/target/surefire-reports'
    if($RunControlledTests){
        if((Demo-Ram) -lt 3){throw 'Controlled JVM tests require 3 GB free in addition to the running stack. Use recorded evidence or run before the presentation.'}
        $directory=Join-Path $DemoRoot 'event-service/target/professor-controlled'
        $old=$env:MAVEN_OPTS
        try{
            $env:MAVEN_OPTS='-Xms32m -Xmx384m -XX:+UseSerialGC'
            $output=Demo-Native (Join-Path $DemoRoot 'mvnw.cmd') @('-B','-f',(Join-Path $DemoRoot 'event-service/pom.xml'),
              ('-Dtest='+$spec[0]+'#'+$spec[1]),'-Dspring.cloud.config.enabled=false',
              '-DargLine=-Xms32m -Xmx384m -XX:+UseSerialGC',("-Dsurefire.reportsDirectory=$directory"),'test') 240
            New-Item -ItemType Directory -Force $DemoDir | Out-Null
            $output | Set-Content (Join-Path $DemoDir ("controlled-$Name.log"))
        }finally{$env:MAVEN_OPTS=$old}
    }
    $file=Join-Path $directory ('TEST-tn.fst.eventservice.'+$spec[0]+'.xml')
    if(-not(Test-Path $file)){throw "No recorded test evidence: $file"}
    [xml]$report=Get-Content $file
    foreach($method in ($spec[1] -split '\+')){
        $case=@($report.testsuite.testcase|Where-Object name -eq $method)
        if($case.Count -ne 1 -or $case[0].failure -or $case[0].error -or $case[0].skipped){throw "No successful evidence for $method"}
        Write-Host "PASS recorded: $method ($($case[0].time)s), report file modified $((Get-Item $file).LastWriteTimeUtc.ToString('o'))"
    }
    Write-Host "Source assertions: event-service/src/test/java/tn/fst/eventservice/$($spec[0]).java"
    if(-not $RunControlledTests){Write-Host 'SAVED controlled-test evidence only; no failure injected into the current live environment.'}
}
if($Mode -in $cases.Keys){Show-Case $Mode;return}
if($Mode -eq 'Evidence'){foreach($name in @('Slow','Malformed','Network','Resilience','Circuit')){Show-Case $name};return}
if($RunControlledTests){throw 'RunControlledTests applies only to controlled modes.'}
if(-not(Test-Path $DemoStatePath)){throw 'Start the presentation first.'}
$script:DemoState=Get-Content $DemoStatePath -Raw|ConvertFrom-Json
if($script:DemoState.status -ne 'READY'){throw 'Presentation is not READY.'}
if($Mode -eq 'Replica'){
    $entry=$script:DemoState.processes|Where-Object key -eq 'logistics-b'
    $baseline=Demo-Distribution
}else{
    if($EventId -le 0){throw 'Supply the numeric EventId from the manually created Event.'}
    $base="http://localhost:8080/api/events/$EventId"
    if($Mode -eq 'Trace'){Demo-Trace $EventId;return}
    if($Mode -eq 'Projection'){
        $views=Demo-Json 'http://localhost:8080/api/events/cqrs/queries'
        $view=$views|Where-Object idEvent -eq $EventId
        if(-not $view){throw 'Event is not in the CQRS read model.'}
        $uuid=[guid]$view.aggregateId
        $sql="SELECT aggregate_id,event_id,last_sequence,deleted FROM event_cqrs_projection WHERE aggregate_id='$uuid' AND event_id=$EventId;"
        $c=$script:DemoState.containers|Where-Object name -eq 'event-service-mysql'
        Demo-Native docker @('exec',$c.id,'sh','-c','MYSQL_PWD=$MYSQL_ROOT_PASSWORD exec mysql -uroot --batch "$MYSQL_DATABASE" -e "$1"','sh',$sql) | Write-Host
        return
    }
    $baseline=Demo-Json "$base/summary"
    if(-not @($baseline.participants).Count -or -not @($baseline.logistics).Count){throw 'Use an Event with both Participant and Logistics assigned.'}
}
function Snapshot-Metrics([string]$Name){
    $raw=(Invoke-WebRequest 'http://localhost:8081/actuator/prometheus' -UseBasicParsing -TimeoutSec 8).Content
    $raw | Set-Content (Join-Path $DemoDir ("$Name-metrics.txt"))
    $raw -split '\n' | Where-Object {$_ -match '^resilience4j_(circuitbreaker_state|retry_calls_total|ratelimiter_available_permissions)' } | Write-Host
    return $raw
}
if($Mode -eq 'RateLimit'){
    $before=Snapshot-Metrics 'rate-before'
    $codes=@()
    for($i=0;$i -lt 12;$i++){
        try {$r=Invoke-WebRequest "$base/summary" -UseBasicParsing -TimeoutSec 20;$codes+=[int]$r.StatusCode}
        catch {if($_.Exception.Response){$codes+=[int]$_.Exception.Response.StatusCode}else{throw}}
    }
    Write-Host "Actual sequential burst statuses: $($codes -join ', ')"
    Snapshot-Metrics 'rate-after' | Out-Null
    if(429 -notin $codes){throw 'Burst did not observe 429 (requests may span limiter periods). Use controlled Resilience mode for deterministic permit/counter proof.'}
    Start-Sleep -Seconds 2
    Demo-Wait "$base/summary" {param($v) [decimal]$v.reservedCost -eq [decimal]$baseline.reservedCost} | Out-Null
    Write-Host '429 rejection and cost recovery observed; exact 5-per-second configuration is proven separately by controlled settings assertions.'
    return
}
if($Mode -eq 'Service' -and @($baseline.participants).Count -ne 1){throw 'Use exactly one assigned Participant to capture the two half-open probes separately.'}
if($Mode -eq 'Service'){$entry=$script:DemoState.processes|Where-Object key -eq 'participant-service'}
if($Mode -eq 'Database'){
    $db=$script:DemoState.containers|Where-Object name -eq 'logistics-service-mysql'
    $current=Demo-Container $db.id
    if(-not $current.state.Running){throw 'Logistics database is already stopped; no outage injected.'}
    if(-not $db.owned -and (Read-Host "Type $($db.name) to temporarily stop this reused container (all its clients are affected)") -ne $db.name){throw 'Cancelled'}
}else{
    if(-not $entry -or -not(Demo-ProcessMatches $entry)){throw 'Target process identity does not match the recorded session.'}
    if(-not $entry.owned -and (Read-Host "Type $($entry.key) to temporarily stop and restore reused PID $($entry.pid)") -ne $entry.key){throw 'Cancelled'}
}
$wasOwned=if($entry){$entry.owned}else{$false}
$stopped=$false
try{
    $beforeMetrics=Snapshot-Metrics 'outage-before'
    $stopped=$true
    if($Mode -eq 'Database'){Demo-Native docker @('stop','--time','20',$db.id) 40 | Out-Null}
    else{Demo-StopProcess $entry}
    Write-Host "Injected LIVE $Mode outage. Other presentation services remain running."
    if($Mode -eq 'Replica'){
        $hits=Demo-Distribution 1
        if(-not $hits.ContainsKey('logistics-service:8083')){throw 'Unexpected surviving replica'}
        $hits|ConvertTo-Json|Write-Host
    }else{
        for($i=0;$i -lt 4;$i++){Demo-Request "$base/summary" 503 | Out-Null;Start-Sleep -Milliseconds 250}
        Demo-Request $base | Out-Null;Demo-Request "$base/assignments" | Out-Null
        $independent=if($Mode -eq 'Service'){'logistics'}else{'participants'}
        Demo-Request "http://localhost:8080/api/$independent" | Out-Null
    }
    $outageMetrics=Snapshot-Metrics 'outage-active'
}finally{
    if($stopped){
        if($Mode -eq 'Database'){Demo-Native docker @('start',$db.id) 45 | Out-Null}
        else{
            $entry.log=Join-Path $script:DemoState.run ($entry.key+'-recovery-'+(Get-Date -Format 'HHmmss')+'.log')
            Demo-Launch $entry
            $entry.owned=$wasOwned;Demo-Save
            Demo-Wait "http://localhost:$($entry.port)/actuator/health" {param($v) $v.status -eq 'UP'} | Out-Null
        }
        if($Mode -eq 'Replica'){Demo-Distribution 2|ConvertTo-Json|Write-Host}
        else{
            Demo-Wait "$base/summary" {param($v) [decimal]$v.reservedCost -eq [decimal]$baseline.reservedCost} 180 | Out-Null
            $firstProbeMetrics=Snapshot-Metrics 'recovery-first-probe'
            Demo-Wait "$base/summary" {param($v) [decimal]$v.reservedCost -eq [decimal]$baseline.reservedCost} 30 | Out-Null
            $secondProbeMetrics=Snapshot-Metrics 'recovery-second-probe'
            if($Mode -eq 'Service'){
                $checks=@(@{raw=$beforeMetrics;state='closed'},@{raw=$outageMetrics;state='open'},@{raw=$firstProbeMetrics;state='half_open'},@{raw=$secondProbeMetrics;state='closed'})
                foreach($check in $checks){
                    $matched=@($check.raw -split '\n'|Where-Object {$_ -match '^resilience4j_circuitbreaker_state' -and $_ -match 'name="participant"' -and $_ -match ('state="'+$check.state+'"') -and $_ -match '\s1(?:\.0)?\s*$'})
                    if(-not $matched.Count){throw "Cost recovered, but circuit state $($check.state) was not captured; do not claim a complete transition sequence. Avoid concurrent UI refreshes during this demonstration."}
                    Write-Host "Verified participant circuit gauge: $($check.state)=1"
                }
            }
            Write-Host "Recovered actual reservedCost=$($baseline.reservedCost). No synthetic zero/partial success accepted."
        }
    }
}
Write-Host 'Outage completed and recovery verified. Inspect saved state gauges; HALF_OPEN is claimed only if captured, not inferred from HTTP status.'


[CmdletBinding()]
param([ValidateSet('Preflight','Prepare','Present')][string]$Mode='Preflight', [switch]$EventScanOnly)
$ErrorActionPreference='Stop'
if ($EventScanOnly -and $Mode -ne 'Prepare') { throw 'EventScanOnly requires Prepare mode.' }
$root=Split-Path $PSScriptRoot -Parent
$results=Join-Path $root 'target/kan17-sonar'
$server='http://localhost:9000'
$scanner='org.sonarsource.scanner.maven:sonar-maven-plugin:5.0.0.4389:sonar'
function Free-Memory { [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB,2) }
function Get-Api([string]$path,[switch]$Anonymous) {
    $headers=@{}
    if (-not $Anonymous -and $env:SONAR_TOKEN) {
        $headers.Authorization='Basic '+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($env:SONAR_TOKEN+':'))
    }
    Invoke-RestMethod ($server+$path) -Headers $headers -TimeoutSec 10
}
# Present deliberately does not invoke Docker, Maven, Node or start any service.
if ($Mode -eq 'Present') {
    $file=Join-Path $results 'latest-success.json'
    if (-not (Test-Path $file)) { $file=Join-Path $results 'latest-attempt.json' }
    if (Test-Path $file) {
        $saved=Get-Content $file -Raw | ConvertFrom-Json
        Write-Host "SAVED evidence from $($saved.startedUtc); status: $($saved.status); commit: $($saved.commit)"
        $saved.projects | ForEach-Object {
            Write-Host "$($_.key): Quality Gate $($_.gate.status)"
            $_.measures | Format-Table metric,value -AutoSize
            $_.gate.conditions | Format-Table metricKey,status,actualValue,errorThreshold -AutoSize
        }
        if (-not @($saved.projects).Count) { Write-Host 'Quality Gate: UNKNOWN (no completed analysis).' }
        if ($saved.reason) { Write-Host $saved.reason }
        if (Test-Path (Join-Path $results 'latest-attempt.json')) {
            $attempt=Get-Content (Join-Path $results 'latest-attempt.json') -Raw | ConvertFrom-Json
            if ($attempt.startedUtc -ne $saved.startedUtc) { Write-Host "Latest attempt: $($attempt.status) at $($attempt.startedUtc). Saved successful evidence above is older." }
        }
    } else { Write-Host 'No saved analysis. Quality Gate: UNKNOWN (not analyzed).' }
    try {
        $live=Get-Api '/api/system/status' -Anonymous
        if ($live.status -eq 'UP') { Write-Host "Already-running dashboard: $server (open manually)" }
        else { Write-Host "Dashboard not ready: $($live.status). Nothing started." }
    } catch { Write-Host 'Dashboard offline. Nothing started.' }
    return
}
# Every child process has a deadline; only this script's process tree can be stopped.
function Invoke-Bounded([string]$exe,[string[]]$arguments,[string]$directory,[string]$log,[int]$seconds=900,[switch]$WatchMemory) {
    $quote={param($s) "'"+$s.Replace("'","''")+"'"}
    $command="Set-Location "+(& $quote $directory)+"; & "+(& $quote $exe)+" "+(($arguments | ForEach-Object { & $quote $_ }) -join ' ')+"; exit `$LASTEXITCODE"
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
    $p=Start-Process powershell.exe -ArgumentList @('-NoProfile','-NonInteractive','-EncodedCommand',$encoded) -WindowStyle Hidden -PassThru -RedirectStandardOutput $log -RedirectStandardError ($log+'.err')
    $processHandle=$p.Handle
    $deadline=(Get-Date).AddSeconds($seconds)
    try {
        while (-not $p.WaitForExit(1000)) {
            if ((Get-Date) -gt $deadline) { throw "Step timed out; see $log" }
            if ($WatchMemory -and (Free-Memory) -lt 0.5) { throw 'Aborted: available host RAM fell below 0.5 GB.' }
        }
        if ($p.ExitCode -ne 0) { throw "Step failed with exit $($p.ExitCode); see $log" }
    } finally {
        if (-not $p.HasExited) { & taskkill.exe /PID $p.Id /T /F | Out-Null }
        $p.Dispose()
    }
}
# Preflight uses temporary files only and never starts a container.
$temp=Join-Path ([IO.Path]::GetTempPath()) ('kan17-'+[guid]::NewGuid())
New-Item -ItemType Directory $temp | Out-Null
$container=$null
$dockerError=$null
try {
    Invoke-Bounded 'docker' @('inspect','sonarqube') $root (Join-Path $temp 'inspect') 15
    $container=@(Get-Content (Join-Path $temp 'inspect') -Raw | ConvertFrom-Json)[0]
} catch { $dockerError='Docker inspection failed: '+$_.Exception.Message }
finally {
    # Exact files created above, no recursive filesystem deletion.
    foreach($name in @('inspect','inspect.err')) { $f=Join-Path $temp $name; if(Test-Path $f){Remove-Item -LiteralPath $f} }
    Remove-Item -LiteralPath $temp
}
$free=Free-Memory
$running=$container -and $container.State.Running
$required=if($running){2.5}else{4.0}
$mapped=$container -and @($container.HostConfig.PortBindings.'9000/tcp' | Where-Object HostPort -eq '9000').Count -gt 0
$safe=($null -ne $container) -and $mapped -and ($free -ge $required)
Write-Host "Available RAM: $free GB; required: $required GB. Sonar running: $running. Port 9000 mapped: $mapped."
if($dockerError){Write-Host $dockerError}
Write-Host "Resource preflight safe to proceed: $safe (conservative host-memory check, not a Docker VM capacity guarantee)."
if($Mode -eq 'Preflight'){return}
New-Item -ItemType Directory -Force $results | Out-Null
$run=Join-Path $results (Get-Date -Format 'yyyyMMdd-HHmmss')
New-Item -ItemType Directory $run | Out-Null
$evidence=[ordered]@{startedUtc=[DateTime]::UtcNow.ToString('o');commit=(& git -C $root rev-parse HEAD);status='PREPARING';reason=$null;initialFreeGB=$free;requiredFreeGB=$required;server=$server;serverVersion=$null;projects=@()}
$owned=$false
$names=@('MAVEN_OPTS','NODE_OPTIONS','NG_BUILD_MAX_WORKERS','SONAR_HOST_URL','SONAR_SCANNER_JAVA_OPTS','VITEST_MAX_THREADS','VITEST_MIN_THREADS','VITEST_MAX_FORKS','VITEST_MIN_FORKS')
$old=@{}
foreach($name in $names){$old[$name]=[Environment]::GetEnvironmentVariable($name,'Process')}
try {
    if(-not $safe){throw 'Preparation blocked by preflight. No builds or containers started.'}
    if(-not $env:SONAR_TOKEN){throw 'Set SONAR_TOKEN in this terminal using a private prompt before Prepare. No credentials are stored by this script.'}
    if(-not $env:JAVA_HOME -or -not(Test-Path (Join-Path $env:JAVA_HOME 'bin/java.exe'))){throw 'JAVA_HOME must identify the existing Java 17 installation.'}
    if(-not $EventScanOnly -and -not(Test-Path (Join-Path $root 'frontend/node_modules/@vitest/coverage-v8'))){throw 'Run npm ci --prefix frontend before Prepare to install the locked coverage dependency.'}
    $env:MAVEN_OPTS='-Xms32m -Xmx384m -XX:+UseSerialGC'
    $env:SONAR_SCANNER_JAVA_OPTS='-Xms32m -Xmx512m -XX:+UseSerialGC'
    $env:NODE_OPTIONS='--max-old-space-size=768'
    $env:NG_BUILD_MAX_WORKERS='1'
    $env:VITEST_MAX_THREADS='1'; $env:VITEST_MIN_THREADS='1'
    $env:VITEST_MAX_FORKS='1'; $env:VITEST_MIN_FORKS='1'
    $env:SONAR_HOST_URL=$server
    if(-not $running){
        $owned=$true
        Invoke-Bounded 'docker' @('start','sonarqube') $root (Join-Path $run 'docker-start.log') 60
    }
    $deadline=(Get-Date).AddSeconds(240)
    do {
        try { $up=Get-Api '/api/system/status' -Anonymous; if($up.status -eq 'UP'){break} } catch {}
        if((Free-Memory) -lt 2.0){throw 'Less than 2 GB remains while waiting for Sonar. Aborting safely.'}
        Start-Sleep -Seconds 3
    }while((Get-Date) -lt $deadline)
    if($up.status -ne 'UP'){throw 'Sonar readiness timed out.'}
    $evidence.serverVersion=$up.version
    if(-not (Get-Api '/api/authentication/validate').valid){throw 'Sonar token was not accepted.'}
    $common=@("-Dsonar.host.url=$server",'-Dsonar.scanner.skipJreProvisioning=false','-Dsonar.sourceEncoding=UTF-8','-Dsonar.javascript.node.maxspace=768')
    $modules=if($EventScanOnly){@('event-service')}else{@('event-service','participant-service','logistics-service','frontend')}
    foreach($module in $modules){
        if((Free-Memory) -lt 2.0){throw "Less than 2 GB free before $module; no next build started."}
        $directory=Join-Path $root $module
        $key='igl5-g2-'+$module
        $pom='pom.xml'
        if($EventScanOnly){
            foreach($artifact in @('target/classes','target/site/jacoco/jacoco.xml')) {
                if(-not(Test-Path (Join-Path $directory $artifact))){throw "Focused scan requires existing $artifact from the prior build."}
            }
        }elseif($module -eq 'frontend'){
            Invoke-Bounded 'npm.cmd' @('run','test:coverage') $directory (Join-Path $run 'frontend-coverage.log') 900 -WatchMemory
            if(-not(Test-Path (Join-Path $directory 'coverage/lcov.info'))){throw 'Angular LCOV report missing; analysis not submitted.'}
            $pom='sonar-pom.xml'
        }else{
            Invoke-Bounded (Join-Path $root 'mvnw.cmd') @('-B','-Psonar-coverage','verify','-Dspring.cloud.config.enabled=false') $directory (Join-Path $run "$module-coverage.log") 1200 -WatchMemory
            if(-not(Test-Path (Join-Path $directory 'target/site/jacoco/jacoco.xml'))){throw 'JaCoCo report missing; analysis not submitted.'}
        }
        $report=Join-Path $run "$module-task.properties"
        $args=@('-B','-f',$pom,$scanner,"-Dsonar.projectKey=$key","-Dsonar.scanner.metadataFilePath=$report")+$common
        Invoke-Bounded (Join-Path $root 'mvnw.cmd') $args $directory (Join-Path $run "$module-scan.log") 900 -WatchMemory
        $task=Get-Content $report | Where-Object {$_ -match '^ceTaskId='}
        if(-not $task){throw 'Scanner did not return a compute-engine task ID.'}
        $taskId=($task -split '=',2)[1]
        $deadline=(Get-Date).AddSeconds(300)
        do {
            $ce=(Get-Api ("/api/ce/task?id="+[uri]::EscapeDataString($taskId))).task
            if($ce.status -in @('SUCCESS','FAILED','CANCELED')){break}
            Start-Sleep -Seconds 3
        }while((Get-Date) -lt $deadline)
        if($ce.status -ne 'SUCCESS'){throw "Compute-engine task not successful: $($ce.status)"}
        $gate=(Get-Api ("/api/qualitygates/project_status?analysisId="+[uri]::EscapeDataString($ce.analysisId))).projectStatus
        $metrics='ncloc,bugs,vulnerabilities,code_smells,coverage,duplicated_lines_density,security_hotspots'
        $measures=(Get-Api "/api/measures/component?component=$key&metricKeys=$metrics").component.measures
        $evidence.projects+=@{key=$key;analysisId=$ce.analysisId;taskId=$taskId;retrievedUtc=[DateTime]::UtcNow.ToString('o');gate=$gate;measures=$measures;dashboard="$server/dashboard?id=$key"}
        Write-Host "$key analyzed. Actual Quality Gate: $($gate.status)"
    }
    $evidence.status=if($EventScanOnly){'EVENT_ANALYZED'}else{'ANALYZED'}
    # A completed analysis is not necessarily a passing gate. Preserve actual server decisions.
    $successFile=if($EventScanOnly){'latest-event-success.json'}else{'latest-success.json'}
    $evidence | ConvertTo-Json -Depth 15 | Set-Content (Join-Path $results $successFile) -Encoding UTF8
}catch{
    $evidence.status='BLOCKED_OR_FAILED'
    $evidence.reason=$_.Exception.Message
    throw
}finally{
    $evidence | ConvertTo-Json -Depth 15 | Set-Content (Join-Path $run 'results.json') -Encoding UTF8
    $evidence | ConvertTo-Json -Depth 15 | Set-Content (Join-Path $results 'latest-attempt.json') -Encoding UTF8
    foreach($name in $names){[Environment]::SetEnvironmentVariable($name,$old[$name],'Process')}
    if($owned){Invoke-Bounded 'docker' @('stop','--time','30','sonarqube') $root (Join-Path $run 'docker-stop.log') 60}
    Write-Host "Evidence: $run. Existing data and volumes retained."
}

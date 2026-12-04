[CmdletBinding()]
param([ValidateSet('Start','Preflight','Verify','Stop','Status')][string]$Mode='Start',
      [ValidateRange(128,512)][int]$JavaHeapMB=192)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/ProfessorDemo.Common.ps1"
if($Mode -in @('Stop','Status','Verify')){
    if(-not(Test-Path $DemoStatePath)){throw 'No presentation state exists.'}
    $script:DemoState=Get-Content $DemoStatePath -Raw | ConvertFrom-Json
    if($Mode -eq 'Stop'){Demo-Shutdown;Write-Host 'Owned resources stopped; reused resources and all volumes preserved.';return}
    if($Mode -eq 'Status'){$script:DemoState | Select-Object status,startedUtc,memory;return}
}
function Verify-Demo {
    Demo-Wait 'http://localhost:8761/eureka/apps' {
        param($v)
        $apps=@($v.applications.application)
        foreach($name in @('EVENT-SERVICE','PARTICIPANT-SERVICE','LOGISTICS-SERVICE','API-GATEWAY')){
            $a=$apps|Where-Object name -eq $name
            if(@($a.instance|Where-Object status -eq 'UP').Count -lt 1){return $false}
        }
        $ports=@(($apps|Where-Object name -eq 'LOGISTICS-SERVICE').instance|Where-Object status -eq 'UP'|ForEach-Object {$_.port.'$'})
        return 8083 -in $ports -and 8084 -in $ports
    } | Out-Null
    $config=Demo-Json 'http://localhost:8888/event-service/cloud'
    if(-not $config.propertySources){throw 'No centralized configuration'}
    if((Demo-Json 'http://localhost:8081/actuator/info').service.configuration -ne 'centralized'){throw 'Event did not load centralized configuration'}
    foreach($path in @('events','participants','logistics','events/cqrs/queries')){Demo-Request "http://localhost:8080/api/$path" | Out-Null}
    Demo-Request 'http://127.0.0.1:4200/api/events' | Out-Null
    Demo-Request 'http://localhost:3000/login' | Out-Null
    Demo-Request 'http://localhost:3000/api/user' 401 | Out-Null
    & "$PSScriptRoot/Configure-ProfessorMonitoring.ps1" -Mode Verify
    $hits=Demo-Distribution
    $hits | ConvertTo-Json | Set-Content (Join-Path $DemoDir 'load-distribution.json')
    Demo-Trace
    # Health plus a TCP connection verifies Axon HTTP/gRPC readiness; CQRS list above uses real QueryGateway.
    $client=New-Object Net.Sockets.TcpClient
    try{$task=$client.ConnectAsync('127.0.0.1',8124);if(-not $task.Wait(3000) -or -not $client.Connected){throw 'Axon gRPC port unavailable'}}finally{$client.Dispose()}
    $urls=@('http://127.0.0.1:4200','http://localhost:8080/actuator/health','http://localhost:8081/actuator/health',
      'http://localhost:8082/actuator/health','http://localhost:8083/actuator/health','http://localhost:8084/actuator/health',
      'http://localhost:8761','http://localhost:8888/event-service/cloud','http://localhost:8024',
      'http://localhost:9090/-/ready','http://localhost:3000','http://localhost:9411/zipkin/',
      'http://localhost:8081/swagger-ui/index.html','http://localhost:8082/swagger-ui/index.html','http://localhost:8083/swagger-ui/index.html')
    $rows=@()
    foreach($url in $urls){Demo-Request $url | Out-Null;$rows+=@{url=$url;status=200;checkedUtc=[DateTime]::UtcNow.ToString('o')}}
    $rows|ConvertTo-Json|Set-Content (Join-Path $DemoDir 'readiness.json')
    $rows|ForEach-Object {[pscustomobject]$_}|Format-Table status,url -AutoSize
    Demo-Memory 'all endpoints checked' 1.5
    $script:DemoState.status='READY';Demo-Save
    Write-Host 'All required interfaces verified in this running session. No business records created.'
    Write-Host 'After manual assignments: .\scripts\Show-ProfessorFailures.ps1 -Mode Trace -EventId <numeric-id>'
}
if($Mode -eq 'Verify'){Verify-Demo;return}
if(Test-Path $DemoStatePath){
    $old=Get-Content $DemoStatePath -Raw|ConvertFrom-Json
    if($old.status -in @('STARTING','READY','STOP_INCOMPLETE')){throw 'An existing session is recorded. Use -Mode Verify or -Mode Stop before a new Start.'}
}
$java=Join-Path $env:JAVA_HOME 'bin/java.exe'
if(-not(Test-Path $java)){throw 'Set JAVA_HOME to Java 17.'}
$node=(Get-Command node -ErrorAction Stop).Source
$bundle=Join-Path $DemoRoot 'frontend/dist/events-management-frontend/browser/index.html'
if(-not(Test-Path $bundle)){throw 'Build Angular before presentation; launcher never compiles or installs.'}
$runtime=Get-Content (Join-Path (Split-Path $bundle) 'runtime-config.json') -Raw|ConvertFrom-Json
if($runtime.apiBaseUrl -ne '/api'){throw 'Production runtime configuration must use /api for the same-origin Gateway proxy.'}
$specs=@(
 @{key='config-server';module='config-server';port=8888},
 @{key='discovery-server';module='discovery-server';port=8761},
 @{key='participant-service';module='participant-service';port=8082},
 @{key='logistics-a';module='logistics-service';port=8083},
 @{key='logistics-b';module='logistics-service';port=8084},
 @{key='event-service';module='event-service';port=8081},
 @{key='api-gateway';module='api-gateway';port=8080},
 @{key='frontend';module='frontend';port=4200})
$processes=@()
foreach($s in $specs){
    $e=@{key=$s.key;module=$s.module;port=$s.port;owned=$false;pid=0;startedUtc='';exe=$java;arguments=@();log=''}
    if($s.module -eq 'frontend'){$e.exe=$node;$e.arguments=@('--max-old-space-size=128',('"'+(Join-Path $PSScriptRoot 'professor-frontend.cjs')+'"'))}
    else{
        $jar=Join-Path $DemoRoot "$($s.module)/target/$($s.module)-1.0.0-SNAPSHOT.jar"
        if(-not(Test-Path $jar)){throw "Missing packaged JAR: $jar"}
        $a=@('-Xms32m',"-Xmx${JavaHeapMB}m",'-XX:+UseSerialGC','-jar',('"'+$jar+'"'),'--logging.level.root=WARN','--debug=false',
          "--server.port=$($s.port)",'--eureka.instance.ip-address=127.0.0.1','--eureka.instance.prefer-ip-address=true',
          '--spring.sleuth.sampler.probability=1.0','--spring.cloud.loadbalancer.cache.enabled=false',
          '--eureka.client.registry-fetch-interval-seconds=5','--eureka.instance.lease-renewal-interval-in-seconds=5',
          '--eureka.instance.lease-expiration-duration-in-seconds=15','--logging.level.tn.fst.logisticsservice.observability=INFO')
        if($s.module -eq 'config-server'){
            $uri='file:///'+(Join-Path $DemoRoot 'config-repo').Replace('\','/')+'/'
            $a+=('"--spring.cloud.config.server.native.search-locations='+$uri+'"')
        }elseif($s.module -eq 'discovery-server'){
            $a+=@('--eureka.server.enable-self-preservation=false','--eureka.server.eviction-interval-timer-in-ms=1000')
        }else{$a+='--spring.profiles.active=cloud,observability'}
        if($s.module -eq 'logistics-service'){$a+="--eureka.instance.instance-id=logistics-service:$($s.port)"}
        $e.arguments=$a
    }
    $listeners=@(Get-NetTCPConnection -State Listen -LocalPort $s.port -ErrorAction SilentlyContinue)
    if($listeners.Count){
        $ownerIds=@($listeners.OwningProcess|Select-Object -Unique)
        if($ownerIds.Count -ne 1){throw "Multiple owners of port $($s.port)"}
        $proc=Get-CimInstance Win32_Process -Filter "ProcessId=$($ownerIds[0])"
        $expected=if($s.module -eq 'frontend'){Join-Path $PSScriptRoot 'professor-frontend.cjs'}else{$jar}
        if(-not $proc.CommandLine -or -not $proc.CommandLine.Contains($expected)){throw "Port $($s.port) belongs to an incompatible process; not touched."}
        $health=if($s.module -eq 'frontend'){"http://127.0.0.1:4200/__professor/health"}else{"http://localhost:$($s.port)/actuator/health"}
        if((Demo-Json $health).status -ne 'UP'){throw "Existing $($s.key) is unhealthy; not replaced."}
        $p=Get-Process -Id $ownerIds[0]
        if($p.Path -ne $e.exe){throw "Existing $($s.key) uses an unexpected executable; not reused."}
        $e.pid=$p.Id;$e.startedUtc=$p.StartTime.ToUniversalTime().ToString('o');$e.exe=$p.Path
        $e.arguments=([regex]::Match($proc.CommandLine,'^\s*(?:"[^"]*"|\S+)\s+(.*)$')).Groups[1].Value
    }
    $processes+=$e
}
Write-Host "Host free RAM: $(Demo-Ram) GB"
# Docker is inspected, never launched or reconfigured by this script.
Demo-Native docker @('info','--format','Docker VM memory bytes: {{.MemTotal}}') | Write-Host
$containers=@()
$requirements=@(
 @{name='event-service-mysql';service='';ports=@{'3306/tcp'=3308};url=''},
 @{name='participant-service-mysql';service='';ports=@{'3306/tcp'=3309};url=''},
 @{name='logistics-service-mysql';service='';ports=@{'3306/tcp'=3310};url=''},
 @{name='';service='axon-server';ports=@{'8024/tcp'=8024;'8124/tcp'=8124};url='http://localhost:8024/actuator/health'},
 @{name='prometheus';service='';ports=@{'9090/tcp'=9090};url='http://localhost:9090/api/v1/status/buildinfo'},
 @{name='grafana';service='';ports=@{'3000/tcp'=3000};url='http://localhost:3000/api/health'},
 @{name='';service='zipkin';ports=@{'9411/tcp'=9411};url='http://localhost:9411/api/v2/services'})
foreach($r in $requirements){
    $id=$r.name
    if(-not $id){
        $ids=@((Demo-Native docker @('ps','-aq','--filter','label=com.docker.compose.project=igl5-g2-eventsprojetcs','--filter',"label=com.docker.compose.service=$($r.service)")).Trim() -split '\r?\n'|Where-Object {$_})
        if($ids.Count -ne 1){throw "Expected exactly one existing $($r.service) container. No container will be created."}
        $id=$ids[0]
    }
    $c=Demo-Container $id
    foreach($key in $r.ports.Keys){
        if(-not @($c.ports.$key|Where-Object HostPort -eq ([string]$r.ports[$key])).Count){throw "Incompatible port mapping for $($c.name): $key must map to $($r.ports[$key])"}
        if(-not $c.state.Running -and (Get-NetTCPConnection -State Listen -LocalPort $r.ports[$key] -ErrorAction SilentlyContinue)){throw "Port $($r.ports[$key]) occupied while $($c.name) is stopped."}
    }
    $containers+=@{id=$c.id;name=$c.name.TrimStart('/');owned=$false;wasRunning=[bool]$c.state.Running;url=$r.url}
}
Demo-Native docker @('stats','--no-stream','--format','{{.Name}} {{.MemUsage}} {{.MemPerc}}') 20 | Write-Host
$missing=@($processes|Where-Object pid -eq 0).Count
$stopped=@($containers|Where-Object wasRunning -eq $false).Count
$required=[math]::Round(1.5+$missing*[math]::Max(0.45,2*$JavaHeapMB/1024)+$stopped*0.3,2)
Write-Host "Advisory whole-stack estimate: $required GB free for $missing missing processes / $stopped stopped containers (heaps are not RSS limits)."
$initialDocker=Demo-DockerMemory
Write-Host "Static estimate is advisory, not measured capacity. Docker available: $($initialDocker.availableGB) GiB; WSL resident: $($initialDocker.wslResidentGB) GiB."
if((Demo-Ram) -lt 2.5 -or $initialDocker.availableGB -lt 2.0){Write-Warning 'Low initial memory headroom; continuing sequential startup as requested.'}
Write-Host 'Memory thresholds are advisory warnings; sequential startup and readiness checks remain enabled.'
if($Mode -eq 'Preflight'){Write-Host 'Preflight passed. No resources started.';return}
New-Item -ItemType Directory -Force $DemoDir | Out-Null
$run=Join-Path $DemoDir (Get-Date -Format 'yyyyMMdd-HHmmss')
New-Item -ItemType Directory $run | Out-Null
$script:DemoState=@{status='STARTING';startedUtc=[DateTime]::UtcNow.ToString('o');processes=$processes;containers=$containers;memory=@();initialSwapMB=$initialDocker.swapUsedMB;run=$run}
Demo-Save
try{
    foreach($c in $script:DemoState.containers){
        $containerBudget=if($c.wasRunning){0.0}else{1.0}
        Demo-Admit $c.name $containerBudget -Container
        if(-not $c.wasRunning){$c.owned=$true;Demo-Save;Demo-Native docker @('start',$c.id) 45|Out-Null}
        if($c.url){Demo-Wait $c.url {param($v) $v.status -ne 'DOWN'} 180|Out-Null}
        else{
            $end=(Get-Date).AddSeconds(90)
            do {if((Demo-Ram) -lt 1.0){Write-Warning 'Memory below 1 GB during MySQL readiness'};$info=Demo-Container $c.id;if($info.state.Running -and $info.state.Health.Status -eq 'healthy'){break};Start-Sleep -Seconds 2}while((Get-Date) -lt $end)
            if(-not $info.state.Running -or $info.state.Health.Status -ne 'healthy'){throw "MySQL $($c.name) must expose a healthy Docker healthcheck."}
        }
        Demo-Memory $c.name
    }
    foreach($e in $script:DemoState.processes){
        $nextBudget=if($e.module -eq 'frontend'){0.125}else{[math]::Max(0.65,2*$JavaHeapMB/1024)}
        if($e.pid){$nextBudget=0.0}
        Demo-Admit $e.key $nextBudget
        if(-not $e.pid){$e.log=Join-Path $run ($e.key+'.log');Demo-Launch $e}
        $url=if($e.module -eq 'frontend'){'http://127.0.0.1:4200/__professor/health'}else{"http://localhost:$($e.port)/actuator/health"}
        Demo-Wait $url {param($v) $v.status -eq 'UP'} 180 | Out-Null
        Demo-Memory $e.key
    }
    Verify-Demo
    Write-Host 'Session remains running. Shutdown: .\scripts\Start-ProfessorDemo.ps1 -Mode Stop'
}catch{
    Write-Warning "Presentation startup failed: $_"
    Demo-Shutdown
    throw
}





# Shared lifecycle utilities; no startup side effects when dot-sourced.
$DemoRoot=Split-Path $PSScriptRoot -Parent
$DemoDir=Join-Path $DemoRoot 'target/professor-demo'
$DemoStatePath=Join-Path $DemoDir 'state.json'
function Demo-Ram { [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1MB,2) }
function Demo-Json([string]$Url) { Invoke-RestMethod $Url -Headers @{Accept='application/json'} -TimeoutSec 8 }
function Demo-Wait([string]$Url,[scriptblock]$Condition={param($v) $true},[int]$Seconds=150) {
    $end=(Get-Date).AddSeconds($Seconds)
    do {
        try {$v=Demo-Json $Url;if(& $Condition $v){return $v}} catch {}
        if($script:DemoState -and $script:DemoState.status -eq 'STARTING' -and (Demo-Ram) -lt 1.0){Write-Warning 'Memory below 1.0 GB during readiness; continuing as requested.'}
        Start-Sleep -Seconds 2
    }while((Get-Date) -lt $end)
    throw "Readiness timed out: $Url"
}
function Demo-Native([string]$Exe,[string[]]$Arguments,[int]$Seconds=20) {
    $tmp=Join-Path ([IO.Path]::GetTempPath()) ('professor-'+[guid]::NewGuid())
    $quote={param($v) "'"+$v.Replace("'","''")+"'"}
    $cmd='& '+(& $quote $Exe)+' '+(($Arguments|ForEach-Object {& $quote $_}) -join ' ')+'; exit $LASTEXITCODE'
    $encoded=[Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    $p=Start-Process powershell.exe -ArgumentList @('-NoProfile','-NonInteractive','-EncodedCommand',$encoded) -WindowStyle Hidden -PassThru -RedirectStandardOutput $tmp -RedirectStandardError ($tmp+'.err')
    $handle=$p.Handle
    try {
        if(-not $p.WaitForExit($Seconds*1000)){throw "$Exe timed out"}
        if($p.ExitCode -ne 0){throw "$Exe failed: $((Get-Content ($tmp+'.err') -Raw -ErrorAction SilentlyContinue))"}
        Get-Content $tmp -Raw
    }finally{
        if(-not $p.HasExited){& taskkill.exe /PID $p.Id /T /F | Out-Null}
        $p.Dispose()
        foreach($f in @($tmp,($tmp+'.err'))){if(Test-Path $f){Remove-Item -LiteralPath $f}}
    }
}
function Demo-Container([string]$Id){
    # Do not output/save Config.Env: it can contain credentials.
    $format='{"id":{{json .Id}},"name":{{json .Name}},"state":{{json .State}},"ports":{{json .HostConfig.PortBindings}},"mounts":{{json .Mounts}}}'
    Demo-Native docker @('inspect','--format',$format,$Id) | ConvertFrom-Json
}
function Demo-ProcessMatches($Entry){
    $p=Get-Process -Id $Entry.pid -ErrorAction SilentlyContinue
    if(-not $p){return $false}
    return $p.StartTime.ToUniversalTime().ToString('o') -eq $Entry.startedUtc -and $p.Path -eq $Entry.exe
}
function Demo-Save {
    $json=$script:DemoState | ConvertTo-Json -Depth 12
    $json | Set-Content $DemoStatePath -Encoding UTF8
    if($script:DemoState.run -and (Test-Path $script:DemoState.run)){$json | Set-Content (Join-Path $script:DemoState.run 'state.json') -Encoding UTF8}
}
function Demo-Memory([string]$Stage,[double]$Minimum=1.5){
    $free=Demo-Ram
    $rss=@(); foreach($entry in $script:DemoState.processes){if($entry.pid -and (Demo-ProcessMatches $entry)){$p=Get-Process -Id $entry.pid;$rss+=@{key=$entry.key;workingMB=[math]::Round($p.WorkingSet64/1MB,1);peakWorkingMB=[math]::Round($p.PeakWorkingSet64/1MB,1)}}}
    $script:DemoState.memory+=@{time=[DateTime]::UtcNow.ToString('o');stage=$Stage;freeGB=$free;processMemory=$rss}
    $script:DemoState.memory[-1].docker=Demo-DockerMemory
    Demo-Save
    if($script:DemoState.memory[-1].docker.availableGB -lt 1.0){Write-Warning 'Docker available RAM below 1 GiB; continuing as requested.'}
    Write-Host "RAM $Stage : $free GB free"
    if($free -lt $Minimum){Write-Warning "Low RAM at $Stage ($free GB free, minimum $Minimum). No required component will be omitted."}
}
function Demo-Launch($Entry){
    if(Get-NetTCPConnection -State Listen -LocalPort $Entry.port -ErrorAction SilentlyContinue){throw "Port $($Entry.port) occupied; refusing duplicate launch."}
    $p=Start-Process $Entry.exe -ArgumentList $Entry.arguments -WorkingDirectory $DemoRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput $Entry.log -RedirectStandardError ($Entry.log+'.err')
    $Entry.pid=$p.Id;$Entry.startedUtc=$p.StartTime.ToUniversalTime().ToString('o');$Entry.owned=$true
    Demo-Save
}
function Demo-StopProcess($Entry){
    if(-not(Demo-ProcessMatches $Entry)){throw "PID identity changed or exited: $($Entry.key). Refusing to stop another process."}
    Stop-Process -Id $Entry.pid
}
function Demo-Shutdown {
    $failures=@()
    foreach($e in @($script:DemoState.processes | Sort-Object port -Descending)){
        if($e.owned -and (Demo-ProcessMatches $e)){Demo-StopProcess $e}
    }
    $items=@($script:DemoState.containers)
    [array]::Reverse($items)
    foreach($c in $items){
        if($c.owned){
            try {Demo-Native docker @('stop','--time','20',$c.id) 40 | Out-Null}
            catch {$failures+=$c.name;Write-Warning "Could not stop owned $($c.name): $_"}
        }
    }
    $script:DemoState.status=if($failures.Count){'STOP_INCOMPLETE'}else{'STOPPED'};Demo-Save
    if($failures.Count){throw 'Some owned containers could not be stopped. Retry -Mode Stop; ownership remains recorded.'}
}
function Demo-Request([string]$Url,[int]$Expected=200){
    $status=0;$body=$null
    try {$r=Invoke-WebRequest $Url -UseBasicParsing -TimeoutSec 20;$status=[int]$r.StatusCode;$body=$r.Content}
    catch {if($_.Exception.Response){$status=[int]$_.Exception.Response.StatusCode}else{throw}}
    Write-Host "GET $Url expected=$Expected actual=$status"
    if($status -ne $Expected){throw "Unexpected HTTP $status"}
    return $body
}
function Demo-Distribution([int]$Count=2){
    $end=(Get-Date).AddSeconds(90)
    do {
        $hits=@{}
        try{
            for($i=0;$i -lt 12;$i++){
                $r=Invoke-WebRequest 'http://localhost:8080/api/logistics' -UseBasicParsing -TimeoutSec 8
                $id=[string]$r.Headers['X-Service-Instance']
                if($id -notin @('logistics-service:8083','logistics-service:8084')){throw 'Missing/unexpected instance header'}
                $hits[$id]=1+[int]$hits[$id]
            }
            if($hits.Count -eq $Count){return $hits}
        }catch{}
        Start-Sleep -Seconds 2
    }while((Get-Date) -lt $end)
    throw "Expected $Count Logistics instances did not handle requests."
}
function Demo-Trace([long]$EventId=0){
    $id=[guid]::NewGuid().ToString('N');$span=[guid]::NewGuid().ToString('N').Substring(0,16)
    $path=if($EventId){"/api/events/$EventId/summary"}else{'/api/logistics'}
    $summary=Invoke-RestMethod ("http://localhost:8080"+$path) -Headers @{'X-B3-TraceId'=$id;'X-B3-SpanId'=$span;'X-B3-Sampled'='1'} -TimeoutSec 20
    $required=if($EventId){@('api-gateway','event-service','participant-service','logistics-service')}else{@('api-gateway','logistics-service')}
    $trace=Demo-Wait "http://localhost:9411/api/v2/trace/$id" {
        param($v)
        $names=@($v | ForEach-Object {$_.localEndpoint.serviceName}|Select-Object -Unique)
        @($required | Where-Object {$_ -notin $names}).Count -eq 0
    } 60
    if(@($trace | Where-Object kind -eq 'CLIENT').Count -lt 1 -or @($trace | Where-Object kind -eq 'SERVER').Count -lt 1){throw 'Trace lacks client/server spans'}
    $gatewayClient=@($trace|Where-Object {$_.localEndpoint.serviceName -eq 'api-gateway' -and $_.kind -eq 'CLIENT'})[0]
    $destination=if($EventId){'event-service'}else{'logistics-service'}
    $downstream=@($trace|Where-Object {$_.localEndpoint.serviceName -eq $destination -and $_.kind -eq 'SERVER'})[0]
    if(-not $gatewayClient -or -not $downstream -or ($downstream.id -ne $gatewayClient.id -and $downstream.parentId -ne $gatewayClient.id)){throw 'Trace lacks Gateway-to-downstream parent/child linkage'}
    $trace | ConvertTo-Json -Depth 15 | Set-Content (Join-Path $DemoDir "trace-$id.json")
    Write-Host "Retrieved actual trace ($($required -join ', ')): http://localhost:9411/zipkin/traces/$id"
}

function Demo-DockerMemory {
    $raw=Demo-Native wsl.exe @('-d','docker-desktop','--','cat','/proc/meminfo') 10
    $available=[regex]::Match($raw,'(?m)^MemAvailable:\s+(\d+)').Groups[1].Value
    if(-not $available){throw 'Cannot measure Docker VM MemAvailable; refusing adaptive startup.'}
    $swapTotal=[double][regex]::Match($raw,'(?m)^SwapTotal:\s+(\d+)').Groups[1].Value
    $swapFree=[double][regex]::Match($raw,'(?m)^SwapFree:\s+(\d+)').Groups[1].Value
    $resident=(Get-Process -Name 'vmmem*' -ErrorAction SilentlyContinue | Measure-Object WorkingSet64 -Sum).Sum
    $stats=Demo-Native docker @('stats','--no-stream','--format','{{.Name}} {{.MemUsage}} {{.MemPerc}}') 15
    return @{availableGB=[math]::Round([double]$available/1MB,2);swapUsedMB=[math]::Round(($swapTotal-$swapFree)/1024,1);wslResidentGB=[math]::Round($resident/1GB,2);containers="$stats"}
}
function Demo-Admit([string]$Stage,[double]$NextBudget=1.0,[switch]$Container) {
    $sample=Demo-DockerMemory
    $free=Demo-Ram
    $script:DemoState.memory+=@{time=[DateTime]::UtcNow.ToString('o');stage="admission: $Stage";freeGB=$free;docker=$sample;nextBudgetGB=$NextBudget}
    Demo-Save
    Write-Host "Measured admission $Stage : Windows $free GB; Docker available $($sample.availableGB) GiB; WSL resident $($sample.wslResidentGB) GiB; swap used $($sample.swapUsedMB) MiB"
    # Do not add VM availability to Windows free memory: it may require host-backed growth.
    if($free -lt (1.5+$NextBudget)){Write-Warning "Low memory before $Stage : need $([math]::Round(1.5+$NextBudget,2)) GB host free (1.5 GB reserve + next-step budget); actual $free GB."}
    if($sample.availableGB -lt 1.0 -or ($Container -and $sample.availableGB -lt (1.0+$NextBudget))){Write-Warning "Docker VM lacks next-step headroom before $Stage."}
    if($sample.swapUsedMB -gt ($script:DemoState.initialSwapMB+128)){Write-Warning 'Docker swap usage grew by more than 128 MiB; continuing as requested.'}
}


[CmdletBinding()]
param([ValidateSet('Configure','Verify','Distribution')][string]$Mode='Verify', [PSCredential]$GrafanaCredential, [long]$EventId=0)
$ErrorActionPreference='Stop'
. "$PSScriptRoot/ProfessorDemo.Common.ps1"
$root=Split-Path $PSScriptRoot
$prom=Demo-Container 'prometheus'
$graf=Demo-Container 'grafana'
if(-not @($prom.ports.'9090/tcp'|Where-Object HostPort -eq '9090').Count -or -not @($graf.ports.'3000/tcp'|Where-Object HostPort -eq '3000').Count){throw 'Original monitoring port mappings changed.'}
if($Mode -eq 'Configure'){
    if(-not $prom.state.Running){throw 'Start the existing prometheus container before configuration validation.'}
    $backup=Join-Path $root ('target/monitoring-original/'+(Get-Date -Format 'yyyyMMdd-HHmmss'))
    New-Item -ItemType Directory -Force $backup | Out-Null
    Demo-Native docker @('cp',"$($prom.id):/etc/prometheus/prometheus.yml","$backup/prometheus-before.yml") | Out-Null
    Demo-Native docker @('cp',"$($graf.id):/etc/grafana/provisioning","$backup/grafana-provisioning-before") | Out-Null
    $original=Get-Content "$backup/prometheus-before.yml" -Raw
    if($original -match 'job_name:\s*["'']?spring-services'){throw 'spring-services already exists; inspect before changing it.'}
    $template=Get-Content "$root/monitoring/prometheus/prometheus.yml" -Raw
    $job=$template.Substring($template.IndexOf('  - job_name: spring-services'))
    $job=$job.Substring(0,$job.IndexOf('  - job_name: prometheus'))
    $job=$job.Replace('    metrics_path:',"    scrape_interval: 5s`n    scrape_timeout: 4s`n    metrics_path:")
    $match=[regex]::Match($original,'(?m)^scrape_configs:\s*\r?$')
    if(-not $match.Success){throw 'Expected block scrape_configs; refusing unsafe merge.'}
    $candidate=$original.Insert($match.Index+$match.Length,"`n"+$job.TrimEnd())
    [IO.File]::WriteAllText("$backup/prometheus-after.yml",$candidate)
    Demo-Native docker @('cp',"$backup/prometheus-after.yml","$($prom.id):/tmp/professor-prometheus.yml") | Out-Null
    Demo-Native docker @('exec',$prom.id,'promtool','check','config','/tmp/professor-prometheus.yml') | Write-Host
    Demo-Native docker @('cp',"$backup/prometheus-after.yml","$($prom.id):/etc/prometheus/prometheus.yml") | Out-Null
    try{
        Demo-Native docker @('kill','--signal=HUP',$prom.id) | Out-Null
        Demo-Wait 'http://localhost:9090/api/v1/status/config' {param($v) $v.data.yaml -match 'job_name: spring-services'} 30 | Out-Null
    }catch{
        Demo-Native docker @('cp',"$backup/prometheus-before.yml","$($prom.id):/etc/prometheus/prometheus.yml") | Out-Null
        Demo-Native docker @('kill','--signal=HUP',$prom.id) | Out-Null
        throw
    }
    foreach($pair in @(@('datasource.yml','/etc/grafana/provisioning/datasources/professor.yml'),@('provider.yml','/etc/grafana/provisioning/dashboards/professor.yml'),@('dashboards/.','/etc/grafana/professor-dashboards'))){
        Demo-Native docker @('cp',"$root/monitoring/professor/$($pair[0])","$($graf.id):$($pair[1])") | Out-Null
    }
    if((Demo-Ram) -lt 2.25){Write-Warning 'Less than 2.25 GiB free; continuing Grafana startup/restart as requested.'}
    $operation=if($graf.state.Running){'restart'}else{'start'}
    Demo-Native docker @($operation,$graf.id) 60 | Out-Null
    Demo-Wait 'http://localhost:3000/api/health' {param($v) $v.database -eq 'ok'} 60 | Out-Null
    Demo-Native docker @('exec',$graf.id,'wget','-qO-','http://host.docker.internal:9090/api/v1/query?query=prometheus_build_info') | Write-Host
    Write-Host "Original configuration backups: $backup. Dashboard: http://localhost:3000/d/professor-microservices"
    return
}
$targets=Demo-Wait 'http://localhost:9090/api/v1/targets' {
    param($v)
    foreach($port in @(8888,8761,8080,8081,8082,8083,8084)){
        if(-not @($v.data.activeTargets|Where-Object {$_.labels.job -eq 'spring-services' -and $_.health -eq 'up' -and $_.scrapeUrl -eq "http://host.docker.internal:$port/actuator/prometheus"}).Count){return $false}
    }
    return $true
} 90
$dashboard=Get-Content "$root/monitoring/professor/dashboards/evaluation.json" -Raw -Encoding UTF8 | ConvertFrom-Json
if($Mode -eq 'Distribution'){
    if($EventId -le 0){throw 'Supply an existing EventId with one assigned Logistics item and Participant.'}
    $summary=Demo-Json "http://localhost:8080/api/events/$EventId/summary"
    if(@($summary.logistics).Count -ne 1){throw 'Use exactly one Logistics assignment for predictable request pacing.'}
    $expr='sum by(instance) (http_server_requests_seconds_count{job="spring-services",application="logistics-service",method="GET",uri=~"/api/logistics/.*"})'
    $url='http://localhost:9090/api/v1/query?query='+[uri]::EscapeDataString($expr)
    Start-Sleep -Seconds 6
    $before=(Demo-Json $url).data.result
    for($i=0;$i -lt 12;$i++){Demo-Request "http://localhost:8080/api/events/$EventId/summary" | Out-Null;Start-Sleep -Seconds 1}
    Start-Sleep -Seconds 6
    $after=(Demo-Json $url).data.result
    $deltas=@()
    foreach($port in @(8083,8084)){
        $name="host.docker.internal:$port"
        $a=@($after|Where-Object {$_.metric.instance -eq $name})
        $b=@($before|Where-Object {$_.metric.instance -eq $name})
        if($a.Count -ne 1){throw "No actual ID-lookup metric for $name"}
        $previous=if($b.Count){[double]$b[0].value[1]}else{0}
        $delta=[double]$a[0].value[1]-$previous
        if($delta -le 0){throw "No positive lookup delta for $name; distribution not proven (or counter reset)."}
        $deltas+=@{instance=$name;increase=$delta}
    }
    New-Item -ItemType Directory -Force $DemoDir | Out-Null
    @{checkedUtc=[DateTime]::UtcNow.ToString('o');eventId=$EventId;before=$before;after=$after;deltas=$deltas} | ConvertTo-Json -Depth 12 | Set-Content "$DemoDir/summary-distribution.json"
    $deltas|ForEach-Object {[pscustomobject]$_}|Format-Table
    Write-Host 'Both real instance counters increased during Gateway summaries. Avoid concurrent direct Logistics traffic when attributing these increases.'
    return
}
$rows=@()
foreach($panel in $dashboard.panels){
    foreach($q in $panel.targets){
        $url='http://localhost:9090/api/v1/query?query='+[uri]::EscapeDataString($q.expr)
        $result=Demo-Json $url
        if($result.status -ne 'success'){throw "Prometheus rejected query: $($panel.title)"}
        $rows+=@{panel=$panel.title;expression=$q.expr;series=@($result.data.result).Count;source='Prometheus API'}
    }
}
# Never prompt during startup. Optional authenticated verification is explicit and read-only.
$grafanaVerified=$false
if($GrafanaCredential){
    $plain=$GrafanaCredential.GetNetworkCredential()
    $headers=@{Authorization='Basic '+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($plain.UserName+':'+$plain.Password))}
    try{
        $source=Invoke-RestMethod 'http://localhost:3000/api/datasources/uid/professor-prometheus' -Headers $headers -TimeoutSec 10
        if($source.url -ne 'http://host.docker.internal:9090'){throw 'Unexpected Grafana datasource URL.'}
        $loaded=Invoke-RestMethod 'http://localhost:3000/api/dashboards/uid/professor-evaluation' -Headers $headers -TimeoutSec 10
        foreach($panel in $loaded.dashboard.panels){foreach($q in $panel.targets){
            $result=Invoke-RestMethod ('http://localhost:3000/api/datasources/proxy/uid/professor-prometheus/api/v1/query?query='+[uri]::EscapeDataString($q.expr)) -Headers $headers -TimeoutSec 15
            if($result.status -ne 'success'){throw "Grafana query failed: $($panel.title)"}
            $rows+=@{panel=$panel.title;series=@($result.data.result).Count;source='Authenticated Grafana proxy'}
        }}
        $grafanaVerified=$true
    }finally{$headers.Clear();$plain=$null;$GrafanaCredential=$null}
}
New-Item -ItemType Directory -Force $DemoDir | Out-Null
@{checkedUtc=[DateTime]::UtcNow.ToString('o');targets=$targets.data.activeTargets;panels=$rows;authenticatedGrafanaVerified=$grafanaVerified} | ConvertTo-Json -Depth 12 | Set-Content "$DemoDir/monitoring-readiness.json"
Write-Host "Seven Spring targets UP; Prometheus queries valid. Authenticated Grafana verification: $grafanaVerified. Empty optional panels are permitted."



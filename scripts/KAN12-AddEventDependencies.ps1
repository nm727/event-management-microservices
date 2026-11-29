$ErrorActionPreference = 'Stop'
$pomPath = Join-Path (Resolve-Path '.').Path 'event-service/pom.xml'
if (-not (Test-Path $pomPath)) { throw 'Run this script from the repository root.' }
[xml]$xml = Get-Content $pomPath -Raw
$ns = New-Object System.Xml.XmlNamespaceManager($xml.NameTable)
$ns.AddNamespace('m','http://maven.apache.org/POM/4.0.0')
$deps = $xml.SelectSingleNode('/m:project/m:dependencies',$ns)
if ($null -eq $deps) { throw 'Main <dependencies> not found in pom.xml' }
$need = @('spring-cloud-starter-openfeign','spring-cloud-starter-loadbalancer','resilience4j-spring-boot2')
foreach ($artifact in $need) {
    $exists = $false
    foreach($node in $deps.ChildNodes) {
        if($node.LocalName -eq 'dependency' -and $node.artifactId -eq $artifact) { $exists=$true; break }
    }
    if($exists) { Write-Host "Already present: $artifact"; continue }
    $group = if($artifact -eq 'resilience4j-spring-boot2') {'io.github.resilience4j'} else {'org.springframework.cloud'}
    $dep=$xml.CreateElement('dependency',$xml.DocumentElement.NamespaceURI)
    foreach($field in @(@('groupId',$group),@('artifactId',$artifact))) {
        $child=$xml.CreateElement($field[0],$xml.DocumentElement.NamespaceURI);$child.InnerText=$field[1];[void]$dep.AppendChild($child)
    }
    [void]$deps.AppendChild($dep)
    Write-Host "Added $artifact"
}
# Resilience4j annotation aspects need AOP, and event-service already includes actuator.
if (-not ($deps.ChildNodes | Where-Object {$_.LocalName -eq 'dependency' -and $_.artifactId -eq 'spring-boot-starter-aop'})) {
    $dep=$xml.CreateElement('dependency',$xml.DocumentElement.NamespaceURI)
    foreach($pair in @(@('groupId','org.springframework.boot'),@('artifactId','spring-boot-starter-aop'))) {
        $child=$xml.CreateElement($pair[0],$xml.DocumentElement.NamespaceURI);$child.InnerText=$pair[1];[void]$dep.AppendChild($child)
    }
    [void]$deps.AppendChild($dep)
    Write-Host 'Added spring-boot-starter-aop'
}
$xml.Save($pomPath)
Write-Host 'Updated event-service/pom.xml; review git diff before committing.'

# Run from the repository root: & .\scripts\KAN11-AddConfigClients.ps1
# Only modifies the three business-service pom.xml files. Existing business code is untouched.
$ErrorActionPreference = 'Stop'
$namespace = 'http://maven.apache.org/POM/4.0.0'
foreach ($svc in @('event-service','participant-service','logistics-service')) {
    $file = Join-Path (Get-Location) "$svc/pom.xml"
    if (!(Test-Path $file)) { throw "Missing $file. Run this script from the repository root." }
    $doc = New-Object System.Xml.XmlDocument
    $doc.PreserveWhitespace = $true
    $doc.Load($file)
    $ns = New-Object System.Xml.XmlNamespaceManager($doc.NameTable)
    $ns.AddNamespace('m',$namespace)
    $dependencies = $doc.SelectSingleNode('/m:project/m:dependencies',$ns)
    if ($null -eq $dependencies) { throw "Missing root <dependencies> in $file" }
    $found = $dependencies.SelectSingleNode('m:dependency[m:groupId="org.springframework.cloud" and m:artifactId="spring-cloud-starter-config"]',$ns)
    if ($null -ne $found) { Write-Host "$svc already has Config Client - skipped"; continue }
    $newDependency = $doc.CreateElement('dependency',$namespace)
    $g = $doc.CreateElement('groupId',$namespace); $g.InnerText = 'org.springframework.cloud'
    $a = $doc.CreateElement('artifactId',$namespace); $a.InnerText = 'spring-cloud-starter-config'
    [void]$newDependency.AppendChild($g)
    [void]$newDependency.AppendChild($a)
    [void]$dependencies.AppendChild($doc.CreateWhitespace("`n    "))
    [void]$dependencies.AppendChild($newDependency)
    [void]$dependencies.AppendChild($doc.CreateWhitespace("`n  "))
    $doc.Save($file)
    Write-Host "Added spring-cloud-starter-config to $svc"
}

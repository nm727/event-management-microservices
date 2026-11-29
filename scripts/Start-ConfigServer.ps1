# Run from the repository root, in a terminal dedicated to Config Server.
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path '.\config-repo').Path.Replace('\','/')
$env:CONFIG_REPO_LOCATION = 'file:///' + $repo.TrimEnd('/') + '/'
Write-Host "Config repository: $env:CONFIG_REPO_LOCATION"
& .\mvnw.cmd -f config-server/pom.xml spring-boot:run

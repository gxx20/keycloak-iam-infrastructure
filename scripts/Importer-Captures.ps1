param([string]$Source = 'E:\Projets-Personnels\12-Keycloak-IAM\screenshots')
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$names = @(
'01-conteneurs-docker','02-console-keycloak','03-configuration-realm',
'04-utilisateurs','05-groupes-et-roles','06-clients-oidc',
'07-authentification-application-a','08-sso-application-b','09-authentification-mfa',
'10-acces-autorise','11-acces-refuse','12-evenements-authentification','13-validation-persistance'
)
$files = foreach ($name in $names) {
    $file = Get-Item -LiteralPath (Join-Path $Source "$name.png")
    $signature = [BitConverter]::ToString([IO.File]::ReadAllBytes($file.FullName),0,8)
    if ($signature -ne '89-50-4E-47-0D-0A-1A-0A') { throw "PNG attendu : $name" }
    $file
}
foreach ($file in $files) {
    $dest = Join-Path $root "screenshots/$($file.Name)"
    if (Test-Path $dest) {
        if ((Get-FileHash $dest).Hash -ne (Get-FileHash $file.FullName).Hash) { throw "Conflit : $dest" }
    } else { Copy-Item -LiteralPath $file.FullName -Destination $dest }
}
Write-Host '13 captures disponibles dans le depot. Aucun envoi effectue.'

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot)
function Get-LabState {
    $query = @"
SELECT u.username, g.name, k.name, u.enabled
FROM user_entity u JOIN realm r ON r.id=u.realm_id
JOIN user_group_membership m ON m.user_id=u.id
JOIN keycloak_group g ON g.id=m.group_id
JOIN group_role_mapping a ON a.group_id=g.id
JOIN keycloak_role k ON k.id=a.role_id
WHERE r.name='entreprise-lab' AND k.client_role=false
ORDER BY u.username,k.name;
"@
    $rows = $query | rtk proxy docker compose exec -T postgres psql -XAt -v ON_ERROR_STOP=1 -U keycloak -d keycloak
    if ($LASTEXITCODE -ne 0) { throw 'Lecture PostgreSQL impossible.' }
    return $rows
}
function Wait-Lab {
    for ($i=0; $i -lt 60; $i++) {
        try {
            $config = Invoke-RestMethod 'http://127.0.0.1:8080/realms/entreprise-lab/.well-known/openid-configuration' -TimeoutSec 3
            if ($config.issuer -eq 'http://127.0.0.1:8080/realms/entreprise-lab') { return }
        } catch { }
        Start-Sleep 2
    }
    throw 'Keycloak indisponible. Consulter les journaux.'
}
Wait-Lab
$before = @(Get-LabState)
$expected = @('alice.martin|Informatique|admin|t','bruno.bernard|Ressources humaines|manager|t','clara.durand|Utilisateurs|employee|t')
if (($before -join ';') -cne ($expected -join ';')) {
    $before
    throw 'Etat initial inattendu. Verifier les comptes actifs et les affectations. Aucun redemarrage.'
}
Write-Host 'entreprise-lab | Avant : 3 comptes actifs et affectations conformes'
rtk proxy docker compose stop app-a app-b keycloak postgres
if ($LASTEXITCODE -ne 0) { throw 'Arret incomplet.' }
rtk proxy docker compose start
if ($LASTEXITCODE -ne 0) { throw 'Demarrage incomplet.' }
Wait-Lab
$after = @(Get-LabState)
if (($after -join ';') -cne ($before -join ';')) { throw 'Affectations modifiees apres redemarrage.' }
Write-Host 'Apres redemarrage | entreprise-lab | Keycloak disponible'
$after | ConvertFrom-Csv -Delimiter '|' -Header Utilisateur,Groupe,Role,Actif | Format-Table -AutoSize
Write-Host 'SUCCES : 3 comptes actifs, groupes et roles identiques avant et apres.'

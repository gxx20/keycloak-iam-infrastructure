# Gestion centralisée des accès avec Keycloak

J’ai réalisé ce laboratoire pour vérifier qu’un utilisateur peut passer d’une application à l’autre sans ressaisir son mot de passe, tout en conservant les droits associés à son métier. J’ai testé trois profils fictifs sur deux portails reliés à Keycloak.

## Choix techniques

J’ai utilisé deux instances du même portail avec des clients OpenID Connect distincts. Je pouvais ainsi vérifier le SSO entre deux applications qui possèdent chacune leur propre session. Pour gérer les droits, j’ai associé chaque rôle à un groupe dans Keycloak. L’attribution des droits d’un salarié dépend donc de son groupe.

## Architecture

```mermaid
flowchart TD
  N["Navigateur"] -->|"127.0.0.1:8081"| A["Portail A · Flask"]
  N -->|"127.0.0.1:8082"| B["Portail B · Flask"]
  N -->|"Connexion et TOTP · port 8080"| K["Keycloak 26.8.4 · entreprise-lab"]
  A -->|"Échange du code avec PKCE"| K
  B -->|"Échange du code avec PKCE"| K
  K -->|"JDBC · réseau Docker privé"| P["PostgreSQL 17"]
  P --> V[("Volume donnees")]
```

Docker Compose lance deux instances du même portail Python avec Waitress et Authlib. Chaque instance dispose de son propre client OpenID Connect et de son propre cookie de session. Seuls les ports des portails et de Keycloak sont publiés sur la boucle locale.

## Installation sous Windows

Prévoir Docker Desktop en mode Linux, Docker Compose, PowerShell, RTK et une application TOTP sur téléphone. Libérer les ports 8080 à 8082. Depuis la racine du dépôt, initialiser les secrets une seule fois sur une installation neuve.

```powershell
if (Test-Path .env) { throw 'Fichier .env déjà présent' }
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
'DB_PASSWORD','ADMIN_PASSWORD' | ForEach-Object {
    $b = New-Object byte[] 24
    $rng.GetBytes($b)
    "$_=" + [Convert]::ToBase64String($b)
} | Set-Content .env -Encoding ascii
$rng.Dispose()
rtk proxy docker compose config --quiet
rtk proxy docker compose up -d --build
rtk proxy docker compose ps
```

1. Ouvrir la [console locale](http://127.0.0.1:8080/admin/) avec le compte initial `lab-admin` et la valeur de `ADMIN_PASSWORD` dans le fichier local privé.
2. Dans **Manage realms → Create realm**, importer [entreprise-lab.json](configs/entreprise-lab.json). Le fichier définit les groupes, les rôles, trois utilisateurs, la journalisation sur sept jours et une longueur minimale de 14 caractères pour les mots de passe.
3. Dans **Users → Credentials**, attribuer à chaque compte un mot de passe distinct et désactiver **Temporary** pour le laboratoire. Les comptes importés ne contiennent aucun mot de passe.
4. Dans le realm **entreprise-lab**, ouvrir **Realm settings → Action → Partial import**. Importer [clients-oidc.json](configs/clients-oidc.json), sélectionner les clients et ignorer les doublons.
5. Pour Alice, ajouter **Configure OTP** dans les actions requises et enregistrer. À la prochaine connexion, scanner le QR code sur le téléphone et valider le premier code. Garder les données d’enrôlement privées.

<details>
<summary>Déploiement et console</summary>

![Démarrage initial de Keycloak et PostgreSQL](screenshots/01-conteneurs-docker.png)

![Console du realm master](screenshots/02-console-keycloak.png)

![Activation du realm entreprise-lab](screenshots/03-configuration-realm.png)

</details>

<details>
<summary>Comptes, groupes et clients</summary>

![Trois comptes fictifs](screenshots/04-utilisateurs.png)

![Rôle admin attribué au groupe Informatique](screenshots/05-groupes-et-roles.png)

![Clients OpenID Connect des deux portails](screenshots/06-clients-oidc.png)

</details>

## Connexion et droits

Dans une fenêtre privée, ouvrir [A](http://127.0.0.1:8081), puis [B](http://127.0.0.1:8082) dans un autre onglet. Cliquer sur le bouton de connexion de chaque portail. La session Keycloak ouverte sur A permet à B de recevoir son propre code sans redemander les identifiants.

Chaque client utilise le flux Authorization Code avec PKCE S256 et une URI de retour limitée à son adresse suivie de `/callback`. Authlib traite le jeton d’identité signé. Le [portail](app/portail.py) en extrait le nom de connexion (`preferred_username`), les rôles (`lab_roles`) et l’expiration (`exp`). La session applicative contient ces informations, sans jeton complet.

| Compte | Groupe | Rôle | Utilisateur | Responsable | Administration |
|---|---|---|---|---|---|
| alice.martin | Informatique | admin | Oui | Oui | Oui |
| bruno.bernard | Ressources humaines | manager | Oui | Oui | Refus |
| clara.durand | Utilisateurs | employee | Oui | Refus | Refus |

Le portail vérifie le rôle côté serveur à chaque demande. Le rôle `admin` du laboratoire ne confère aucun privilège d’administration sur la console Keycloak.

<details>
<summary>Connexion aux deux portails et second facteur</summary>

![Alice sur le portail A](screenshots/07-authentification-application-a.png)

![Même identité sur le portail B](screenshots/08-sso-application-b.png)

![Demande du second facteur pour Alice](screenshots/09-authentification-mfa.png)

</details>

<details>
<summary>Accès à la même page selon le rôle</summary>

![Administration autorisée pour Alice](screenshots/10-acces-autorise.png)

![Administration refusée pour Clara](screenshots/11-acces-refuse.png)

</details>

## Résultats

| Scénario | Observation |
|---|---|
| SSO entre A et B | Alice a ouvert B sans ressaisir son mot de passe. |
| Second facteur | Pour Alice, un code erroné a été refusé, puis un code valide accepté. |
| Contrôle des droits | Les neuf essais manuels correspondent au tableau. La même page d’administration affiche une autorisation pour Alice et un refus 403 pour Clara. |
| Compte désactivé | La tentative de Clara a produit un événement LOGIN_ERROR avec le motif user_disabled. Son compte a ensuite été réactivé. |
| Journalisation | La console montre LOGIN, CODE_TO_TOKEN, LOGOUT et LOGIN_ERROR. |
| Redémarrage | Les trois comptes actifs ont conservé leurs groupes et leurs rôles après arrêt et relance des quatre conteneurs. |

Pour reproduire le dernier contrôle, réactiver les trois comptes puis exécuter `./scripts/Test-Persistance.ps1` dans PowerShell. Le script interroge PostgreSQL en lecture seule et vérifie la disponibilité du service de découverte OIDC. Il interrompt les services du laboratoire pendant le test. La restauration après perte du volume reste à tester.

<details>
<summary>Journal des connexions et contrôle de persistance</summary>

![Échec de connexion du compte désactivé](screenshots/12-evenements-authentification.png)

![Affectations conservées après redémarrage](screenshots/13-validation-persistance.png)

</details>

## Bilan personnel

Le cas de Clara m’a permis de distinguer deux causes de refus. Avec son compte actif, Clara pouvait se connecter, mais le portail lui refusait l’accès à l’administration avec un statut HTTP 403. Après avoir désactivé son compte, j’ai retrouvé le motif `user_disabled` dans le journal de Keycloak. Pour diagnostiquer un refus, je sais désormais où chercher selon que l’utilisateur a pu ouvrir une session ou non.

J’ai aussi automatisé la comparaison des groupes et des rôles avant et après le redémarrage des quatre conteneurs. Les trois comptes ont conservé leurs affectations.

## Limites

Le laboratoire utilise HTTP local et Keycloak en mode développement. La clé de session de chaque portail change au redémarrage. La déconnexion ferme la session du portail courant et appelle Keycloak. Une session déjà ouverte sur l’autre portail peut rester valide jusqu’à son expiration. La révocation simultanée sur les deux portails reste à vérifier. Les dépendances Python et l’image PostgreSQL peuvent évoluer dans les plages indiquées.

## Références

[Keycloak sous Docker](https://www.keycloak.org/getting-started/getting-started-docker) · [Administration Keycloak](https://www.keycloak.org/docs/latest/server_admin/) · [Bases compatibles](https://www.keycloak.org/server/db) · [PKCE, RFC 7636](https://www.rfc-editor.org/rfc/rfc7636) · [TOTP, RFC 6238](https://www.rfc-editor.org/rfc/rfc6238)

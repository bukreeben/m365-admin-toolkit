# m365-admin-toolkit

Boîte à outils d'administrateur pour PME : arrivées et départs sur Microsoft 365, audit des licences et de la sécurité des comptes, contrôle des sauvegardes NAS et durcissement des serveurs Linux.

[![CI](https://github.com/bukreeben/m365-admin-toolkit/actions/workflows/ci.yml/badge.svg)](https://github.com/bukreeben/m365-admin-toolkit/actions/workflows/ci.yml)
[![Licence MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)
![PowerShell 7](https://img.shields.io/badge/PowerShell-7-5391FE?logo=powershell&logoColor=white)
![Python 3.11](https://img.shields.io/badge/Python-3.11-3776AB?logo=python&logoColor=white)
![Ansible](https://img.shields.io/badge/Ansible-EE0000?logo=ansible&logoColor=white)

> **État : en construction (jalon 4 sur 7).** Les quatre scripts Microsoft 365 sont en place ; la sauvegarde NAS et Ansible arrivent ensuite. Le README complet, avec schéma, viendra au dernier jalon.

![Audit des licences sur le tenant fictif de démonstration](docs/images/license-audit.png)

## Essayer sans tenant

Les deux rapports sont en lecture seule et tournent sur un tenant fictif (`samples/demo-tenant.json`) :

```powershell
./powershell/scripts/Get-LicenseAudit.ps1 -Demo     # licences achetées / attribuées, comptes désactivés encore licenciés, gaspillage estimé
./powershell/scripts/Get-SecurityReport.ps1 -Demo   # comptes sans MFA, inactifs, administrateurs globaux, invités
```

Chaque rapport produit une page HTML (chiffres clés en haut, codes couleur, détail en dessous) et un CSV par tableau dans `reports/`.

Sans licence Microsoft Entra ID P1 ou P2, le rapport de sécurité le signale en tête, marque N/A les chiffres qui en dépendent (MFA, dernière connexion) et produit tout le reste :

![Rapport de sécurité sur un tenant sans Entra ID P1](docs/images/security-report-no-p1.png)

<details><summary>Rapport de sécurité complet (tenant avec P1)</summary>

![Rapport de sécurité complet](docs/images/security-report.png)

</details>

## Contenu prévu

| Dossier | Outil | Rôle |
|---|---|---|
| `powershell/` | PowerShell 7 + Microsoft Graph | Arrivées et départs de collaborateurs, audit des licences, rapport de sécurité des comptes |
| `python/backup_check/` | Python 3.11 | Contrôle de fraîcheur, de taille et d'intégrité des sauvegardes NAS |
| `ansible/` | Ansible | Durcissement des serveurs Ubuntu, testé dans Docker en CI |

Tout tourne sans tenant Microsoft réel : la CI simule les appels Graph, et les exemples n'utilisent que des données fictives.

## English

Admin toolkit for small businesses: Microsoft 365 onboarding and offboarding, licence and account-security audits, NAS backup checks and Ubuntu server hardening.

> **Status: work in progress (milestone 4 of 7).** The four Microsoft 365 scripts are done; NAS backup checks and Ansible come next.

Try the read-only reports on a fictitious tenant, no Microsoft account needed: `./powershell/scripts/Get-LicenseAudit.ps1 -Demo` and `./powershell/scripts/Get-SecurityReport.ps1 -Demo`. Without an Entra ID P1/P2 licence, the security report says so at the top, marks MFA and sign-in figures N/A and still reports everything else.

- `powershell/`: PowerShell 7 and Microsoft Graph scripts (onboarding, offboarding, licence audit, security report).
- `python/backup_check/`: backup freshness, size and integrity checks with Nagios-style exit codes.
- `ansible/`: Ubuntu hardening playbook, tested against a Docker container in CI.

Everything runs without a real Microsoft tenant: Graph calls are mocked in CI and samples use fictitious data only.

## Auteur / Author

Boukari NIKIEMA — [LinkedIn](https://www.linkedin.com/in/boukarinikiema/)

Licence MIT / MIT License.

# m365-admin-toolkit

Boîte à outils d'administrateur pour PME : arrivées et départs sur Microsoft 365, audit des licences et de la sécurité des comptes, contrôle des sauvegardes NAS et durcissement des serveurs Linux.

[![CI](https://github.com/bukreeben/m365-admin-toolkit/actions/workflows/ci.yml/badge.svg)](https://github.com/bukreeben/m365-admin-toolkit/actions/workflows/ci.yml)
[![Licence MIT](https://img.shields.io/badge/licence-MIT-blue.svg)](LICENSE)
![PowerShell 7](https://img.shields.io/badge/PowerShell-7-5391FE?logo=powershell&logoColor=white)
![Python 3.11](https://img.shields.io/badge/Python-3.11-3776AB?logo=python&logoColor=white)
![Ansible](https://img.shields.io/badge/Ansible-EE0000?logo=ansible&logoColor=white)

> **État : en construction (jalon 1 sur 7).** Le squelette et la CI sont en place ; les scripts arrivent jalon par jalon. Le README complet, avec captures et schéma, viendra au dernier jalon.

## Contenu prévu

| Dossier | Outil | Rôle |
|---|---|---|
| `powershell/` | PowerShell 7 + Microsoft Graph | Arrivées et départs de collaborateurs, audit des licences, rapport de sécurité des comptes |
| `python/backup_check/` | Python 3.11 | Contrôle de fraîcheur, de taille et d'intégrité des sauvegardes NAS |
| `ansible/` | Ansible | Durcissement des serveurs Ubuntu, testé dans Docker en CI |

Tout tourne sans tenant Microsoft réel : la CI simule les appels Graph, et les exemples n'utilisent que des données fictives.

## English

Admin toolkit for small businesses: Microsoft 365 onboarding and offboarding, licence and account-security audits, NAS backup checks and Ubuntu server hardening.

> **Status: work in progress (milestone 1 of 7).** Scaffold and CI are in place; scripts land milestone by milestone.

- `powershell/`: PowerShell 7 and Microsoft Graph scripts (onboarding, offboarding, licence audit, security report).
- `python/backup_check/`: backup freshness, size and integrity checks with Nagios-style exit codes.
- `ansible/`: Ubuntu hardening playbook, tested against a Docker container in CI.

Everything runs without a real Microsoft tenant: Graph calls are mocked in CI and samples use fictitious data only.

## Auteur / Author

Boukari NIKIEMA — [LinkedIn](https://www.linkedin.com/in/boukarinikiema/)

Licence MIT / MIT License.

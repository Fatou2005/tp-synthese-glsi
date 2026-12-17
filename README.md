# TP de synthèse : infrastructure automatisée et portail web intégré

**Université Cheikh Anta Diop de Dakar – École Supérieure Polytechnique**
Licence 3 GLSI C – Semestre 5 – Services Réseaux Avancés – Année universitaire 2026-2027

**Étudiante :** Fatou NDIAYE  **Enseignant :** Dr. GUEYE

> Le rapport complet avec la mise en page est dans le fichier
> [`Rapport_TP_Services_Reseaux_Avances.pdf`](Rapport_TP_Services_Reseaux_Avances.pdf).
> Ce `README.md` en est la version Markdown. Aucun mot de passe n'apparaît dans ce dépôt.

## Sommaire

1. [Introduction](#1-introduction)
2. [Architecture et plan d'adressage](#2-architecture-et-plan-dadressage)
3. [Services d'infrastructure : DHCP, DNS, SSH, bureau à distance](#3-services-dinfrastructure)
4. [Partage SMB Windows vers Linux](#4-partage-smb-windows-vers-linux)
5. [Samba sur srv (Linux vers Windows)](#5-samba-sur-srv-linux-vers-windows)
6. [Contrôle d'accès : tests de la matrice des droits](#6-contrôle-daccès--tests-de-la-matrice-des-droits)
7. [Automatisation](#7-automatisation)
8. [Sécurité : état des lieux et points d'amélioration](#8-sécurité--état-des-lieux-et-points-damélioration)
9. [Difficultés rencontrées et solutions](#9-difficultés-rencontrées-et-solutions)
10. [Conclusion](#10-conclusion)
11. [Contenu du dépôt](#11-contenu-du-dépôt)

---

## 1. Introduction

La PME fictive **SMARTTECH** veut un petit système d'information interne basé sur le domaine **glsi.lan**. Un serveur Linux centralise les services réseau (adressage, noms, accès distant, partage de fichiers) et cohabite avec un poste Windows et un client Linux. Ce TP de synthèse du cours « Services Réseaux Avancés » consiste à déployer cette infrastructure dans un environnement virtualisé, à la sécuriser et à l'automatiser.

**Objectifs :**

- mettre en place un réseau hôte uniquement (192.168.56.0/24) qui relie un poste Windows, un serveur Linux et un client Linux ;
- fournir l'adressage dynamique (Kea DHCP) et la résolution de noms directe et inverse (BIND9) pour glsi.lan ;
- permettre l'accès distant au serveur : SSH, bureau à distance RDP (xrdp) et accès web noVNC ;
- réaliser des partages SMB dans les deux sens : Windows vers Linux et Linux (Samba) vers Windows ;
- appliquer une matrice de droits par groupes (direction, projets) et la vérifier par des tests ;
- automatiser la création des groupes, des utilisateurs et des dossiers de partage de façon idempotente.

**Méthode :** le travail a été fait par étapes, chacune validée par une capture d'écran. Les figures de ce document sont ces captures (dossier [`captures/`](captures/)).

---

## 2. Architecture et plan d'adressage

### 2.1 Schéma de l'infrastructure

Trois machines sont reliées par le réseau hôte uniquement de VirtualBox. Le serveur **srv** a en plus une carte en pont qui lui donne accès à Internet pour installer les paquets.

![Figure 1 : architecture logique](captures/figure-01.png)

*Figure 1 : architecture logique de l'infrastructure.*

### 2.2 Tableau des adresses

| Machine | Système | Adresse IP | Rôle |
|---|---|---|---|
| PC-WIN | Windows (hôte) | 192.168.56.1 (host-only) / 192.168.1.210 (Wi-Fi) | Poste d'administration, client SMB, hôte VirtualBox |
| srv | Debian 13 (trixie) | 192.168.56.10 (enp0s3) / 192.168.1.8 (enp0s8, pont) | Serveur : DHCP, DNS, SSH, RDP/noVNC, Samba |
| cli-linux | Ubuntu | 192.168.56.50 (par DHCP, réservation) | Client Linux, montage du partage Windows |

Le DNS distribué par le DHCP est **192.168.56.10** et le domaine est **glsi.lan**. Kea n'écoute que sur la carte hôte uniquement (enp0s3), jamais sur la carte en pont.

### 2.3 Configuration réseau de srv

Sur srv, l'interface enp0s3 (hôte uniquement) a une adresse fixe, configurée avec NetworkManager (connexion `hostonly`, 192.168.56.10/24). Une première commande a échoué à cause d'une faute de syntaxe (`addtype` au lieu de `add type`) ; elle a été corrigée. `ip -br a` confirme : 192.168.56.10 sur enp0s3 et 192.168.1.8 sur enp0s8.

![Figure 2 : connexion hostonly](captures/figure-02.png)

*Figure 2 : création de la connexion « hostonly » avec nmcli et vérification des adresses.*

Le serveur DHCP intégré de VirtualBox est désactivé sur le réseau hôte uniquement, pour que **Kea soit le seul serveur DHCP**.

![Figure 3 : DHCP VirtualBox désactivé](captures/figure-03.png)

*Figure 3 : réseau hôte uniquement VirtualBox, serveur DHCP désactivé.*

### 2.4 Connectivité de PC-WIN

![Figure 4 : ping PC-WIN vers srv](captures/figure-04.png)

*Figure 4 : ping de PC-WIN vers srv, 4 paquets envoyés, 4 reçus, TTL 64 (machine Linux).*

![Figure 5 : ipconfig](captures/figure-05.png)

*Figure 5 : `ipconfig` sur PC-WIN : 192.168.56.1 (Ethernet virtuel) et 192.168.1.210 (Wi-Fi).*

---

## 3. Services d'infrastructure

### 3.1 Kea DHCP

Kea (version 2.6.3) est installé sur srv. La configuration est dans `/etc/kea/kea-dhcp4.conf` (copie dans [`config/`](config/)). Elle définit :

- l'interface d'écoute : **enp0s3** uniquement ;
- le sous-réseau **192.168.56.0/24** avec le pool 192.168.56.100 – 192.168.56.200 ;
- les options distribuées : serveur DNS **192.168.56.10** et domaine **glsi.lan** ;
- la **réservation** de 192.168.56.50 pour cli-linux (par adresse MAC) ;
- une base de baux dans un fichier (`kea-leases4.csv`), donc aucun mot de passe de base de données.

Le service est actif et activé au démarrage ; les journaux indiquent un sous-réseau configuré et le message `DHCP4_STARTED`.

![Figure 6 : statut de Kea](captures/figure-06.png)

*Figure 6 : statut du service kea-dhcp4-server (actif et démarré).*

Le client **cli-linux** reçoit bien 192.168.56.50, le DNS 192.168.56.10 et le domaine glsi.lan.

![Figure 7 : cli-linux reçoit son adresse, le DNS et le domaine](captures/figure-07.png)

*Figure 7 : cli-linux, adresse 192.168.56.50, DNS et domaine reçus du DHCP.*

Une seconde connexion en pont (`bridge-net`) donne un accès Internet, vérifié par un ping vers 8.8.8.8 sans perte.

![Figure 8 : accès Internet par la carte en pont](captures/figure-08.png)

*Figure 8 : accès Internet par la carte en pont (ping 8.8.8.8, 0 % de perte).*

### 3.2 DNS avec BIND9

BIND9 (version 1:9.20.30) est installé sur srv. Deux fichiers de zone ont été créés : `/etc/bind/db.glsi.lan` (zone directe) et `/etc/bind/db.192.168.56` (zone inverse). Propriétaire `root:bind`, droits 644, puis redémarrage de `named`.

| Nom | Type | Valeur |
|---|---|---|
| srv | A | 192.168.56.10 |
| pc-win | A | 192.168.56.1 |
| cli-linux | A | 192.168.56.50 |
| fichiers | CNAME | srv.glsi.lan. |
| bureau | CNAME | srv.glsi.lan. |

![Figure 9 : installation de BIND9](captures/figure-09.png)

*Figure 9 : installation de BIND9 sur srv.*

![Figure 10 : zone glsi.lan et tests dig](captures/figure-10.png)

*Figure 10 : zone glsi.lan et tests `dig` (directe et inverse) : srv.glsi.lan donne 192.168.56.10, l'alias fichiers.glsi.lan pointe vers srv.glsi.lan, et la résolution inverse de 192.168.56.10 donne srv.glsi.lan.*

### 3.3 Accès SSH

OpenSSH est installé et actif sur srv. `ss -tulnp` montre l'écoute sur le port 22 (IPv4 et IPv6). Depuis PC-WIN (PowerShell), la connexion SSH vers 192.168.56.10 aboutit.

![Figure 11 : SSH actif sur le port 22](captures/figure-11.png)

*Figure 11 : service SSH actif et écoute sur le port 22.*

![Figure 12 : connexion SSH depuis PC-WIN](captures/figure-12.png)

*Figure 12 : connexion SSH depuis PC-WIN vers srv.*

### 3.4 Bureau à distance : RDP (xrdp) et noVNC

xrdp et tigervnc sont installés sur srv ; le service xrdp est actif (port 3389). Une session VNC tourne sur l'affichage `:2` (port 5902) et le proxy noVNC l'expose en web sur le port **6080** (processus `websockify`). Le nom **bureau.glsi.lan**, alias de srv, permet de joindre le bureau.

![Figure 13 : installation de xrdp](captures/figure-13.png)

*Figure 13 : installation et activation de xrdp.*

![Figure 14 : VNC (5902) et noVNC (6080)](captures/figure-14.png)

*Figure 14 : serveur VNC (port 5902) et proxy noVNC (port 6080).*

![Figure 15 : résolution de bureau.glsi.lan](captures/figure-15.png)

*Figure 15 : `nslookup bureau.glsi.lan 192.168.56.10` depuis Windows : bureau est un alias de srv.glsi.lan.*

![Figure 16 : bureau à distance sur bureau.glsi.lan](captures/figure-16.png)

*Figure 16 : connexion Bureau à distance sur bureau.glsi.lan, le bureau de srv s'affiche.*

### 3.5 Résolution des noms glsi.lan sur Windows (règle NRPT)

Pour que Windows interroge le DNS de srv pour tous les noms en `.glsi.lan` (et seulement ceux-là), une règle NRPT ciblée a été ajoutée, en PowerShell administrateur :

```powershell
Add-DnsClientNrptRule -Namespace ".glsi.lan" -NameServers "192.168.56.10" -DisplayName "GLSI-LAN"
Get-DnsClientNrptRule
```

![Figure 35 : règle NRPT](captures/figure-35.png)

*Figure 35 : création et vérification de la règle NRPT (namespace .glsi.lan, serveur 192.168.56.10).*

Ensuite, `Resolve-DnsName bureau.glsi.lan` répond : alias (CNAME) de srv.glsi.lan, puis adresse 192.168.56.10.

![Figure 36 : Resolve-DnsName](captures/figure-36.png)

*Figure 36 : résolution de bureau.glsi.lan par Windows grâce à la règle NRPT.*

En fin de TP, la règle est supprimée pour remettre le poste en état : `Remove-DnsClientNrptRule -Name <identifiant de la règle> -Force`.

---

## 4. Partage SMB Windows vers Linux

Un dossier Windows (**PartageWIN**) est partagé par PC-WIN et monté sur le client Linux.

- installation du client CIFS (paquet `cifs-utils`) et création du point de montage `/mnt/winshare` ;
- montage avec `mount -t cifs //192.168.56.1/PartageWIN /mnt/winshare -o username=hp,vers=3.0` : le protocole **SMB 3.0** est imposé, donc SMBv1 n'est pas utilisé ;
- le partage apparaît avec 476 Go de capacité (41 % utilisés) ;
- une première écriture est refusée (le montage appartient à root) ; après remontage avec `uid=1000,gid=1000`, l'écriture de `test_smb.txt` réussit et son contenu est relu ;
- un fichier créé côté Windows (`depuis_windows.txt`) est lu et déplacé depuis Linux : l'échange fonctionne dans les deux sens.

Le mot de passe est saisi de façon interactive. Pour un montage permanent, on utilisera une entrée `/etc/fstab` avec l'option `credentials=` qui pointe vers un fichier en droits 600 (jamais dans le dépôt).

![Figure 17 : cifs-utils](captures/figure-17.png)

*Figure 17 : installation de cifs-utils et création du point de montage.*

![Figure 18 : montage du partage Windows](captures/figure-18.png)

*Figure 18 : montage du partage Windows, refus d'écriture puis écriture réussie après correction.*

![Figure 19 : fichier créé depuis Windows](captures/figure-19.png)

*Figure 19 : lecture et déplacement d'un fichier créé depuis Windows.*

---

## 5. Samba sur srv (Linux vers Windows)

### 5.1 Installation et préparation

Le service Samba (`smbd`) est actif sur srv. Deux dossiers de partage sont créés dans `/srv/samba`, avec deux groupes locaux :

| Partage | Répertoire | Groupe autorisé | Utilisateur |
|---|---|---|---|
| direction | /srv/samba/direction | direction | dir1 |
| projets | /srv/samba/projets | projets | dev1 |

Les utilisateurs `dir1` et `dev1` sont créés (`useradd -m -G`) puis déclarés dans la base Samba avec `smbpasswd`. Les répertoires appartiennent à `root:direction` et `root:projets` avec les droits **2770** (accès réservé au groupe ; le bit setgid fait hériter du groupe aux nouveaux fichiers). `ls -ld` affiche `drwxrws---`.

![Figure 20 : smbd actif](captures/figure-20.png)

*Figure 20 : service smbd actif sur srv.*

![Figure 21 : répertoires et groupes](captures/figure-21.png)

*Figure 21 : création des répertoires et des groupes direction et projets.*

![Figure 22 : utilisateurs, droits et début de smb.conf](captures/figure-22.png)

*Figure 22 : création des utilisateurs, droits 2770 et début de smb.conf.*

### 5.2 Configuration de smb.conf

Le fichier `/etc/samba/smb.conf` est sauvegardé (`smb.conf.bak`) puis complété par deux sections : `[projets]` (`valid users = @projets`, `read only = no`) et `[direction]` (`valid users = @direction`, `read only = no`). Après le redémarrage de `smbd` et `nmbd`, les services restent actifs.

![Figure 23 : redémarrage de smbd et nmbd](captures/figure-23.png)

*Figure 23 : redémarrage de smbd et nmbd après la configuration des partages.*

---

## 6. Contrôle d'accès : tests de la matrice des droits

Les droits sont testés depuis PC-WIN avec `net use` :

| Utilisateur | Partage | Résultat attendu | Résultat obtenu |
|---|---|---|---|
| dir1 | direction | Accès autorisé | Accès accordé |
| dev1 | projets | Accès autorisé | Accès accordé |
| dev1 | direction | Accès refusé | Refusé (erreur 1326) |

![Figure 24 : dir1 sur direction](captures/figure-24.png)

*Figure 24 : connexion de dir1 au partage direction (réussie).*

![Figure 25 : dev1 sur projets puis direction](captures/figure-25.png)

*Figure 25 : dev1 se connecte à projets (réussi) puis à direction (refusé).*

![Figure 26 : nouvel essai de dev1](captures/figure-26.png)

*Figure 26 : nouvel essai de dev1 sur direction : erreur système 1326, accès refusé comme prévu.*

---

## 7. Automatisation

### 7.1 Matrice des droits

Le fichier [`spec/matrice-droits.yaml`](spec/matrice-droits.yaml) décrit le domaine, les partages (chemin, groupe, chiffrement) et les utilisateurs avec leur groupe.

```yaml
domaine: glsi.lan
partages:
  - nom: direction
    chemin: /srv/samba/direction
    groupe: direction
    chiffrement: true
  - nom: projets
    chemin: /srv/samba/projets
    groupe: projets
    chiffrement: false
utilisateurs:
  - nom: dir1
    groupe: direction
  - nom: dev1
    groupe: projets
```

![Figure 27 : matrice YAML](captures/figure-27.png)

*Figure 27 : contenu de la matrice des droits.*

### 7.2 Script de provisionnement idempotent

Le script [`scripts/provision_samba.sh`](scripts/provision_samba.sh) (bash, `set -euo pipefail`) :

- crée les groupes `direction` et `projets` s'ils n'existent pas ;
- crée les utilisateurs avec leur groupe, ou les ajoute au groupe s'ils existent déjà ;
- crée les répertoires, puis applique le propriétaire et les droits 2770 ;
- valide la configuration (`testparm`) puis recharge ou redémarre `smbd`.

Dans cette version, les utilisateurs `dir1` et `dev1` et leurs groupes sont écrits dans le script, en cohérence avec la matrice YAML (le script ne lit pas encore le fichier YAML). Il est **idempotent** : lancé deux fois de suite, il affiche chaque fois « Provisionnement Samba idempotent OK » sans erreur.

![Figure 28 : script provision_samba.sh](captures/figure-28.png)

*Figure 28 : le script provision_samba.sh.*

![Figure 29 : deux exécutions successives](captures/figure-29.png)

*Figure 29 : deux exécutions successives, même résultat.*

### 7.3 Scripts PowerShell côté Windows

Deux scripts PowerShell préparent et remettent en état le poste Windows pour les tests : `Setup-SmbTest.ps1` (connexion au partage) et `Reset-SmbTest.ps1` (suppression de la connexion). Ils sont lancés avec une politique d'exécution limitée au processus (`Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass`). Après Setup, `net use` montre la connexion à `\\192.168.56.10\direction` ; après Reset, elle est supprimée.

![Figure 30 : Reset puis Setup](captures/figure-30.png)

*Figure 30 : exécution de Reset-SmbTest.ps1 puis Setup-SmbTest.ps1.*

![Figure 31 : net use avant et après](captures/figure-31.png)

*Figure 31 : état des connexions réseau avant et après Reset et Setup.*

![Figure 32 : smbd et nmbd actifs](captures/figure-32.png)

*Figure 32 : smbd et nmbd actifs, fichiers d'automatisation présents.*

![Figure 33 : testparm et droits](captures/figure-33.png)

*Figure 33 : contrôle `testparm` et droits des répertoires de partage.*

![Figure 34 : scripts PowerShell](captures/figure-34.png)

*Figure 34 : présence des deux scripts PowerShell sur PC-WIN.*

---

## 8. Sécurité : état des lieux et points d'amélioration

### 8.1 Mesures mises en place

- SMB 3.0 imposé lors du montage du partage Windows (pas de SMBv1) ;
- accès aux partages Samba réservé à des utilisateurs nommés et à leur groupe (`valid users`) ;
- répertoires de partage en droits 2770 (aucun accès pour les autres utilisateurs) ;
- matrice des droits lisible uniquement par root ;
- mots de passe saisis de façon interactive, sans trace dans les scripts ;
- chiffrement du partage direction déclaré dans la matrice des droits ;
- réseau hôte uniquement isolé d'Internet, ce qui limite l'exposition des services.

### 8.2 Preuve par capture réseau (tcpdump)

`tcpdump` est installé sur srv pour comparer le trafic SMB avant et après durcissement : un échange vers le partage est capturé, puis répété avec le chiffrement SMB3 activé, pour montrer que les données ne sont plus lisibles.

### 8.3 Points d'amélioration

- activer dans `smb.conf` : `server min protocol = SMB3`, `server signing = mandatory`, `smb encrypt = required` sur le partage direction, `map to guest = never`, et limiter l'écoute au réseau hôte uniquement (`interfaces` et `bind interfaces only`) ;
- réduire SSH à l'authentification par clé (`PasswordAuthentication no`) après le dépôt de la clé publique ;
- réaliser et joindre la capture tcpdump avant/après ;
- faire lire le fichier `matrice-droits.yaml` par le script de provisionnement et ajouter un script de tests automatisés.

---

## 9. Difficultés rencontrées et solutions

| Difficulté | Solution |
|---|---|
| Erreur « paramètre addtype non reconnu » avec nmcli | Syntaxe `nmcli connection add type ethernet ifname …` |
| Le DHCP de VirtualBox répondait avant Kea | Désactivation puis suppression du serveur DHCP de VirtualBox |
| Ancienne configuration Kea (mauvaise interface, mauvais sous-réseau, base MySQL) | Nouvelle configuration sur enp0s3, 192.168.56.0/24, baux en fichier |
| Plus d'accès Internet sur srv (carte en pont) | Profil réseau de la carte en pont repassé en DHCP |
| Écriture refusée sur le partage Windows monté | Démontage puis remontage avec `uid=1000` et `gid=1000` |
| `tcpdump` introuvable | Installation du paquet avec apt |
| Connexion Windows vers Samba déjà ouverte avec un autre compte | `net use /delete` avant un nouveau test |
| Message « La connexion réseau est introuvable » avec Reset-SmbTest.ps1 | Sans gravité : aucune connexion à supprimer |

---

## 10. Conclusion

Ce TP de synthèse a permis de construire une infrastructure réseau complète pour la PME SMARTTECH autour du domaine glsi.lan. Le serveur srv fournit l'adressage (Kea), les noms directs et inverses avec alias (BIND9), l'administration à distance (SSH, xrdp, noVNC) et des partages Samba séparés par groupes. Windows résout les noms du domaine grâce à une règle NRPT ciblée. Les échanges de fichiers ont été validés dans les deux sens entre Windows et Linux en SMB 3.0.

La matrice des droits a été vérifiée par des tests concrets : dir1 accède à direction, dev1 accède à projets mais se voit refuser direction. La création des groupes, utilisateurs et dossiers est automatisée par un script idempotent, et le poste Windows se remet en état avec un script PowerShell.

Le travail m'a permis de progresser en administration de services réseau sous Linux et Windows, en sécurité des partages de fichiers et en automatisation. Les prolongements prévus sont le durcissement complet de Samba (signature obligatoire, chiffrement), l'authentification SSH par clé uniquement, la preuve par capture tcpdump et la lecture du fichier YAML par le script.

---

## 11. Contenu du dépôt

```
.
├── README.md                                  ce document (version Markdown du rapport)
├── Rapport_TP_Services_Reseaux_Avances.pdf    rapport complet en PDF
├── spec/
│   └── matrice-droits.yaml                    matrice des droits
├── scripts/
│   └── provision_samba.sh                     provisionnement Samba idempotent
├── config/                                    fichiers de configuration versionnés
│   ├── kea-dhcp4.conf
│   ├── named.conf.local
│   ├── db.glsi.lan
│   ├── db.192.168.56
│   ├── smb.conf
│   └── sshd_config
└── captures/                                  captures d'écran du rapport (figure-01 à figure-36)
```

Aucun mot de passe ne figure dans ce dépôt, ni dans les fichiers, ni dans les captures, ni dans le rapport.

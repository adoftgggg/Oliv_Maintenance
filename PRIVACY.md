# Confidentialité / Privacy policy

[Français](#français) · [English](#english)

Dernière mise à jour / Last updated : 29/12/2026

## Français

Oliv_Maintenance n'a ni compte, ni publicité, ni pistage. Elle n'envoie aucun de vos fichiers. Elle envoie deux choses à son auteur : un comptage des PC, que vous pouvez couper, et un rapport d'erreur, seulement si vous cliquez sur Envoyer.

### 1. Comptage des PC (actif par défaut)

- **Envoyé** : le nom de l'application et son numéro de version, environ une minute après l'ouverture puis toutes les 6 heures.
- **Votre adresse IP** : le serveur la voit, comme tout site internet. Il ne l'enregistre pas : il en calcule une empreinte brouillée avec un secret, différente chaque jour, pour ne pas compter deux fois le même PC.
- **Conservé** : cette empreinte, le jour et la version. Les lignes de plus de 400 jours sont supprimées quand l'auteur consulte les statistiques.
- **Le couper** : Paramètres > Général > Confidentialité > Télémétrie de l'application > Désactivée. Plus rien n'est alors envoyé.

### 2. Rapport d'erreur (seulement si vous cliquez sur Envoyer)

- **Envoyé** : le problème, ce que vous écrivez, la version de l'application et de Windows, la page ouverte et les dernières lignes du journal. Le rapport est affiché en entier avant l'envoi.
- **Retiré automatiquement** : nom de l'utilisateur et du PC, domaine, dossier du profil, adresses e-mail et identifiants de compte Windows. Relisez-le quand même : un autre nom peut figurer dans le journal.
- **Conservé** : dans un dépôt GitHub privé, lu seulement par l'auteur, sans durée fixée. L'application affiche le numéro du rapport après l'envoi : il suffit pour demander sa suppression.
- **Contre les envois abusifs** : une empreinte brouillée de l'adresse IP est gardée environ une heure.

### 3. Autres connexions

Pour faire son travail, l'application contacte directement ces services. Ils voient votre adresse IP et appliquent leurs propres règles. L'auteur ne reçoit rien de ces échanges.

| Service | Pourquoi | Ce qui est transmis |
|---|---|---|
| GitHub | nouvelles versions de l'application, icônes du catalogue | rien sur vous |
| Microsoft (Windows Update, Store, winget, Office, PowerShell Gallery) | mises à jour et installation de logiciels | ce que ces services demandent, comme depuis Windows |
| Fabricant du PC (HP, Dell, Lenovo...) | pilotes et BIOS, avec l'outil du fabricant | modèle du PC et ce que l'outil demande |
| NVIDIA et AMD | pilote graphique | modèle de la carte et version de Windows |
| Google | icônes des logiciels proposés dans le catalogue | adresses des sites du catalogue, les mêmes pour tous |
| Éditeurs des logiciels | téléchargement de ce que vous installez | la demande de téléchargement |
| api.ipify.org | afficher votre adresse IP publique, si vous cliquez sur ce bouton | rien d'autre |

### 4. Sur votre PC

Les réglages, l'historique, le journal et les sauvegardes restent dans `C:\ProgramData\Oliv_Maintenance` et dans le registre de Windows.

### 5. Hébergement, droits et contact

Le comptage et les rapports passent par Cloudflare ; les rapports sont stockés chez GitHub. Ces deux hébergeurs appliquent leurs propres règles ([Cloudflare](https://www.cloudflare.com/privacypolicy/), [GitHub](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement)). Rien n'est vendu ni partagé à des fins publicitaires.

Pour une question ou une suppression : [ouvrir une demande](https://github.com/adoftgggg/Oliv_Maintenance/issues). Cette page est publique : n'y mettez aucune donnée personnelle, le numéro du rapport suffit. Le comptage ne permet pas de retrouver un PC d'un jour à l'autre. En France, vous pouvez aussi saisir la [CNIL](https://www.cnil.fr).

## English

Oliv_Maintenance has no account, no advertising and no tracking. It never sends your files. It sends two things to its author: a PC count, which you can turn off, and an error report, only if you click Send.

### 1. PC count (on by default)

- **Sent**: the application name and version number, about one minute after opening, then every 6 hours.
- **Your IP address**: the server sees it, like any website. It does not store it: it computes a fingerprint scrambled with a secret, different every day, so that the same PC is not counted twice.
- **Kept**: this fingerprint, the day and the version. Rows older than 400 days are deleted when the author opens the statistics page.
- **Turn it off**: Paramètres > Général > Confidentialité > Télémétrie de l'application > Désactivée. Nothing is sent any more.

### 2. Error report (only if you click Send)

- **Sent**: the problem, what you type, the application and Windows versions, the open page and the last lines of the log. The full report is shown before it is sent.
- **Removed automatically**: user name, PC name, domain, profile folder, e-mail addresses and Windows account identifiers. Please still read it: another name may appear in the log.
- **Kept**: in a private GitHub repository, read only by the author, with no fixed period. The application shows the report number after sending: it is enough to request deletion.
- **Against abuse**: a scrambled fingerprint of the IP address is kept for about one hour.

### 3. Other connections

To do its work, the application contacts these services directly. They see your IP address and apply their own policies. The author receives nothing from these exchanges.

| Service | Why | What is transmitted |
|---|---|---|
| GitHub | new versions of the application, catalogue icons | nothing about you |
| Microsoft (Windows Update, Store, winget, Office, PowerShell Gallery) | updates and software installation | what these services request, as from Windows |
| PC manufacturer (HP, Dell, Lenovo...) | drivers and BIOS, with the manufacturer's tool | PC model and what the tool requests |
| NVIDIA and AMD | graphics driver | card model and Windows version |
| Google | icons of the software offered in the catalogue | addresses of the catalogue websites, the same for everyone |
| Software publishers | downloading what you install | the download request |
| api.ipify.org | showing your public IP address, if you click that button | nothing else |

### 4. On your PC

Settings, history, log and backups stay in `C:\ProgramData\Oliv_Maintenance` and in the Windows registry.

### 5. Hosting, rights and contact

The PC count and the reports go through Cloudflare; reports are stored on GitHub. Both hosts apply their own policies ([Cloudflare](https://www.cloudflare.com/privacypolicy/), [GitHub](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement)). Nothing is sold or shared for advertising.

For a question or a deletion: [open an issue](https://github.com/adoftgggg/Oliv_Maintenance/issues). That page is public: do not post personal data, the report number is enough. The PC count cannot recognise a PC from one day to the next. In France, you may also contact the [CNIL](https://www.cnil.fr).

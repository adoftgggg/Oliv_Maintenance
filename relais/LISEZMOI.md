# Relais des rapports d'erreur

Les rapports « Signaler » d'Oliv_Maintenance passent par un petit relais gratuit (Cloudflare Workers).
Le relais crée un ticket GitHub avec une clé qu'il garde lui-même : l'exe n'en contient aucune et l'utilisateur
n'a besoin d'aucun compte.

## Mise en place (une seule fois, environ 10 minutes)

1. **Dépôt des rapports** : sur GitHub, créer un dépôt **privé**, par exemple `Oliv_Maintenance-rapports`.
   Les rapports sont anonymisés, mais un dépôt privé évite qu'ils soient visibles de tous.
2. **Clé GitHub** : Settings > Developer settings > Personal access tokens > Fine-grained tokens > Generate new token.
   - Repository access : *Only select repositories*, choisir le dépôt des rapports.
   - Permissions : *Issues* en *Read and write*, rien d'autre.
   - Copier la clé obtenue.
3. **Relais** : créer un compte gratuit sur dash.cloudflare.com, puis Workers & Pages > Create > Create Worker.
   - Nom : `oliv-rapports` (par exemple), Deploy.
   - Edit code : remplacer tout le code par le contenu de `worker.js`, Deploy.
   - Settings > Variables and Secrets :
     - `DEPOT` (Text) : `adoftgggg/Oliv_Maintenance-rapports`
     - `GITHUB_TOKEN` (Secret) : la clé de l'étape 2
4. **Limite contre le spam** (conseillé) : Storage & Databases > KV > Create namespace (`limites`), puis dans le
   Worker : Settings > Bindings > Add > KV namespace, nom de variable `LIMITES`, choisir `limites`. Cette liaison limite
   aussi les essais de mot de passe sur la page `/stats` (10 par heure et par adresse). Aucune adresse n'y est écrite en clair.
5. **Adresse du relais** : elle est affichée sur la page du Worker, par exemple
   `https://oliv-rapports.<compte>.workers.dev`. Elle va dans `$ReportRelay`
   (`src\95b-rapport-erreur.ps1`), avec `/rapport` à la fin.
6. **Être prévenu** : sur le dépôt des rapports, Watch > All activity : un e-mail à chaque nouveau rapport.

## Vérifier

Dans l'application : Paramètres > « Signaler un problème » > Envoyer. Le ticket apparaît dans le dépôt des rapports
et l'application affiche son numéro.

## Statistiques d'utilisation (une seule fois, environ 10 minutes)

Le même relais compte les postes qui utilisent l'application et les versions en service. Rien d'autre que la version
n'est envoyé ; le relais ne garde qu'une empreinte brouillée de l'adresse internet, valable pour une seule journée.
Tant que ces réglages ne sont pas faits, l'application échoue en silence (fichier journal seulement) et les rapports
« Signaler » continuent de fonctionner.

1. **Base de données** : dans dash.cloudflare.com, Storage & Databases > D1 SQL Database > Create database.
   Nom : `oliv-stats` (par exemple), Create. Il n'y a rien d'autre à faire : le relais crée lui-même la table.
2. **Liaison au relais** : Workers & Pages > le Worker `oliv-rapports` > Settings > Bindings > Add > D1 database.
   Nom de variable : `DB` (exactement, en majuscules), base : `oliv-stats`, Deploy.
3. **Sel secret** : une longue suite de caractères au hasard qui brouille les empreintes. Pour en obtenir une, ouvrir
   PowerShell et lancer (tirage cryptographique) :
   `$b = New-Object byte[] 48; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [Convert]::ToBase64String($b)`
   puis copier le résultat. Dans Settings > Variables and Secrets > Add : type *Secret*, nom `SEL_STATS`, valeur = cette
   chaîne. La garder en lieu sûr n'est pas nécessaire. La changer est à éviter en cours de journée : les postes déjà
   comptés ce jour-là seraient comptés une deuxième fois (si besoin, la changer juste après minuit UTC).
4. **Mot de passe de la page** : Add > type *Secret*, nom `STATS_MOT_DE_PASSE`, valeur = un mot de passe de votre choix
   (long, utilisé seulement ici).
5. **Nouveau code** : Edit code > remplacer tout le code par le contenu de `worker.js` (celui de cette version),
   Deploy.
6. **Voir les chiffres** : ouvrir `https://<adresse du relais>/stats` (la même adresse que pour les rapports, sans
   `/rapport`), soit aujourd'hui `https://oliv-rapports.olivier-wetzel.workers.dev/stats` (adresse lue dans
   `$ReportRelay`, `src\95b-rapport-erreur.ps1`). Le navigateur demande un nom d'utilisateur (n'importe lequel, par exemple `olivier`) et le mot de passe
   de l'étape 4. La page est vide tant qu'aucun poste n'est passé en 2.0.5 ou plus.

À savoir en lisant la page :

- Les chiffres sont **par jour** (jour UTC). Plusieurs postes derrière la même adresse internet (même box, même
  entreprise) le même jour comptent pour **un seul** : les chiffres sont exacts à un réseau près, plutôt sous-estimés.
  En IPv6, c'est le réseau du poste (préfixe /64) qui compte, pas son adresse complète : Windows la change au moins à
  chaque redémarrage, un poste redémarré dans la journée n'est ainsi compté qu'une fois.
- Un poste ne peut pas être reconnu d'un jour à l'autre (c'est voulu) : pas de total mensuel exact ni de nombre
  d'installations. Les versions sur 7 jours sont des « postes-jours ».
- Les lignes de plus de 400 jours sont supprimées automatiquement à l'ouverture de la page.
- Rien ne change pour les rapports : le relais, les réglages `DEPOT` et `GITHUB_TOKEN` et la liaison `LIMITES` restent
  tels quels.

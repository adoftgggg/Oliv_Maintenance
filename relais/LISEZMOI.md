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
   Worker : Settings > Bindings > Add > KV namespace, nom de variable `LIMITES`, choisir `limites`.
5. **Adresse du relais** : elle est affichée sur la page du Worker, par exemple
   `https://oliv-rapports.<compte>.workers.dev`. Elle va dans `$ReportRelay`
   (`src\95b-rapport-erreur.ps1`), avec `/rapport` à la fin.
6. **Être prévenu** : sur le dépôt des rapports, Watch > All activity : un e-mail à chaque nouveau rapport.

## Vérifier

Dans l'application : Paramètres > « Signaler un problème » > Envoyer. Le ticket apparaît dans le dépôt des rapports
et l'application affiche son numéro.

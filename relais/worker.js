// Relais des rapports d'erreur d'Oliv_Maintenance (Cloudflare Workers, offre gratuite).
// L'application envoie un rapport anonymisé (POST JSON) ; le relais crée un ticket dans le dépôt GitHub des rapports avec
// la clé gardée ici (secret GITHUB_TOKEN), jamais dans l'exe. L'utilisateur n'a besoin d'aucun compte.
// Réglages du Worker (Settings > Variables and Secrets) :
//   GITHUB_TOKEN (secret) : clé GitHub « fine-grained » limitée au dépôt des rapports, droit Issues en lecture et écriture
//   DEPOT (texte)         : dépôt des rapports, par exemple « adoftgggg/Oliv_Maintenance-rapports » (privé conseillé)
// Liaison facultative (Settings > Bindings > KV namespace, nom LIMITES) : limite les envois contre le spam,
// 5 rapports par heure et par adresse, 50 par jour au total. Sans elle, aucune limite.
// Statistiques d'utilisation anonymes (POST /stat envoyé par l'application, page GET /stats pour le propriétaire) :
//   DB (liaison D1, nom DB)       : base des passages (une ligne par poste et par jour, empreinte brouillée)
//   SEL_STATS (secret)            : longue chaîne aléatoire qui brouille l'empreinte (la changer en cours de journée
//                                   compte deux fois les postes de ce jour-là : à éviter, sinon la changer juste après minuit UTC)
//   STATS_MOT_DE_PASSE (secret)   : mot de passe de la page /stats (nom d'utilisateur indifférent)
// Sans ces réglages, /stat et /stats répondent 503 ; /rapport n'est pas touché.

const MAX_TITRE = 150;
const MAX_TEXTE = 30000;
const PAR_HEURE_ET_ADRESSE = 5;
const PAR_JOUR = 50;
// corps d'un rapport : 30 000 caractères au plus, 4 octets par caractère, titre et JSON compris
const MAX_CORPS_RAPPORT = 200000;
// mots de passe faux acceptés par heure et par adresse sur /stats
const ESSAIS_PAR_HEURE = 10;

function reponse(etat, objet) {
  return new Response(JSON.stringify(objet), { status: etat, headers: { 'Content-Type': 'application/json; charset=utf-8' } });
}

async function compter(kv, cle, max, duree) {
  const n = parseInt((await kv.get(cle)) || '0', 10);
  if (n >= max) return false;
  await kv.put(cle, String(n + 1), { expirationTtl: duree });
  return true;
}

// Corps lu au plus jusqu'à « max » octets : null au-delà. Taille annoncée contrôlée d'abord, puis taille réelle bloc par
// bloc (avant : tout était lu en mémoire avant le contrôle).
async function lireCorps(requete, max) {
  if (parseInt(requete.headers.get('Content-Length') || '0', 10) > max) return null;
  if (!requete.body) return new Uint8Array(0);
  const lecteur = requete.body.getReader();
  const blocs = [];
  let total = 0;
  for (;;) {
    const { done, value } = await lecteur.read();
    if (done) break;
    total += value.byteLength;
    if (total > max) { await lecteur.cancel(); return null; }
    blocs.push(value);
  }
  const tout = new Uint8Array(total);
  let ici = 0;
  for (const b of blocs) { tout.set(b, ici); ici += b.byteLength; }
  return tout;
}

// Clé de limite d'une adresse : brouillée (jamais d'adresse en clair dans KV) et réduite au réseau en IPv6 (une adresse
// complète change à volonté : la limite était contournable).
async function cleAdresse(requete, env, usage) {
  const ip = adresseEmpreinte(requete.headers.get('CF-Connecting-IP') || 'inconnue');
  const heure = new Date().toISOString().slice(0, 13);
  const secret = env.SEL_STATS || env.GITHUB_TOKEN || env.STATS_MOT_DE_PASSE || '';
  return `${usage}:${(await empreinteSha256(`${secret}|${usage}|${heure}|${ip}`)).slice(0, 32)}`;
}

// Route POST /rapport
async function traiterRapport(requete, env) {
    if (!env.GITHUB_TOKEN || !env.DEPOT) return reponse(503, { ok: false, erreur: 'relais non configuré' });

    let r;
    // texte en UTF-8 ; sinon (envoi de Windows PowerShell 5.1 sans conversion : ISO-8859-1) chaque octet lu comme un
    // caractère ISO-8859-1, pour que les accents restent lisibles (sans dépendre des encodages proposés par TextDecoder)
    try {
      const octets = await lireCorps(requete, MAX_CORPS_RAPPORT);
      if (!octets) return reponse(413, { ok: false, erreur: 'rapport trop volumineux' });
      let brut;
      try { brut = new TextDecoder('utf-8', { fatal: true }).decode(octets); }
      catch { brut = Array.from(octets, (o) => String.fromCharCode(o)).join(''); }
      r = JSON.parse(brut);
    } catch { return reponse(400, { ok: false, erreur: 'rapport illisible' }); }
    if (!r || r.app !== 'Oliv_Maintenance' || typeof r.titre !== 'string' || typeof r.texte !== 'string') {
      return reponse(400, { ok: false, erreur: 'rapport invalide' });
    }
    const titre = r.titre.trim().slice(0, MAX_TITRE);
    const texte = r.texte.slice(0, MAX_TEXTE);
    const version = String(r.version || '').replace(/[^0-9A-Za-z.-]/g, '').slice(0, 20);
    if (!titre || !texte) return reponse(400, { ok: false, erreur: 'rapport vide' });

    if (env.LIMITES) {
      const jour = new Date().toISOString().slice(0, 10);
      if (!(await compter(env.LIMITES, await cleAdresse(requete, env, 'rapport'), PAR_HEURE_ET_ADRESSE, 3700))) return reponse(429, { ok: false, erreur: 'trop d\'envois, réessayer dans une heure' });
      if (!(await compter(env.LIMITES, `jour:${jour}`, PAR_JOUR, 90000))) return reponse(429, { ok: false, erreur: 'trop de rapports aujourd\'hui, réessayer demain' });
    }

    const gh = await fetch(`https://api.github.com/repos/${env.DEPOT}/issues`, {
      method: 'POST',
      headers: {
        'Authorization': `Bearer ${env.GITHUB_TOKEN}`,
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'Oliv_Maintenance-relais',
      },
      body: JSON.stringify({ title: version ? `[${version}] ${titre}` : titre, body: texte }),
    });
    if (!gh.ok) return reponse(502, { ok: false, erreur: `GitHub a refusé le ticket (${gh.status})` });
    const ticket = await gh.json();
    return reponse(200, { ok: true, numero: ticket.number });
}

// ---------------------------------------------------------------------------------------------------------------------
// Statistiques d'utilisation anonymes
// ---------------------------------------------------------------------------------------------------------------------

const MAX_CORPS_STAT = 1024;
const CONSERVATION_JOURS = 400;
let schemaCree = false;

// Jour UTC au format AAAA-MM-JJ, décalé de « decalage » jours vers le passé.
function jourUtc(decalage) {
  return new Date(Date.now() - decalage * 86400000).toISOString().slice(0, 10);
}

// Crée la table et l'index s'ils n'existent pas (une seule fois par instance du Worker ; refait si la création échoue).
async function preparerSchema(db) {
  if (schemaCree) return;
  await db.batch([
    db.prepare('CREATE TABLE IF NOT EXISTS pings (empreinte TEXT NOT NULL, jour TEXT NOT NULL, version TEXT NOT NULL, PRIMARY KEY (empreinte, jour))'),
    db.prepare('CREATE INDEX IF NOT EXISTS pings_jour ON pings (jour)'),
  ]);
  schemaCree = true;
}

async function empreinteSha256(texte) {
  const resume = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(texte));
  return Array.from(new Uint8Array(resume), (o) => o.toString(16).padStart(2, '0')).join('');
}

// Adresse retenue pour l'empreinte : IPv4 telle quelle ; IPv6 réduite à son préfixe /64 (le réseau du poste). Windows
// change d'adresse IPv6 temporaire (64 bits de droite tirés au hasard) au moins à chaque redémarrage : l'adresse complète
// faisait compter deux fois un poste redémarré dans la journée. « :: » développé avant la coupe (2001:db8::1 et
// 2001:0db8:0:0:0:0:0:1 donnent le même préfixe) ; IPv4 dans IPv6 (::ffff:192.0.2.1) : l'adresse IPv4 elle-même.
// Adresse illisible : gardée telle quelle. Écrit sans syntaxe récente (vérifiable par le moteur JScript de Windows).
function adresseEmpreinte(ip) {
  var a = String(ip).replace(/^\s+|\s+$/g, '').toLowerCase();
  if (a.indexOf(':') < 0) return a;
  var zone = a.indexOf('%');
  if (zone >= 0) a = a.slice(0, zone);
  // IPv4 écrite en fin d'adresse IPv6 : remplacée par ses deux groupes de 16 bits
  var m = /^(.*:)(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(a);
  if (m) {
    var o = [parseInt(m[2], 10), parseInt(m[3], 10), parseInt(m[4], 10), parseInt(m[5], 10)];
    for (var k = 0; k < 4; k++) { if (o[k] > 255) return a; }
    a = m[1] + ((o[0] << 8) | o[1]).toString(16) + ':' + ((o[2] << 8) | o[3]).toString(16);
  }
  var moities = a.split('::');
  if (moities.length > 2) return a;
  var gauche = moities[0] ? moities[0].split(':') : [];
  var droite = (moities.length === 2 && moities[1]) ? moities[1].split(':') : [];
  var groupes = gauche.slice(0);
  if (moities.length === 1) {
    if (groupes.length !== 8) return a;
  } else {
    var manque = 8 - gauche.length - droite.length;
    if (manque < 1) return a;
    for (var z = 0; z < manque; z++) groupes.push('0');
    groupes = groupes.concat(droite);
  }
  for (var i = 0; i < 8; i++) {
    if (!/^[0-9a-f]{1,4}$/.test(groupes[i])) return a;
    groupes[i] = parseInt(groupes[i], 16);
  }
  if (groupes[0] === 0 && groupes[1] === 0 && groupes[2] === 0 && groupes[3] === 0 && groupes[4] === 0 && groupes[5] === 0xffff) {
    return [groupes[6] >> 8, groupes[6] & 255, groupes[7] >> 8, groupes[7] & 255].join('.');
  }
  var prefixe = [];
  for (var j = 0; j < 4; j++) prefixe.push(groupes[j].toString(16));
  return prefixe.join(':') + '::/64';
}

// POST /stat : { "app": "Oliv_Maintenance", "version": "x.y.z" } ; compte un poste actif pour la journée.
async function traiterStat(requete, env) {
  if (!env.DB || !env.SEL_STATS) return reponse(503, { ok: false, erreur: 'relais non configuré' });
  // l'application envoie toujours ce User-Agent : refuser le reste avant tout calcul ou écriture (sinon un User-Agent
  // différent à chaque envoi créerait autant de « postes » depuis une même adresse)
  if (requete.headers.get('User-Agent') !== 'Oliv_Maintenance') return reponse(400, { ok: false, erreur: 'statistique invalide' });

  let r;
  try {
    const octets = await lireCorps(requete, MAX_CORPS_STAT);
    if (!octets) return reponse(400, { ok: false, erreur: 'statistique invalide' });
    r = JSON.parse(new TextDecoder('utf-8').decode(octets));
  } catch { return reponse(400, { ok: false, erreur: 'statistique illisible' }); }
  if (!r || r.app !== 'Oliv_Maintenance' || typeof r.version !== 'string' || !/^\d{1,4}\.\d{1,4}\.\d{1,4}(-beta\.\d{1,4})?$/.test(r.version)) {
    return reponse(400, { ok: false, erreur: 'statistique invalide' });
  }

  const jour = jourUtc(0);
  const ip = requete.headers.get('CF-Connecting-IP') || 'inconnue';
  // empreinte brouillée par le sel secret et le jour : adresse jamais stockée en clair, empreinte différente chaque jour. Le
  // propriétaire du sel pourrait encore vérifier une adresse donnée : ce sont des données pseudonymes, pas anonymes (le User-Agent, fixe, n'y entre plus : il n'ajouterait rien). IPv6 : préfixe /64 seulement (adresseEmpreinte ; avant :
  // adresse complète, un poste redémarré dans la journée comptait deux fois)
  const empreinte = (await empreinteSha256(`${env.SEL_STATS}|${jour}|${adresseEmpreinte(ip)}`)).slice(0, 32);
  try {
    await preparerSchema(env.DB);
    await env.DB.prepare('INSERT INTO pings (empreinte, jour, version) VALUES (?1, ?2, ?3) ON CONFLICT (empreinte, jour) DO UPDATE SET version = excluded.version')
      .bind(empreinte, jour, r.version).run();
  } catch { return reponse(500, { ok: false, erreur: 'enregistrement impossible' }); }
  return reponse(200, { ok: true });
}

function echapperHtml(valeur) {
  return String(valeur).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', '\'': '&#39;' }[c]));
}

// Comparaison en temps constant : on compare les empreintes SHA-256 des deux textes, octet par octet sans arrêt anticipé.
async function memeTexte(a, b) {
  const [ha, hb] = await Promise.all([a, b].map((t) => crypto.subtle.digest('SHA-256', new TextEncoder().encode(t))));
  const x = new Uint8Array(ha);
  const y = new Uint8Array(hb);
  let diff = 0;
  for (let i = 0; i < x.length; i++) diff |= x[i] ^ y[i];
  return diff === 0;
}

// Mots de passe possibles de l'en-tête « Authorization: Basic ... » (le nom d'utilisateur est ignoré) : lu en UTF-8
// (Chrome, Edge, Firefox récent) et en Latin-1 (anciens navigateurs : accents envoyés autrement) ; [] si absent ou
// illisible
function motsDePasseBasic(requete) {
  const entete = requete.headers.get('Authorization') || '';
  if (!/^Basic /i.test(entete)) return [];
  let binaire;
  try { binaire = atob(entete.slice(6).trim()); } catch { return []; }
  const lus = [];
  try { lus.push(new TextDecoder('utf-8', { fatal: true }).decode(Uint8Array.from(binaire, (c) => c.charCodeAt(0)))); } catch { /* pas de l'UTF-8 */ }
  lus.push(binaire);
  return lus.filter((t) => t.indexOf(':') >= 0).map((t) => t.slice(t.indexOf(':') + 1));
}

// Comparaison de versions « 2.0.10 » > « 2.0.9 » (segments numériques comparés comme des nombres), la plus récente d'abord.
function comparerVersions(a, b) {
  const pa = a.split(/[.-]/);
  const pb = b.split(/[.-]/);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) {
    const sa = pa[i] || '0';
    const sb = pb[i] || '0';
    const na = /^[0-9]+$/.test(sa) ? parseInt(sa, 10) : -1;
    const nb = /^[0-9]+$/.test(sb) ? parseInt(sb, 10) : -1;
    if (na !== nb) return nb - na;
    if (na < 0 && sa !== sb) return sa < sb ? 1 : -1;
  }
  return 0;
}

function moyenne(valeurs) {
  return valeurs.length ? valeurs.reduce((t, v) => t + v, 0) / valeurs.length : 0;
}

function formaterMoyenne(x) {
  return (Math.round(x * 10) / 10).toString().replace('.', ',');
}

// date courte en français (« lun. 22 déc. ») d'un jour UTC « AAAA-MM-JJ » ; noms écrits ici plutôt que par Intl
const JOURS_SEMAINE = ['dim.', 'lun.', 'mar.', 'mer.', 'jeu.', 'ven.', 'sam.'];
const MOIS = ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'];
function dateCourte(jour, avecJour = true) {
  const d = new Date(`${jour}T00:00:00Z`);
  return `${avecJour ? JOURS_SEMAINE[d.getUTCDay()] + ' ' : ''}${d.getUTCDate()} ${MOIS[d.getUTCMonth()]}`;
}

// graduation « ronde » de l'axe vertical (1, 2, 5 x 10^k) au-dessus du maximum, 2 intervalles
function maxiRond(maxi) {
  const brut = Math.max(2, maxi) / 2;
  const p = Math.pow(10, Math.floor(Math.log10(brut)));
  const pas = [1, 2, 5, 10].map((m) => m * p).find((s) => s >= brut);
  return pas * 2;
}

// Graphique SVG des postes actifs par jour (30 jours, du plus ancien à gauche à aujourd'hui à droite) : barres fines
// arrondies en haut, posées sur l'axe, grille discrète, valeur affichée sur le maximum seulement, zone de survol par jour
// (infobulle, script de la page). Jour en cours plus clair : journée partielle.
function graphiqueJours(jours) {
  const L = 720, H = 230, g = 34, d = 8, h = 18, b = 30;
  const lp = L - g - d, hp = H - h - b;
  const serie = jours.slice().reverse();
  const top = maxiRond(Math.max(0, ...serie.map((x) => x.n)));
  const pas = lp / serie.length, larg = Math.max(4, pas - 6);
  const y = (n) => h + hp - (n / top) * hp;
  let s = `<svg viewBox="0 0 ${L} ${H}" role="img" aria-label="Postes actifs par jour sur 30 jours">`;
  for (const v of [0, top / 2, top]) {
    s += `<line class="grille${v === 0 ? ' base' : ''}" x1="${g}" x2="${L - d}" y1="${y(v)}" y2="${y(v)}"/>`
      + `<text class="axe" x="${g - 8}" y="${y(v) + 4}" text-anchor="end">${v}</text>`;
  }
  const iMax = serie.reduce((m, x, i) => (x.n >= serie[m].n ? i : m), 0);
  serie.forEach((x, i) => {
    const cx = g + pas * i + pas / 2, x0 = cx - larg / 2, yb = y(0), yt = y(x.n), r = Math.min(4, (yb - yt) / 2);
    const enCours = i === serie.length - 1;
    if (x.n > 0) {
      s += `<path class="barre${enCours ? ' partielle' : ''}" d="M${x0},${yb} V${yt + r} Q${x0},${yt} ${x0 + r},${yt} H${x0 + larg - r} Q${x0 + larg},${yt} ${x0 + larg},${yt + r} V${yb} Z"/>`;
    }
    if (i === iMax && x.n > 0) s += `<text class="valeur" x="${cx}" y="${yt - 6}" text-anchor="middle">${x.n}</text>`;
    if ((serie.length - 1 - i) % 7 === 0) {
      s += `<text class="axe" x="${cx}" y="${H - 10}" text-anchor="middle">${enCours ? 'auj.' : dateCourte(x.jour, false)}</text>`;
    }
    s += `<rect class="cible" x="${g + pas * i}" y="${h}" width="${pas}" height="${hp}" data-j="${echapperHtml(dateCourte(x.jour))}${enCours ? ' (en cours)' : ''}" data-n="${x.n}"/>`;
  });
  return `${s}</svg>`;
}

// Versions en service : une ligne par version, de la plus récente à la plus ancienne, barre proportionnelle au nombre de
// postes, part en pourcentage ; la dernière version porte une étiquette « dernière » et sa barre est en couleur (les autres
// en gris : à mettre à jour)
function barresVersions(lignes, derniere) {
  const tri = lignes.slice().sort((p, q) => comparerVersions(p.version, q.version));
  if (!tri.length) return '<p class="vide">Aucun poste compté sur cette période.</p>';
  const total = tri.reduce((t, l) => t + l.n, 0);
  const maxi = Math.max(1, ...tri.map((l) => l.n));
  return '<div class="versions">' + tri.map((l) => {
    const recente = l.version === derniere;
    const part = Math.round((l.n / total) * 100);
    return `<div class="ligne"><span class="nom">${echapperHtml(l.version)}${recente ? ' <span class="pastille">dernière</span>' : ''}</span>`
      + `<span class="piste"><span class="remplie${recente ? '' : ' ancienne'}" style="width:${Math.max(1, Math.round((l.n / maxi) * 100))}%"></span></span>`
      + `<span class="chiffre">${echapperHtml(l.n)}<span class="part"> · ${part} %</span></span></div>`;
  }).join('') + '</div>';
}

// GET /stats : page réservée au propriétaire (authentification HTTP Basic).
async function pageStats(requete, env) {
  if (!env.DB || !env.STATS_MOT_DE_PASSE) return reponse(503, { ok: false, erreur: 'relais non configuré' });
  // espaces et retours à la ligne en début et en fin ignorés des deux côtés (souvent collés avec le secret dans Cloudflare)
  const attendu = String(env.STATS_MOT_DE_PASSE).trim();
  // essais limités par adresse (mot de passe deviné par essais répétés) ; seuls les mots de passe faux comptent
  const cle = env.LIMITES ? await cleAdresse(requete, env, 'stats') : '';
  if (cle && parseInt((await env.LIMITES.get(cle)) || '0', 10) >= ESSAIS_PAR_HEURE) {
    return new Response('Trop d\'essais, réessayer dans une heure.', { status: 429, headers: { 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' } });
  }
  let accepte = false;
  for (const fourni of motsDePasseBasic(requete)) { if (await memeTexte(fourni.trim(), attendu)) accepte = true; }
  if (!accepte) {
    // première visite du navigateur, sans mot de passe : pas un essai
    if (cle && requete.headers.get('Authorization')) await compter(env.LIMITES, cle, ESSAIS_PAR_HEURE, 3700);
    return new Response('Authentification requise.', {
      status: 401,
      headers: { 'WWW-Authenticate': 'Basic realm="stats"', 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' },
    });
  }

  let jours, aujourdhui, versionsJour, versionsSemaine;
  try {
    await preparerSchema(env.DB);
    const j0 = jourUtc(0);
    // purge : les lignes de plus de 400 jours sont supprimées à chaque affichage
    await env.DB.prepare('DELETE FROM pings WHERE jour < ?1').bind(jourUtc(CONSERVATION_JOURS)).run();
    // postes actifs par jour sur les 30 derniers jours (les jours sans ligne valent 0)
    const parJour = await env.DB.prepare('SELECT jour, COUNT(*) AS n FROM pings WHERE jour >= ?1 GROUP BY jour').bind(jourUtc(29)).all();
    const table = {};
    for (const l of parJour.results || []) table[l.jour] = l.n;
    jours = [];
    for (let d = 0; d < 30; d++) { const j = jourUtc(d); jours.push({ jour: j, n: table[j] || 0 }); }
    aujourdhui = table[j0] || 0;
    // versions : aujourd'hui, puis les 7 derniers jours (un poste compte une fois par jour où il est venu)
    versionsJour = (await env.DB.prepare('SELECT version, COUNT(*) AS n FROM pings WHERE jour = ?1 GROUP BY version').bind(j0).all()).results || [];
    versionsSemaine = (await env.DB.prepare('SELECT version, COUNT(*) AS n FROM pings WHERE jour >= ?1 GROUP BY version').bind(jourUtc(6)).all()).results || [];
  } catch { return reponse(500, { ok: false, erreur: 'lecture impossible' }); }

  const n7 = jours.slice(0, 7).map((x) => x.n);
  const n30 = jours.map((x) => x.n);
  const hier = jours[1].n;
  const jMax = jours.reduce((m, x) => (x.n > m.n ? x : m), jours[0]);
  // dernière version : la plus récente vue sur 7 jours ; part des postes du jour qui l'utilisent
  const toutes = versionsSemaine.concat(versionsJour).map((l) => l.version).sort(comparerVersions);
  const derniere = toutes.length ? toutes[0] : null;
  const nDerniere = (versionsJour.find((l) => l.version === derniere) || { n: 0 }).n;
  const aJour = aujourdhui ? `${Math.round((nDerniere / aujourdhui) * 100)} %` : '—';
  const vide = !n30.some((n) => n > 0);
  const heure = new Date().toISOString().slice(11, 16);
  const lignesTableau = jours.map((x, i) => `<tr><td>${echapperHtml(dateCourte(x.jour))}${i === 0 ? ' (en cours)' : ''}</td><td class="n">${echapperHtml(x.n)}</td></tr>`).join('');

  const html = `<!DOCTYPE html>
<html lang="fr"><head><meta charset="utf-8"><meta name="robots" content="noindex">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Oliv_Maintenance · Statistiques</title>
<style>
:root { color-scheme: light; --fond: #f4f5f7; --carte: #ffffff; --trait: #e3e5e8; --texte: #191919; --doux: #666666;
  --serie: #257de0; --serie-claire: #84b9f3; --neutre: #b8bcc2; --pastille: #e5f0fc; --pastille-texte: #1757ac; --ombre: 0 1px 2px rgba(0,0,0,.06), 0 2px 8px rgba(0,0,0,.04); }
@media (prefers-color-scheme: dark) {
  :root { color-scheme: dark; --fond: #111214; --carte: #191919; --trait: #2c2e31; --texte: #efefef; --doux: #9c9c9c;
    --serie: #338ced; --serie-claire: #1757ac; --neutre: #4a4d52; --pastille: #16304f; --pastille-texte: #9dc8f7; --ombre: none; }
}
* { box-sizing: border-box; }
body { margin: 0; background: var(--fond); color: var(--texte); font: 15px/1.45 "Segoe UI", system-ui, Arial, sans-serif; }
main { max-width: 1040px; margin: 0 auto; padding: 28px 20px 40px; }
header { display: flex; align-items: flex-end; justify-content: space-between; gap: 16px; flex-wrap: wrap; margin-bottom: 22px; }
.app { font-size: 13px; color: var(--doux); letter-spacing: .02em; }
h1 { font-size: 26px; font-weight: 600; margin: 2px 0 0; }
.maj { display: flex; align-items: center; gap: 12px; color: var(--doux); font-size: 13px; }
button { font: inherit; font-size: 13px; color: var(--texte); background: var(--carte); border: 1px solid var(--trait); border-radius: 8px; padding: 6px 14px; cursor: pointer; }
button:hover { border-color: var(--serie); }
button:disabled { color: var(--doux); cursor: default; }
.tuiles { display: grid; grid-template-columns: repeat(4, 1fr); gap: 14px; margin-bottom: 14px; }
.carte { background: var(--carte); border: 1px solid var(--trait); border-radius: 12px; box-shadow: var(--ombre); padding: 18px 20px; }
.tuile .titre { font-size: 13px; color: var(--doux); }
.tuile .chiffre-cle { font-size: 34px; font-weight: 600; line-height: 1.15; margin: 6px 0 4px; font-variant-numeric: tabular-nums; }
.tuile .sous { font-size: 13px; color: var(--doux); }
h2 { font-size: 15px; font-weight: 600; margin: 0 0 14px; }
h2 .doux { font-weight: 400; color: var(--doux); }
.graphique { position: relative; }
svg { display: block; width: 100%; height: auto; }
.grille { stroke: var(--trait); stroke-width: 1; } .grille.base { stroke: var(--neutre); }
.axe { fill: var(--doux); font-size: 11px; font-variant-numeric: tabular-nums; }
.valeur { fill: var(--texte); font-size: 12px; font-weight: 600; }
.barre { fill: var(--serie); } .barre.partielle { fill: var(--serie-claire); }
.cible { fill: transparent; cursor: default; }
.cible:hover { fill: var(--texte); fill-opacity: .05; }
.bulle { position: absolute; pointer-events: none; background: var(--carte); border: 1px solid var(--trait); border-radius: 8px; box-shadow: 0 4px 14px rgba(0,0,0,.14);
  padding: 6px 10px; font-size: 13px; white-space: nowrap; transform: translate(-50%, -100%); display: none; }
.bulle b { font-variant-numeric: tabular-nums; }
.vide { color: var(--doux); margin: 8px 0; }
.colonnes { display: grid; grid-template-columns: 1fr 1fr; gap: 14px; margin-top: 14px; }
.versions .ligne { display: grid; grid-template-columns: 9.5em 1fr 6.5em; align-items: center; gap: 12px; padding: 5px 0; }
.versions .nom { font-variant-numeric: tabular-nums; white-space: nowrap; }
.pastille { font-size: 11px; background: var(--pastille); color: var(--pastille-texte); border-radius: 999px; padding: 1px 7px; margin-left: 4px; }
.piste { height: 10px; border-radius: 0 4px 4px 0; }
.remplie { display: block; height: 10px; background: var(--serie); border-radius: 0 4px 4px 0; }
.remplie.ancienne { background: var(--neutre); }
.chiffre { text-align: right; font-variant-numeric: tabular-nums; } .part { color: var(--doux); }
details { margin-top: 12px; } summary { cursor: pointer; color: var(--doux); font-size: 13px; }
table { border-collapse: collapse; margin-top: 8px; min-width: 260px; font-variant-numeric: tabular-nums; }
td { padding: 4px 12px 4px 0; border-bottom: 1px solid var(--trait); } td.n { text-align: right; }
.note { margin-top: 14px; font-size: 13px; color: var(--doux); }
.note p { margin: 0 0 6px; }
@media (max-width: 820px) { .tuiles { grid-template-columns: 1fr 1fr; } .colonnes { grid-template-columns: 1fr; } }
</style></head><body><main>
<header>
  <div><div class="app">Oliv_Maintenance</div><h1>Statistiques d'utilisation</h1></div>
  <div class="maj"><span>Données de ${heure} UTC</span><button id="actualiser" type="button">Actualiser</button></div>
</header>
<section class="tuiles">
  <div class="carte tuile"><div class="titre">Postes actifs aujourd'hui</div><div class="chiffre-cle">${echapperHtml(aujourdhui)}</div><div class="sous">journée en cours · hier : ${echapperHtml(hier)}</div></div>
  <div class="carte tuile"><div class="titre">Moyenne par jour · 7 jours</div><div class="chiffre-cle">${formaterMoyenne(moyenne(n7))}</div><div class="sous">maximum : ${Math.max(0, ...n7)}</div></div>
  <div class="carte tuile"><div class="titre">Moyenne par jour · 30 jours</div><div class="chiffre-cle">${formaterMoyenne(moyenne(n30))}</div><div class="sous">maximum : ${echapperHtml(jMax.n)}${jMax.n ? ' le ' + echapperHtml(dateCourte(jMax.jour)) : ''}</div></div>
  <div class="carte tuile"><div class="titre">À jour aujourd'hui</div><div class="chiffre-cle">${aJour}</div><div class="sous">${derniere ? `${echapperHtml(nDerniere)} sur ${echapperHtml(aujourdhui)} en ${echapperHtml(derniere)}` : 'aucune version vue'}</div></div>
</section>
<section class="carte">
  <h2>Postes actifs par jour <span class="doux">· 30 derniers jours</span></h2>
  ${vide ? '<p class="vide">Aucun poste compté pour l\'instant : la page se remplit dès qu\'un poste en version 2.0.5 ou plus démarre l\'application.</p>' : `<div class="graphique">${graphiqueJours(jours)}<div class="bulle" id="bulle"></div></div>`}
  <details><summary>Voir les chiffres jour par jour</summary><table>${lignesTableau}</table></details>
</section>
<section class="colonnes">
  <div class="carte"><h2>Versions aujourd'hui <span class="doux">· postes</span></h2>${barresVersions(versionsJour, derniere)}</div>
  <div class="carte"><h2>Versions sur 7 jours <span class="doux">· postes-jours</span></h2>${barresVersions(versionsSemaine, derniere)}</div>
</section>
<div class="note">
  <p>Jours UTC. Plusieurs postes derrière la même adresse internet le même jour (en IPv6 : le même réseau /64) comptent pour un seul : chiffres plutôt sous-estimés.</p>
  <p>Un poste n'est pas reconnaissable d'un jour à l'autre (voulu) : pas de total mensuel ; sur 7 jours, un poste présent chaque jour compte 7 fois. Le jour en cours est partiel et entre dans les moyennes. Données effacées au bout de 400 jours.</p>
</div>
</main>
<script>
(function () {
  var b = document.getElementById('actualiser');
  b.addEventListener('click', function () { b.disabled = true; b.textContent = 'Actualisation...'; location.reload(); });
  var bulle = document.getElementById('bulle');
  if (!bulle) return;
  var zone = bulle.parentNode;
  Array.prototype.forEach.call(zone.querySelectorAll('.cible'), function (c) {
    c.addEventListener('mouseenter', function () {
      var n = +c.getAttribute('data-n');
      bulle.innerHTML = '';
      var t = document.createElement('div'); t.textContent = c.getAttribute('data-j');
      var v = document.createElement('b'); v.textContent = n + (n > 1 ? ' postes' : ' poste');
      bulle.appendChild(t); bulle.appendChild(v);
      var r = c.getBoundingClientRect(), z = zone.getBoundingClientRect();
      var x = Math.min(Math.max(r.left - z.left + r.width / 2, 60), z.width - 60);
      bulle.style.left = x + 'px'; bulle.style.top = (r.top - z.top + 8) + 'px'; bulle.style.display = 'block';
    });
    c.addEventListener('mouseleave', function () { bulle.style.display = 'none'; });
  });
})();
</script>
</body></html>`;
  return new Response(html, { status: 200, headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store', 'X-Robots-Tag': 'noindex' } });
}

export default {
  async fetch(requete, env) {
    const chemin = new URL(requete.url).pathname;
    if (requete.method === 'POST' && chemin === '/rapport') return traiterRapport(requete, env);
    if (requete.method === 'POST' && chemin === '/stat') return traiterStat(requete, env);
    if (requete.method === 'GET' && chemin === '/stats') return pageStats(requete, env);
    return reponse(404, { ok: false, erreur: 'introuvable' });
  },
};

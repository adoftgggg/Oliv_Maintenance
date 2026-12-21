// Relais des rapports d'erreur d'Oliv_Maintenance (Cloudflare Workers, offre gratuite).
// L'application envoie un rapport anonymisé (POST JSON) ; le relais crée un ticket dans le dépôt GitHub des rapports avec
// la clé gardée ici (secret GITHUB_TOKEN), jamais dans l'exe. L'utilisateur n'a besoin d'aucun compte.
// Réglages du Worker (Settings > Variables and Secrets) :
//   GITHUB_TOKEN (secret) : clé GitHub « fine-grained » limitée au dépôt des rapports, droit Issues en lecture et écriture
//   DEPOT (texte)         : dépôt des rapports, par exemple « adoftgggg/Oliv_Maintenance-rapports » (privé conseillé)
// Liaison facultative (Settings > Bindings > KV namespace, nom LIMITES) : limite les envois contre le spam,
// 5 rapports par heure et par adresse, 50 par jour au total. Sans elle, aucune limite.

const MAX_TITRE = 150;
const MAX_TEXTE = 30000;
const PAR_HEURE_ET_ADRESSE = 5;
const PAR_JOUR = 50;

function reponse(etat, objet) {
  return new Response(JSON.stringify(objet), { status: etat, headers: { 'Content-Type': 'application/json; charset=utf-8' } });
}

async function compter(kv, cle, max, duree) {
  const n = parseInt((await kv.get(cle)) || '0', 10);
  if (n >= max) return false;
  await kv.put(cle, String(n + 1), { expirationTtl: duree });
  return true;
}

export default {
  async fetch(requete, env) {
    const url = new URL(requete.url);
    if (requete.method !== 'POST' || url.pathname !== '/rapport') return reponse(404, { ok: false, erreur: 'introuvable' });
    if (!env.GITHUB_TOKEN || !env.DEPOT) return reponse(503, { ok: false, erreur: 'relais non configuré' });

    let r;
    // texte en UTF-8 ; sinon (envoi de Windows PowerShell 5.1 sans conversion : ISO-8859-1) chaque octet lu comme un
    // caractère ISO-8859-1, pour que les accents restent lisibles (sans dépendre des encodages proposés par TextDecoder)
    try {
      const octets = await requete.arrayBuffer();
      let brut;
      try { brut = new TextDecoder('utf-8', { fatal: true }).decode(octets); }
      catch { brut = Array.from(new Uint8Array(octets), (o) => String.fromCharCode(o)).join(''); }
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
      const ip = requete.headers.get('CF-Connecting-IP') || 'inconnue';
      const heure = new Date().toISOString().slice(0, 13);
      const jour = heure.slice(0, 10);
      if (!(await compter(env.LIMITES, `ip:${ip}:${heure}`, PAR_HEURE_ET_ADRESSE, 3700))) return reponse(429, { ok: false, erreur: 'trop d\'envois, réessayer dans une heure' });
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
  },
};

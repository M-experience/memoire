// Fonction « claude » de Memoire : relaie les appels à l'API Anthropic,
// garde la clé côté serveur, applique le budget annuel de chaque utilisateur
// et enregistre la consommation (jetons et coût) dans ai_usage.
import { createClient } from "jsr:@supabase/supabase-js@2";

const PRICE: Record<string, [number, number]> = {
  "claude-haiku-5-5": [0.10, 0.50],
  "claude-sonnet-5-5": [2, 10],
  "claude-opus-5-5": [4, 20],
};
const TASKS = new Set(["kw", "tr", "ev", "plan", "reform", "methode", "planmem", "axes", "web"]);
const MAX_TOKENS = 6000;

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

function cost(model: string, i: number, o: number) {
  const p = PRICE[model] ?? PRICE["claude-sonnet-5-5"];
  const mult = model === "claude-haiku-5-5" && i > 100000 ? 5 : 1;
  return ((i * p[0] + o * p[1]) * mult) / 1e6;
}

// année universitaire : à partir du 1er septembre
function yearStart() {
  const d = new Date();
  const y = d.getUTCMonth() >= 8 ? d.getUTCFullYear() : d.getUTCFullYear() - 1;
  return new Date(Date.UTC(y, 8, 1)).toISOString();
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { error: { message: "Méthode non autorisée" } });

  const url = Deno.env.get("SUPABASE_URL")!;
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
  if (!apiKey) return json(500, { error: { message: "Clé Anthropic non configurée sur le serveur (secret ANTHROPIC_API_KEY)." } });

  const admin = createClient(url, service, { auth: { persistSession: false } });
  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const { data: u, error: ue } = await admin.auth.getUser(token);
  if (ue || !u?.user) return json(401, { error: { message: "Session invalide : reconnectez-vous." } });
  const uid = u.user.id;

  const { data: prof } = await admin.from("profiles").select("role, active, ai_budget_usd, trial_until").eq("id", uid).single();
  if (!prof?.active) return json(403, { error: { message: "Compte non activé : demandez l'accès à l'administrateur." } });
  if (prof.trial_until && new Date(prof.trial_until) <= new Date()) return json(403, { error: { message: "Votre accès d'essai est terminé : contactez l'administrateur." } });

  let body: any;
  try { body = await req.json(); } catch { return json(400, { error: { message: "Requête invalide" } }); }
  const model = PRICE[body.model] ? body.model : "claude-haiku-5-5";
  const task = TASKS.has(body.task) ? body.task : "kw";
  const messages = Array.isArray(body.messages) ? body.messages.slice(0, 4) : null;
  if (!messages?.length) return json(400, { error: { message: "Requête invalide" } });
  const memoire_id = typeof body.memoire_id === "string" ? body.memoire_id : null;

  // budget annuel (les administrateurs n'ont pas de plafond)
  let spent = 0;
  if (prof.role !== "admin") {
    const { data: rows } = await admin.from("ai_usage").select("cost_usd").eq("user_id", uid).gte("created_at", yearStart());
    spent = (rows || []).reduce((a: number, r: any) => a + Number(r.cost_usd), 0);
    if (spent >= Number(prof.ai_budget_usd)) {
      return json(429, { error: { message: `Budget IA de l'année atteint (${Number(prof.ai_budget_usd).toFixed(2)} $). Demandez une rallonge à l'administrateur.`, code: "budget" } });
    }
  }

  // sortie structurée : JSON conforme à un schéma imposé par l'API (output_config.format)
  const payload: any = { model, max_tokens: Math.min(Number(body.max_tokens) || 2000, MAX_TOKENS), messages };
  const schema = body.schema;
  if (schema && typeof schema === "object" && JSON.stringify(schema).length < 20000) {
    payload.output_config = { format: { type: "json_schema", schema } };
  }
  // recherche sur le web (revues professionnelles, sites) : outil web_search côté serveur Anthropic
  const web = body.web === "pro" || body.web === "web" ? body.web : null;
  if (web && prof.role !== "admin") {
    const { data: st } = await admin.from("app_settings").select("value").eq("key", "recherche_web").maybeSingle();
    if (st?.value !== true) return json(403, { error: { message: "La recherche web est désactivée par l'administrateur." } });
  }
  if (web) {
    delete payload.output_config;
    payload.tools = [{ type: "web_search_20250305", name: "web_search", max_uses: 4,
      blocked_domains: ["hal.science", "cairn.info", "openedition.org", "openalex.org", "scholar.google.com", "researchgate.net", "academia.edu"] }];
  }
  let data: any = {}, i = 0, o = 0, searches = 0;
  const all: any[] = [];
  const call = async (pl: any) => {
    const r = await fetch("https://api.anthropic.com/v1/messages", {
      method: "POST",
      headers: { "content-type": "application/json", "x-api-key": apiKey, "anthropic-version": "2023-06-01" },
      body: JSON.stringify(pl),
    });
    const d = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(d?.error?.message || `Erreur Anthropic ${r.status}`);
    const us = d.usage || {};
    i += (us.input_tokens || 0) + (us.cache_creation_input_tokens || 0) + (us.cache_read_input_tokens || 0);
    o += us.output_tokens || 0;
    searches += us.server_tool_use?.web_search_requests || 0;
    return d;
  };
  try {
    for (let turn = 0; turn < 3; turn++) {
      data = await call(payload);
      all.push(...(data.content || []));
      // recherche longue : l'API rend la main (pause_turn) ; on relance avec la réponse partielle
      if (data.stop_reason !== "pause_turn") break;
      payload.messages = [...messages, { role: "assistant", content: data.content }];
    }
    if (web) {
      // 2e temps : à partir des pages réellement trouvées, liste structurée (JSON garanti par schéma)
      const pages: any[] = [];
      for (const b of all) if (b.type === "web_search_tool_result" && Array.isArray(b.content))
        for (const x of b.content) if (x.type === "web_search_result" && x.url && !pages.some((p: any) => p.url === x.url)) pages.push(x);
      const notes = all.filter((b: any) => b.type === "text").map((b: any) => b.text + (b.citations || []).map((c: any) => ` [${c.url}: ${c.cited_text || ""}]`).join("")).join("").slice(0, 12000);
      console.log("web", web, "stop", data.stop_reason, "pages", pages.length, "notes", notes.length, "searches", searches);
      if (pages.length) {
        const first = typeof messages[0].content === "string" ? messages[0].content : "";
        const prompt = `${first}\n\nPages trouvées pendant les recherches :\n${pages.map((p: any, k: number) => `${k + 1}. ${p.title} | ${p.url}${p.page_age ? " | " + p.page_age : ""}`).join("\n")}\n\nNotes prises pendant les recherches :\n${notes}\n\nSélectionne parmi ces pages les plus utiles au mémoire (8 à 15 si possible), en privilégiant ce qui correspond à la demande. Pour chacune : title, authors (liste, vide si inconnu), year (texte, vide si inconnu), venue (nom de la revue ou du site), url (exactement une URL de la liste), abstract (une phrase de 30 mots au plus), kind : « revue professionnelle » seulement pour un article publié dans un périodique destiné aux professionnels (revue, magazine, lettre ou bulletin paraissant par numéros, presse spécialisée), sinon « site web » (portails, sites d'institutions ou d'organisations, fiches, rapports, pages de présentation, blogs). Ne classe jamais un portail ou une fiche d'organisme comme revue professionnelle.`;
        const item = { type: "object", properties: { title: { type: "string" }, authors: { type: "array", items: { type: "string" } }, year: { type: "string" }, venue: { type: "string" }, url: { type: "string" }, abstract: { type: "string" }, kind: { type: "string", enum: ["revue professionnelle", "site web"] } }, required: ["title", "authors", "year", "venue", "url", "abstract", "kind"], additionalProperties: false };
        data = await call({ model, max_tokens: 6000, messages: [{ role: "user", content: prompt }],
          output_config: { format: { type: "json_schema", schema: { type: "object", properties: { refs: { type: "array", items: item } }, required: ["refs"], additionalProperties: false } } } });
        console.log("web step2 stop", data.stop_reason, "out", data.usage?.output_tokens);
      }
    }
  } catch (e) {
    if (i || o) await admin.from("ai_usage").insert({ user_id: uid, memoire_id, task, model, input_tokens: i, output_tokens: o, cost_usd: cost(model, i, o) + searches * 0.01 });
    return json(502, { error: { message: String((e as Error).message || e) } });
  }
  const c = cost(model, i, o) + searches * 0.01;
  await admin.from("ai_usage").insert({ user_id: uid, memoire_id, task, model, input_tokens: i, output_tokens: o, cost_usd: c });

  return json(200, {
    content: data.content,
    usage: { input_tokens: i, output_tokens: o, cost_usd: c },
    budget: { spent: spent + c, limit: Number(prof.ai_budget_usd), unlimited: prof.role === "admin" },
    stop_reason: data.stop_reason,
  });
});

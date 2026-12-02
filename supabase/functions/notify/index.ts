// Fonction « notify » de Memoire : prévient les administrateurs par courriel de chaque nouvelle
// inscription par lien. Appelée par l'application juste après l'inscription.
// Sécurité : elle ne fait pas confiance à l'appelant ; elle relit la file signup_events
// et n'envoie que les inscriptions pas encore notifiées (une seule fois chacune).
//
// Secrets (Edge Functions > Secrets) :
//   SMTP_HOST smtp.titan.email · SMTP_PORT 465 · SMTP_USER noreply@design-mutation.org
//   SMTP_PASS (mot de passe de la boîte, à saisir par l'administrateur) · SMTP_FROM · APP_URL
//   Seul SMTP_PASS est indispensable : les autres ont une valeur par défaut.
import nodemailer from "npm:nodemailer@6";
import { createClient } from "jsr:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) ?? "";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });
const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]!));

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });
  const token = (req.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
  const { data: u } = await admin.auth.getUser(token);
  if (!u?.user) return json(401, { error: "Session invalide" });
  if (!env("SMTP_PASS")) return json(200, { sent: 0, note: "SMTP non configuré" });

  // réserve les inscriptions à notifier (moins de 48 h)
  const { data: evs } = await admin.from("signup_events")
    .update({ notified_at: new Date().toISOString() })
    .is("notified_at", null).gt("created_at", new Date(Date.now() - 48 * 3600000).toISOString())
    .select("id, profile_id, code, created_at");
  if (!evs?.length) return json(200, { sent: 0 });

  const ids = evs.map((e) => e.profile_id);
  const [{ data: people }, { data: admins }] = await Promise.all([
    admin.from("profiles").select("id, email, full_name, trial_until").in("id", ids),
    admin.from("profiles").select("email").eq("role", "admin").eq("active", true),
  ]);
  const to = (admins || []).map((a) => a.email).filter(Boolean);
  if (!to.length) return json(200, { sent: 0 });
  const by: Record<string, any> = {};
  (people || []).forEach((p) => (by[p.id] = p));
  const base = (env("APP_URL") || "https://memoire.ricod.net").replace(/\/$/, "");
  const fin = (d: string) => new Date(d).toLocaleDateString("fr-FR", { day: "numeric", month: "long", timeZone: "Europe/Paris" });
  const lines = evs.map((e) => {
    const p = by[e.profile_id] || {};
    return `${p.full_name || "(nom non renseigné)"} <${p.email || "?"}>, lien ${e.code}, essai jusqu'au ${p.trial_until ? fin(p.trial_until) : "?"}`;
  });
  const subject = evs.length === 1 ? `Memoire : nouvelle inscription (${by[evs[0].profile_id]?.email || ""})` : `Memoire : ${evs.length} nouvelles inscriptions`;
  const text = `Bonjour,\n\n${evs.length === 1 ? "Une personne s'est inscrite" : evs.length + " personnes se sont inscrites"} à Memoire avec un lien d'inscription :\n\n${lines.map((l) => "- " + l).join("\n")}\n\nL'accès d'essai est ouvert. Vous pouvez valider, prolonger ou rejeter l'inscription dans Administration, onglet Inscriptions : ${base}/#admin\n\nCe message est envoyé automatiquement par Memoire.`;
  const html = `<div style="font-family:Arial,sans-serif;font-size:15px;line-height:1.5;color:#16181d;max-width:600px"><p>Bonjour,</p><p>${evs.length === 1 ? "Une personne s'est inscrite" : evs.length + " personnes se sont inscrites"} à Memoire avec un lien d'inscription :</p><ul>${lines.map((l) => `<li>${esc(l)}</li>`).join("")}</ul><p>L'accès d'essai est ouvert. Vous pouvez valider, prolonger ou rejeter l'inscription dans l'administration.</p><p><a href="${base}/#admin" style="display:inline-block;background:#16181d;color:#fff;padding:10px 16px;border-radius:6px;text-decoration:none">Ouvrir l'onglet Inscriptions</a></p><p style="color:#5d6068;font-size:13px">Ce message est envoyé automatiquement par Memoire.</p></div>`;

  const port = Number(env("SMTP_PORT") || 465);
  const transport = nodemailer.createTransport({ host: env("SMTP_HOST") || "smtp.titan.email", port, secure: port === 465, auth: { user: env("SMTP_USER") || "noreply@design-mutation.org", pass: env("SMTP_PASS") } });
  try {
    await transport.sendMail({ from: env("SMTP_FROM") || `Memoire <${env("SMTP_USER") || "noreply@design-mutation.org"}>`, to: to.join(", "), subject, text, html });
  } catch (e) {
    console.error("Échec d'envoi", e);
    await admin.from("signup_events").update({ notified_at: null }).in("id", evs.map((e) => e.id));
    return json(200, { sent: 0, error: "envoi impossible" });
  }
  return json(200, { sent: evs.length });
});

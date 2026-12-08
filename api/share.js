// santa.rilla.es/s/<code>: the link people share for a draw.
// WhatsApp reads the tags below to draw its card; people are sent on to the
// page where they pick their name (#g=<code>), which the app handles as always.
import { rpc, validCode } from "./_supabase.js";

const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
export const DEFAULT_INTRO = "Apúntate al amigo invisible de la familia y deja tus pistas.";

export async function GET(request) {
  const url = new URL(request.url);
  const code = url.searchParams.get("code");
  if (!validCode(code)) return Response.redirect(new URL("/", url), 302);
  const app = new URL(`/#g=${code}`, url).href;
  const g = await rpc("group_public", { p_code: code }).catch(() => null);
  if (!g) return Response.redirect(app, 302);

  const title = g.title || "Amigo Invisible";
  const intro = g.intro || DEFAULT_INTRO;
  const card = new URL(`/s/${code}/card.png`, url).href;
  const html = `<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8">
<title>${esc(title)}</title>
<meta name="robots" content="noindex">
<meta property="og:type" content="website">
<meta property="og:title" content="${esc(title)}">
<meta property="og:description" content="${esc(intro)}">
<meta property="og:image" content="${esc(card)}">
<meta property="og:image:width" content="800">
<meta property="og:image:height" content="420">
<meta name="twitter:card" content="summary_large_image">
<meta http-equiv="refresh" content="0;url=${esc(app)}">
</head><body><script>location.replace(${JSON.stringify(app)})</script><a href="${esc(app)}">${esc(title)}</a></body></html>`;
  return new Response(html, { headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "public, max-age=300, s-maxage=300" } });
}

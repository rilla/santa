// santa.rilla.es/s/<code>/card.png: the picture in WhatsApp's card.
// WhatsApp already writes the draw's name and invitation under the picture,
// so the picture carries what text cannot: the family photo as a polaroid
// (titler label and snowflake, like the page), the name, and the date and
// budget. It is seen at about 40% in the chat, hence few, large words.
// Drawn from the draw as it is now: changing it in the panel is enough.
import satori from "satori";
import { Resvg } from "@resvg/resvg-js";
import { rpc, validCode } from "./_supabase.js";

const GOLD = "#f2c14e", PAPER = "#fffaf3", INK = "#2a1a1d";
const MONTHS = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"];

// Only the letters actually drawn are fetched, as TrueType (what the renderer reads)
async function font(family, weight, text) {
  const css = await (await fetch(`https://fonts.googleapis.com/css2?family=${family}:wght@${weight}&text=${encodeURIComponent(text)}`)).text();
  const src = css.match(/src: url\((.+?)\) format\('(opentype|truetype)'\)/);
  if (!src) throw new Error(`no font for ${family}`);
  return (await fetch(src[1])).arrayBuffer();
}

const box = (style, ...children) => ({ type: "div", props: { style: { display: "flex", ...style }, children } });

// The snowflake from the page's polaroid: six arms around the centre
function flake(size) {
  const arm = (deg) => ({ type: "g", props: { transform: `rotate(${deg} 50 50)`, children: [
    { type: "path", props: { d: "M50 50V6" } },
    { type: "path", props: { d: "M50 22L38 12M50 22L62 12M50 36L40 28M50 36L60 28" } },
  ] } });
  return { type: "svg", props: { width: size, height: size, viewBox: "0 0 100 100", style: { position: "absolute", right: 16, top: 14 },
    children: [{ type: "g", props: { stroke: "#f4f1ec", strokeWidth: 9, strokeLinecap: "square", fill: "none", children: [0, 60, 120, 180, 240, 300].map(arm) } }] } };
}

// Snow like the page's, caught mid-fall: placed from the draw's code so a draw always gets the same snowfall
function snow(code, w, h) {
  let seed = [...(code || "santa")].reduce((a, c) => (a * 31 + c.charCodeAt(0)) >>> 0, 7);
  const rnd = () => { seed = (seed + 0x6d2b79f5) >>> 0; let t = seed; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
  return Array.from({ length: 64 }, () => {
    const r = 1.2 + rnd() * 3.2;
    return box({ position: "absolute", left: Math.round(rnd() * w), top: Math.round(rnd() * h), width: r * 2, height: r * 2,
      borderRadius: 999, background: `rgba(255,250,243,${(0.35 + rnd() * 0.5).toFixed(2)})` });
  });
}

export async function GET(request) {
  const code = new URL(request.url).searchParams.get("code");
  const g = validCode(code) ? await rpc("group_public", { p_code: code }).catch(() => null) : null;
  // The last two words stay together, so no word is left alone on the last line
  const title = ((g && g.title) || "Amigo Invisible").replace(/ (\S+)$/, "\u00a0$1");
  const label = (g && g.photo_label) || "";
  const [, m, d] = (g && g.day ? g.day : "").split("-").map(Number);
  const facts = [m && d ? `${d} ${MONTHS[m - 1]}` : "", (g && g.budget) || ""].filter(Boolean);
  const stored = g && g.has_photo ? await rpc("group_photo", { p_code: code }).catch(() => null) : null;
  // Only photos stored in the draw itself: an address would have this server fetch whatever an organizer typed
  const photo = /^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$/.test(stored || "") ? stored : null;

  const polaroid = photo && box(
    { flexDirection: "column", flexShrink: 0, background: "#fff", padding: "14px 14px 20px", borderRadius: 8, transform: "rotate(-3deg)", boxShadow: "0 22px 44px rgba(0,0,0,.4)" },
    box({ position: "relative", width: 300, height: 228, overflow: "hidden", borderRadius: 4, background: "#1a1a1a" },
      { type: "img", props: { src: photo, width: 300, height: 228, style: { objectFit: "cover" } } },
      flake(58),
      label ? box({ position: "absolute", left: 16, bottom: 12, width: 230, fontFamily: "Titler", fontSize: 38, lineHeight: 0.95, color: "#f4f1ec", textShadow: "2px 3px 0 #0b0b0b" }, label) : null),
  );

  const words = box({ flexDirection: "column", width: photo ? 344 : 680, gap: 18, alignItems: photo ? "flex-start" : "center", textAlign: photo ? "left" : "center" },
    box({ fontFamily: "Fredoka", fontSize: 22, fontWeight: 600, letterSpacing: "0.12em", color: GOLD }, "AMIGO INVISIBLE"),
    box({ fontFamily: "Fredoka", fontSize: title.length > 40 ? 44 : 52, fontWeight: 700, lineHeight: 1.02, color: PAPER }, title),
    facts.length ? box({ gap: 10, flexWrap: "wrap" },
      ...facts.map((f, i) => box({ fontFamily: "Fredoka", fontSize: 26, fontWeight: 600, borderRadius: 999,
        ...(i === 0 ? { color: INK, background: GOLD, padding: "6px 20px" } : { color: PAPER, border: "3px solid rgba(255,250,243,.5)", padding: "3px 18px" }) }, f))) : null,
  );

  const text = "AMIGO INVISIBLE" + title + facts.join("") + label;
  const fonts = [];
  for (const [name, family, weight] of [["Fredoka", "Fredoka", 700], ["Fredoka", "Fredoka", 600], ["Titler", "UnifrakturMaguntia", 400]]) {
    try { fonts.push({ name, data: await font(family, weight, text), weight, style: "normal" }); } catch (e) { /* the others will do */ }
  }

  const svg = await satori(
    box({ position: "relative", width: "100%", height: "100%", alignItems: "center", justifyContent: photo ? "flex-start" : "center", gap: 40, padding: "0 44px", background: "radial-gradient(ellipse at 50% 0%, #a0213a 0%, #86172a 50%, #6c1021 100%)" },
      ...snow(code, 800, 420), polaroid, words),
    { width: 800, height: 420, fonts },
  );
  // 800 wide keeps it under ~300 KB, past which WhatsApp drops the large preview
  const png = new Resvg(svg).render().asPng();
  return new Response(png, { headers: { "Content-Type": "image/png", "Cache-Control": "public, max-age=300, s-maxage=300" } });
}

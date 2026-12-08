// santa.rilla.es/s/<code>/card.png: the picture in WhatsApp's card.
// Drawn from the draw as it is now, so changing the photo or the invitation in
// the panel is enough. Same look as the page: the polaroid with its titler
// label, the draw's name and the invitation on the holly red.
import satori from "satori";
import { Resvg } from "@resvg/resvg-js";
import { rpc, validCode } from "./_supabase.js";
import { DEFAULT_INTRO } from "./share.js";

const RED = "#86172a", GOLD = "#f2c14e", PAPER = "#fffaf3", INK = "#2a1a1d";

// Only the letters actually drawn are fetched, as TrueType (what the renderer reads)
async function font(family, weight, text) {
  const css = await (await fetch(`https://fonts.googleapis.com/css2?family=${family}:wght@${weight}&text=${encodeURIComponent(text)}`)).text();
  const src = css.match(/src: url\((.+?)\) format\('(opentype|truetype)'\)/);
  if (!src) throw new Error(`no font for ${family}`);
  return (await fetch(src[1])).arrayBuffer();
}

const box = (style, ...children) => ({ type: "div", props: { style: { display: "flex", ...style }, children } });

export async function GET(request) {
  const code = new URL(request.url).searchParams.get("code");
  const g = validCode(code) ? await rpc("group_public", { p_code: code }).catch(() => null) : null;
  const title = (g && g.title) || "Amigo Invisible";
  const intro = (g && g.intro) || DEFAULT_INTRO;
  const label = (g && g.photo_label) || "";
  const stored = g && g.has_photo ? await rpc("group_photo", { p_code: code }).catch(() => null) : null;
  // Only photos stored in the draw itself: an address would have this server fetch whatever an organizer typed
  const photo = /^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/=]+$/.test(stored || "") ? stored : null;

  const polaroid = photo && box(
    { flexDirection: "column", flexShrink: 0, background: "#fff", padding: "16px 16px 24px", borderRadius: 8, transform: "rotate(-3deg)", boxShadow: "0 24px 48px rgba(0,0,0,.35)" },
    box({ position: "relative", width: 440, height: 334, overflow: "hidden", borderRadius: 4, background: "#1a1a1a" },
      { type: "img", props: { src: photo, width: 440, height: 334, style: { objectFit: "cover" } } },
      label ? box({ position: "absolute", left: 22, bottom: 18, width: 300, fontFamily: "Titler", fontSize: 54, lineHeight: 0.95, color: "#f4f1ec", textShadow: "2px 3px 0 #0b0b0b" }, label) : null),
  );

  const words = box({ flexDirection: "column", width: photo ? 560 : 1000, gap: 28, justifyContent: "center", alignItems: photo ? "flex-start" : "center", textAlign: photo ? "left" : "center" },
    box({ fontFamily: "Fredoka", fontSize: title.length > 30 ? 60 : 76, fontWeight: 700, lineHeight: 1.05, color: PAPER }, title),
    box({ fontFamily: "Fredoka", fontSize: 34, fontWeight: 500, lineHeight: 1.3, color: "rgba(255,250,243,.9)" }, intro),
    box({ fontFamily: "Fredoka", fontSize: 28, fontWeight: 700, color: INK, background: GOLD, borderRadius: 999, padding: "12px 30px" }, "Toca y elige tu nombre"),
  );

  const text = title + intro + label + "Toca y elige tu nombre";
  const fonts = [];
  for (const [name, family, weight] of [["Fredoka", "Fredoka", 700], ["Fredoka", "Fredoka", 500], ["Titler", "UnifrakturMaguntia", 400]]) {
    try { fonts.push({ name, data: await font(family, weight, text), weight, style: "normal" }); } catch (e) { /* the others will do */ }
  }

  const svg = await satori(
    box({ width: "100%", height: "100%", alignItems: "center", gap: 56, padding: "0 72px", background: `radial-gradient(ellipse at 50% 0%, #a0213a 0%, ${RED} 50%, #6c1021 100%)` },
      polaroid, words),
    { width: 1200, height: 630, fonts },
  );
  // Laid out at 1200x630 but delivered at 800 wide: WhatsApp drops the large preview for images over ~300 KB
  const png = new Resvg(svg, { fitTo: { mode: "width", value: 800 } }).render().asPng();
  return new Response(png, { headers: { "Content-Type": "image/png", "Cache-Control": "public, max-age=300, s-maxage=300" } });
}

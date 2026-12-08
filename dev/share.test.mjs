// The share link and its WhatsApp card, against the local Supabase.
//   supabase start -x gotrue,realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor
//   npm test
// Set SAVE_CARD=/some/path.png to keep the rendered card and look at it.
import { test, before } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { writeFileSync } from "node:fs";

const status = execFileSync("supabase", ["status", "-o", "json"], { encoding: "utf8" });
process.env.SUPABASE_URL = JSON.parse(status.slice(status.indexOf("{"))).API_URL;
process.env.SUPABASE_KEY = execFileSync("docker", ["exec", "supabase_kong_santa", "cat", "/home/kong/kong.yml"], { encoding: "utf8" }).match(/sb_publishable_[A-Za-z0-9_-]+/)[0];

const { rpc } = await import("../api/_supabase.js");
const share = await import("../api/share.js");
const card = await import("../api/card.js");

const PNG = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";
const site = "https://santa.rilla.es";
let code, admin;

before(async () => {
  const g = await rpc("create_group", { p_title: 'Navidad "en casa" <2026>', p_budget: "30 €", p_day: null, p_place: "" });
  code = g.code; admin = g.admin;
  await rpc("admin_update", { p_admin: g.admin, p_title: 'Navidad "en casa" <2026>', p_budget: "30 €", p_day: null, p_place: "", p_intro: "¡Este año también hay amigo invisible!" });
  await rpc("admin_set_memory", { p_admin: g.admin, p_photo: PNG, p_photo_label: "Primera Estrofa", p_caption: "", p_video_url: "", p_download_url: "" });
});

test("the share page carries the draw's card for WhatsApp and sends people to pick their name", async () => {
  const r = await share.GET(new Request(`${site}/api/share?code=${code}`));
  const html = await r.text();
  assert.match(r.headers.get("content-type"), /text\/html/);
  assert.match(html, /<meta property="og:title" content="Navidad &quot;en casa&quot; &lt;2026&gt;">/);
  assert.match(html, /<meta property="og:description" content="¡Este año también hay amigo invisible!">/);
  assert.ok(html.includes(`<meta property="og:image" content="${site}/s/${code}/card.png">`));
  assert.ok(html.includes(`location.replace("${site}/#g=${code}")`));
});

test("an unknown draw goes straight to the app, a malformed code to the home page", async () => {
  const unknown = await share.GET(new Request(`${site}/api/share?code=deadbeef00`));
  assert.equal(unknown.headers.get("location"), `${site}/#g=deadbeef00`);
  const bad = await share.GET(new Request(`${site}/api/share?code=<script>`));
  assert.equal(bad.headers.get("location"), `${site}/`);
});

test("the card is an 800x420 PNG", async () => {
  const r = await card.GET(new Request(`${site}/api/card?code=${code}`));
  const png = Buffer.from(await r.arrayBuffer());
  assert.equal(r.headers.get("content-type"), "image/png");
  assert.equal(png.subarray(1, 4).toString(), "PNG");
  assert.equal(png.readUInt32BE(16), 800);
  assert.equal(png.readUInt32BE(20), 420);
  if (process.env.SAVE_CARD) writeFileSync(process.env.SAVE_CARD, png);
});

test("the card never fetches a photo given as an address", async () => {
  const fetched = [];
  const real = globalThis.fetch;
  globalThis.fetch = (url, ...rest) => { fetched.push(String(url)); return real(url, ...rest); };
  try {
    await rpc("admin_set_memory", { p_admin: admin, p_photo: "https://internal.example/secret.png", p_photo_label: "", p_caption: "", p_video_url: "", p_download_url: "" });
    const r = await card.GET(new Request(`${site}/api/card?code=${code}`));
    assert.equal(r.headers.get("content-type"), "image/png");
    assert.ok(!fetched.some((u) => u.includes("internal.example")), "the photo address was fetched");
  } finally {
    globalThis.fetch = real;
  }
});

test("after the draw the share page and the card announce it, with the envelope", async () => {
  const g = await rpc("create_group", { p_title: "Navidad", p_budget: "30 €", p_day: "2026-12-24", p_place: "" });
  await rpc("admin_add", { p_admin: g.admin, p_names: ["Ana", "Bea", "Carla"] });
  await rpc("admin_draw", { p_admin: g.admin });
  const html = await (await share.GET(new Request(`${site}/api/share?code=${g.code}`))).text();
  assert.ok(html.includes(`<meta property="og:description" content="${share.DRAWN_INTRO}">`));
  assert.ok(html.includes(`<meta property="og:image" content="${site}/s/${g.code}/card.png?sobre">`), "a new picture address, so WhatsApp does not reuse the old one");
  const r = await card.GET(new Request(`${site}/api/card?code=${g.code}&sobre`));
  const png = Buffer.from(await r.arrayBuffer());
  assert.equal(r.headers.get("content-type"), "image/png");
  assert.equal(png.readUInt32BE(16), 800);
  if (process.env.SAVE_CARD) writeFileSync(process.env.SAVE_CARD.replace(/\.png$/, "-sobre.png"), png);
});

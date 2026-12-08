// The same public key the page uses: it can only call the draw's functions.
// SUPABASE_URL / SUPABASE_KEY point the functions at a local Supabase in development.
const URL_ = process.env.SUPABASE_URL || "https://fosgditwvzvfrinowvnh.supabase.co";
const KEY = process.env.SUPABASE_KEY || "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZvc2dkaXR3dnp2ZnJpbm93dm5oIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTY2NjkyOTcsImV4cCI6MjExMjI0NTI5N30.fCb69z1rUmwGaefIUvEhhwYfXXes-1bwD83JkobKB0o";

export async function rpc(fn, args) {
  const r = await fetch(`${URL_}/rest/v1/rpc/${fn}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", apikey: KEY, Authorization: `Bearer ${KEY}` },
    body: JSON.stringify(args),
  });
  if (!r.ok) throw new Error(`${fn} answered ${r.status}`);
  return r.json();
}

// Draw codes are hex; anything else is not worth asking the database about
export const validCode = (code) => /^[a-f0-9]{8,64}$/.test(code || "");

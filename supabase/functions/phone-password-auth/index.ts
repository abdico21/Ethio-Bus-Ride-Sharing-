import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};
const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: cors });

async function internalEmail(phone: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(phone));
  const hex = Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
  return `phone-${hex}@auth.ethiobus.invalid`;
}

async function ipFingerprint(ip: string, secret: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  const digest = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(ip));
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });
  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  if (!supabaseUrl || !anonKey || !serviceKey) return json(503, { error: "Phone/password authentication is not configured." });
  // The Supabase gateway validates the bearer JWT because verify_jwt is enabled.
  // Do not compare apikey byte-for-byte with SUPABASE_ANON_KEY: projects may
  // use legacy anon JWTs or newer publishable keys, while the gateway handles
  // API-key validation. Requiring a non-empty key here avoids rejecting valid clients.
  if (!req.headers.get("apikey")) return json(401, { error: "Missing API key." });

  let input: Record<string, unknown>;
  try { input = await req.json(); } catch { return json(400, { error: "Invalid JSON body." }); }
  const mode = input.mode;
  const phone = typeof input.phone === "string" ? input.phone.trim() : "";
  const password = typeof input.password === "string" ? input.password : "";
  const fullName = typeof input.full_name === "string" ? input.full_name.trim().slice(0, 120) : "";
  if (mode !== "signup" && mode !== "login") return json(400, { error: "Invalid authentication mode." });
  if (!/^\+[1-9][0-9]{7,14}$/.test(phone)) return json(422, { error: "Enter a valid phone number in international format, for example +251912345678." });
  if (password.length < 8 || password.length > 128) return json(422, { error: "Password must be between 8 and 128 characters." });

  const base = supabaseUrl.replace(/\/$/, "");
  const ip = req.headers.get("cf-connecting-ip") ?? "unknown";
  const keyHash = await ipFingerprint(`${mode}:${ip}`, serviceKey);
  const limitResponse = await fetch(`${base}/rest/v1/rpc/consume_phone_auth_rate_limit`, {
    method: "POST",
    headers: { apikey: serviceKey, Authorization: `Bearer ${serviceKey}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      p_key_hash: keyHash,
      p_action: mode,
      p_limit: mode === "signup" ? 5 : 20,
      p_window_seconds: mode === "signup" ? 3600 : 900,
    }),
  });
  if (!limitResponse.ok) return json(503, { error: "Authentication rate limiter is temporarily unavailable." });
  if (await limitResponse.json() !== true) return json(429, { error: "Too many attempts. Please wait and try again." });

  const email = await internalEmail(phone);
  if (mode === "signup") {
    const created = await fetch(`${base}/auth/v1/admin/users`, {
      method: "POST",
      headers: { apikey: serviceKey, Authorization: `Bearer ${serviceKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        email, password, email_confirm: true,
        user_metadata: { phone_e164: phone, full_name: fullName || "Ethio Bus user", phone_login: true, phone_verified: false },
      }),
    });
    if (!created.ok) {
      if ([400, 409, 422].includes(created.status)) return json(409, { error: "Unable to create account. The phone number may already be registered." });
      return json(503, { error: "Account creation is temporarily unavailable." });
    }
  }

  const token = await fetch(`${base}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: { apikey: anonKey, "Content-Type": "application/json" },
    body: JSON.stringify({ email, password }),
  });
  if (!token.ok) {
    if (token.status === 429) return json(429, { error: "Too many attempts. Please wait and try again." });
    return json(401, { error: "Phone number or password is incorrect." });
  }
  const session = await token.json();
  if (typeof session.refresh_token !== "string" || !session.refresh_token) return json(503, { error: "Authentication service did not issue a session." });
  return json(200, { refresh_token: session.refresh_token, phone_verified: false });
});
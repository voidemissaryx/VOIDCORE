import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const reply = (body: Record<string, unknown>, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);

  const url = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
  if (!url || !serviceKey || !anonKey) return reply({ error: "Authentication service is unavailable." }, 503);

  let body: { action?: string; identifier?: string; password?: string };
  try { body = await req.json(); } catch { return reply({ error: "Invalid request." }, 400); }

  const action = body.action ?? "";
  const identifier = typeof body.identifier === "string" ? body.identifier.trim() : "";
  if (!identifier || identifier.length > 254) return reply({ error: "Enter your email or username." }, 400);

  let email = identifier;
  if (!identifier.includes("@")) {
    if (!/^[A-Za-z0-9_]{3,24}$/.test(identifier)) return reply({ error: "Email or username and password are incorrect." }, 401);
    const lookup = await fetch(
      `${url}/rest/v1/profiles?select=id&username=eq.${encodeURIComponent(identifier)}&limit=2`,
      { headers: { apikey: serviceKey, Authorization: `Bearer ${serviceKey}` } },
    );
    if (!lookup.ok) return reply({ error: "Could not verify account details. Please try again." }, 503);
    const rows = await lookup.json();
    if (!Array.isArray(rows) || rows.length !== 1 || typeof rows[0]?.id !== "string") {
      return reply({ error: "Email or username and password are incorrect." }, 401);
    }
    const account = await fetch(`${url}/auth/v1/admin/users/${rows[0].id}`, {
      headers: { apikey: serviceKey, Authorization: `Bearer ${serviceKey}` },
    });
    if (!account.ok) return reply({ error: "Email or username and password are incorrect." }, 401);
    const accountData = await account.json();
    email = typeof accountData?.user?.email === "string" ? accountData.user.email : "";
    if (!email) return reply({ error: "Email or username and password are incorrect." }, 401);
  }

  if (action === "sign-in") {
    const password = typeof body.password === "string" ? body.password : "";
    if (!password || password.length > 256) return reply({ error: "Email or username and password are incorrect." }, 401);
    const auth = await fetch(`${url}/auth/v1/token?grant_type=password`, {
      method: "POST",
      headers: { apikey: anonKey, "Content-Type": "application/json" },
      body: JSON.stringify({ email, password }),
    });
    const data = await auth.json().catch(() => ({}));
    if (!auth.ok) return reply({ error: "Email or username and password are incorrect." }, 401);
    if (data?.user?.email_confirmed_at == null) return reply({ error: "Verify your email address before signing in." }, 403);
    return reply(data);
  }

  if (action === "password-reset") {
    await fetch(`${url}/auth/v1/recover?redirect_to=${encodeURIComponent("voidcore://auth-callback")}`, {
      method: "POST",
      headers: { apikey: anonKey, "Content-Type": "application/json" },
      body: JSON.stringify({ email }),
    });
    return reply({ message: "If the account exists, a recovery email will be sent." });
  }

  return reply({ error: "Unsupported action." }, 400);
});

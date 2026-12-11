import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);
  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply({ error: "Authentication required" }, 401);
  // Prefer Supabase's current named secret-key environment variable.
  // Fall back to the legacy service-role variable for older projects.
  let serviceKey: string | undefined;
  const secretKeysRaw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (secretKeysRaw) {
    try {
      const secretKeys = JSON.parse(secretKeysRaw) as Record<string, string>;
      serviceKey = secretKeys.default;
    } catch {
      return reply({ error: "Admin service secret configuration is invalid" }, 500);
    }
  }
  serviceKey ??= Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!serviceKey) return reply({ error: "Admin service is not configured" }, 500);
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey, { auth: { persistSession: false } });
  const { data: { user }, error: authError } = await admin.auth.getUser(authorization.slice(7));
  if (authError || !user) return reply({ error: "Invalid session" }, 401);
  // The original VOIDCORE owner is bound to an immutable Supabase Auth UUID.
  // Never authorize by username or editable user_metadata.
  const OWNER_USER_ID = "94b075d7-2d97-40d0-86d8-22a1b075d473";
  const isOwner = user.id === OWNER_USER_ID;
  let body: { action?: string; userId?: string; username?: string; email?: string; password?: string; online?: boolean; appVersion?: string };
  try { body = await req.json(); } catch { return reply({ error: "Invalid request body" }, 400); }

  // Any authenticated account may update only its own VPN presence.
  if (body.action === "presence") {
    const { error } = await admin.from("profiles")
      .update({ vpn_last_seen_at: body.online === true ? new Date().toISOString() : null })
      .eq("id", user.id);
    if (error) return reply({ error: error.message }, 400);
    return reply({ success: true });
  }

  // A signed-in user may report only their own installed app version.
  if (body.action === "app-version") {
    const appVersion = typeof body.appVersion === "string" ? body.appVersion.trim() : "";
    if (!/^[0-9A-Za-z.+_-]{1,40}$/.test(appVersion)) return reply({ error: "Invalid app version" }, 400);
    const { data: current } = await admin.auth.admin.getUserById(user.id);
    const { error } = await admin.auth.admin.updateUserById(user.id, {
      user_metadata: { ...(current.user?.user_metadata ?? {}), app_version: appVersion },
    });
    if (error) return reply({ error: error.message }, 400);
    return reply({ success: true });
  }

  // Return an aggregate count only; no account details are exposed.
  if (body.action === "online-count") {
    const cutoff = new Date(Date.now() - 90_000).toISOString();
    const { data, error } = await admin.from("profiles").select("id").gt("vpn_last_seen_at", cutoff);
    if (error) return reply({ error: error.message }, 400);
    return reply({ count: data?.length ?? 0 });
  }

  const { data: profile } = await admin.from("profiles").select("role").eq("id", user.id).maybeSingle();
  if (!isOwner && profile?.role !== "admin") {
    return reply({ error: "Administrator access required" }, 403);
  }
  if (body.action === "list") {
    const { data, error } = await admin.auth.admin.listUsers({ page: 1, perPage: 500 });
    if (error) return reply({ error: error.message }, 400);
    const ids = data.users.map((u) => u.id);
    const { data: profiles, error: profileError } = await admin.from("profiles")
      .select("id,username,role,disabled_at,created_at,vpn_last_seen_at").in("id", ids);
    if (profileError) return reply({ error: profileError.message }, 400);
    const byId = new Map((profiles ?? []).map((p) => [p.id, p]));
    return reply({ users: data.users.map((u) => ({
      id: u.id, email: u.email, username: byId.get(u.id)?.username ?? u.user_metadata?.username ?? "Unknown",
      role: u.id === "94b075d7-2d97-40d0-86d8-22a1b075d473" ? "admin" : (byId.get(u.id)?.role ?? "user"), created_at: u.created_at,
      email_confirmed_at: u.email_confirmed_at,
      app_version: typeof u.user_metadata?.app_version === 'string' ? u.user_metadata.app_version : null,
      disabled: Boolean(byId.get(u.id)?.disabled_at) || Boolean(u.banned_until && new Date(u.banned_until) > new Date()),
      online: Boolean(byId.get(u.id)?.vpn_last_seen_at &&
        Date.parse(byId.get(u.id)!.vpn_last_seen_at) > Date.now() - 90_000),
    })) });
  }
  if (!body.userId || body.userId === user.id) return reply({ error: "Choose another account" }, 400);
  const { data: target, error: targetError } = await admin.auth.admin.getUserById(body.userId);
  if (targetError || !target.user) return reply({ error: "Account not found" }, 404);
  const { data: targetProfile } = await admin.from("profiles").select("role").eq("id", body.userId).maybeSingle();
  if (body.userId === "94b075d7-2d97-40d0-86d8-22a1b075d473" || targetProfile?.role === "admin") {
    return reply({ error: "Administrator accounts are protected" }, 403);
  }
  if (body.action === "disable" || body.action === "enable") {
    const disabled = body.action === "disable";
    const { error } = await admin.auth.admin.updateUserById(body.userId, { ban_duration: disabled ? "876000h" : "none" });
    if (error) return reply({ error: error.message }, 400);
    await admin.from("profiles").update({ disabled_at: disabled ? new Date().toISOString() : null }).eq("id", body.userId);
    return reply({ success: true, disabled });
  }
  if (body.action === "delete") {
    const { error } = await admin.auth.admin.deleteUser(body.userId);
    if (error) return reply({ error: error.message }, 400);
    return reply({ success: true });
  }
  if (body.action === "update") {
    const authUpdates: Record<string, unknown> = {};
    const profileUpdates: Record<string, unknown> = {};
    if (typeof body.email === "string" && body.email.trim()) authUpdates.email = body.email.trim();
    if (typeof body.password === "string" && body.password.length >= 8) authUpdates.password = body.password;
    if (typeof body.username === "string" && /^[A-Za-z0-9_]{3,24}$/.test(body.username.trim())) {
      profileUpdates.username = body.username.trim();
      authUpdates.user_metadata = { ...(target.user.user_metadata ?? {}), username: body.username.trim() };
    }
    if (!Object.keys(authUpdates).length && !Object.keys(profileUpdates).length)
      return reply({ error: "Enter a valid username, email or password change" }, 400);
    if (Object.keys(authUpdates).length) {
      const { error } = await admin.auth.admin.updateUserById(body.userId, authUpdates);
      if (error) return reply({ error: error.message }, 400);
    }
    if (Object.keys(profileUpdates).length) {
      const { error } = await admin.from("profiles").update(profileUpdates).eq("id", body.userId);
      if (error) return reply({ error: error.message }, 400);
    }
    return reply({ success: true, emailConfirmationRequired: Boolean(authUpdates.email) });
  }
  return reply({ error: "Unknown action" }, 400);
});
function reply(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

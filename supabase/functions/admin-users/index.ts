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
  let body: { action?: string; userId?: string; username?: string; email?: string; password?: string; online?: boolean; deviceId?: string; platform?: string; appVersion?: string; tagName?: string | null; tagColor?: string | null; permissions?: Record<string, boolean> };
  try { body = await req.json(); } catch { return reply({ error: "Invalid request body" }, 400); }

  const getAccountSettings = async (id: string, role?: string) => {
    if (id === OWNER_USER_ID) return {
      tag: null,
      permissions: { full_access: true, show_admin_panel: true, manage_accounts: true, manage_services: true, manage_dns: true, manage_tickets: true },
    };
    const { data } = await admin.auth.admin.getUserById(id);
    const stored = data.user?.app_metadata?.voidcore_admin;
    if (stored && typeof stored === "object") return {
      tag: stored.tag && typeof stored.tag === "object" ? stored.tag : null,
      permissions: stored.permissions && typeof stored.permissions === "object" ? stored.permissions as Record<string, boolean> : {},
    };
    return { tag: null, permissions: {} };
  };
  const getAccess = async (id: string, role?: string) =>
    (await getAccountSettings(id, role)).permissions;
  const requirePermission = async (permission: string) => {
    const { data: ownProfile } = await admin.from("profiles").select("role").eq("id", user.id).maybeSingle();
    const access = await getAccess(user.id, ownProfile?.role);
    return access.full_access === true || access[permission] === true;
  };

  if (body.action === "my-access") {
    const { data: ownProfile } = await admin.from("profiles").select("role").eq("id", user.id).maybeSingle();
    const settings = await getAccountSettings(user.id, ownProfile?.role);
    return reply({ permissions: settings.permissions, tag: settings.tag });
  }

  // Each authenticated installation owns a separate row. This avoids one device
  // clearing another device's presence when both use the same VOIDCORE account.
  if (body.action === "presence") {
    // Older Android builds do not send a device ID yet; preserve their presence
    // using one legacy Android slot until those clients are updated.
    const deviceId = typeof body.deviceId === "string"
      ? body.deviceId
      : "00000000-0000-4000-8000-000000000001";
    const platform = body.platform === "windows" ? "windows"
      : body.platform === undefined || body.platform === "android" ? "android" : "";
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(deviceId) || !platform) {
      return reply({ error: "A valid deviceId and platform are required" }, 400);
    }
    if (body.online === true) {
      const { error } = await admin.from("vpn_presence_sessions").upsert({
        user_id: user.id, device_id: deviceId, platform, last_seen_at: new Date().toISOString(),
      }, { onConflict: "user_id,device_id" });
      if (error) {
        if (error.code === "PGRST205" || error.code === "42P01") {
          const { error: legacyError } = await admin.from("profiles")
            .update({ vpn_last_seen_at: new Date().toISOString() }).eq("id", user.id);
          if (legacyError) return reply({ error: legacyError.message }, 400);
          return reply({ success: true, legacyPresence: true });
        }
        return reply({ error: error.message }, 400);
      }
    } else {
      const { error } = await admin.from("vpn_presence_sessions")
        .delete().eq("user_id", user.id).eq("device_id", deviceId);
      if (error) {
        if (error.code === "PGRST205" || error.code === "42P01") {
          const { error: legacyError } = await admin.from("profiles")
            .update({ vpn_last_seen_at: null }).eq("id", user.id);
          if (legacyError) return reply({ error: legacyError.message }, 400);
          return reply({ success: true, legacyPresence: true });
        }
        return reply({ error: error.message }, 400);
      }
    }
    const { data: latest, error: latestError } = await admin.from("vpn_presence_sessions")
      .select("last_seen_at").eq("user_id", user.id)
      .gt("last_seen_at", new Date(Date.now() - 90_000).toISOString())
      .order("last_seen_at", { ascending: false }).limit(1).maybeSingle();
    if (latestError) return reply({ error: latestError.message }, 400);
    const { error: profileError } = await admin.from("profiles")
      .update({ vpn_last_seen_at: latest?.last_seen_at ?? null }).eq("id", user.id);
    if (profileError) return reply({ error: profileError.message }, 400);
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

  // Count distinct accounts across Android and Windows; device sessions are deduplicated.
  if (body.action === "online-count") {
    const cutoff = new Date(Date.now() - 90_000).toISOString();
    const { data, error } = await admin.from("vpn_presence_sessions").select("user_id").gt("last_seen_at", cutoff);
    if (error) {
      if (error.code === "PGRST205" || error.code === "42P01") {
        const { data: legacy, error: legacyError } = await admin.from("profiles")
          .select("id").gt("vpn_last_seen_at", cutoff);
        if (legacyError) return reply({ error: legacyError.message }, 400);
        return reply({ count: legacy?.length ?? 0, legacyPresence: true });
      }
      return reply({ error: error.message }, 400);
    }
    return reply({ count: new Set((data ?? []).map((row) => row.user_id)).size });
  }

  if (body.action === "list") {
    if (!(await requirePermission("manage_accounts"))) return reply({ error: "Manage accounts permission required" }, 403);
    const { data, error } = await admin.auth.admin.listUsers({ page: 1, perPage: 500 });
    if (error) return reply({ error: error.message }, 400);
    const ids = data.users.map((u) => u.id);
    const { data: profiles, error: profileError } = await admin.from("profiles")
      .select("id,username,role,disabled_at,created_at,vpn_last_seen_at").in("id", ids);
    if (profileError) return reply({ error: profileError.message }, 400);
    const byId = new Map((profiles ?? []).map((p) => [p.id, p]));
    return reply({ users: data.users.map((u) => {
      const adminSettings = u.app_metadata?.voidcore_admin;
      const tag = adminSettings?.tag;
      const permissions = adminSettings?.permissions;
      return {
        id: u.id, email: u.email, username: byId.get(u.id)?.username ?? u.user_metadata?.username ?? "Unknown",
        role: u.id === OWNER_USER_ID ? "admin" : (byId.get(u.id)?.role ?? "user"), created_at: u.created_at,
        email_confirmed_at: u.email_confirmed_at,
        app_version: typeof u.user_metadata?.app_version === 'string' ? u.user_metadata.app_version : null,
        disabled: Boolean(byId.get(u.id)?.disabled_at) || Boolean(u.banned_until && new Date(u.banned_until) > new Date()),
        online: Boolean(byId.get(u.id)?.vpn_last_seen_at &&
          Date.parse(byId.get(u.id)!.vpn_last_seen_at) > Date.now() - 90_000),
        tag: tag && typeof tag === "object" ? tag : null,
        permissions: permissions && typeof permissions === "object" ? permissions : {},
      };
    }) });
  }
  if (body.action === "set-tag") {
    if (!(await requirePermission("manage_accounts"))) return reply({ error: "Manage accounts permission required" }, 403);
    if (!body.userId || body.userId === user.id) return reply({ error: "Choose another account" }, 400);
    const { data: target, error: targetError } = await admin.auth.admin.getUserById(body.userId);
    if (targetError || !target.user) return reply({ error: "Account not found" }, 404);
    const { data: targetProfile } = await admin.from("profiles").select("role").eq("id", body.userId).maybeSingle();
    if (body.userId === OWNER_USER_ID || targetProfile?.role === "admin") return reply({ error: "Administrator accounts are protected" }, 403);
    const tagName = typeof body.tagName === "string" ? body.tagName.trim() : "";
    const tagColor = typeof body.tagColor === "string" ? body.tagColor.toUpperCase() : "";
    if (tagName.length > 32 || (tagName && !/^#[0-9A-F]{6}$/.test(tagColor))) return reply({ error: "Enter a tag name up to 32 characters and choose a valid color" }, 400);
    const existingMetadata = target.user.app_metadata && typeof target.user.app_metadata === "object" ? target.user.app_metadata : {};
    const existingSettings = existingMetadata.voidcore_admin && typeof existingMetadata.voidcore_admin === "object"
      ? existingMetadata.voidcore_admin : {};
    const tag = tagName ? { name: tagName, color: tagColor } : null;
    const { error } = await admin.auth.admin.updateUserById(body.userId, {
      app_metadata: { ...existingMetadata, voidcore_admin: { ...existingSettings, tag } },
    });
    if (error) return reply({ error: error.message }, 400);
    return reply({ success: true, tag });
  }
  if (body.action === "set-access") {
    if (!(await requirePermission("full_access"))) return reply({ error: "Full Access is required to manage administrator permissions" }, 403);
    if (!body.userId || body.userId === user.id) return reply({ error: "Choose another account" }, 400);
    const { data: target, error: targetError } = await admin.auth.admin.getUserById(body.userId);
    if (targetError || !target.user) return reply({ error: "Account not found" }, 404);
    const { data: targetProfile } = await admin.from("profiles").select("role").eq("id", body.userId).maybeSingle();
    if (body.userId === OWNER_USER_ID || targetProfile?.role === "admin") return reply({ error: "Administrator accounts are protected" }, 403);
    const tagName = typeof body.tagName === "string" ? body.tagName.trim() : "";
    const tagColor = typeof body.tagColor === "string" ? body.tagColor.toUpperCase() : "";
    if (tagName.length > 32 || (tagName && !/^#[0-9A-F]{6}$/.test(tagColor))) return reply({ error: "Enter a tag name up to 32 characters and choose a valid color" }, 400);
    const allowed = ["show_admin_panel", "manage_accounts", "manage_services", "manage_dns", "manage_tickets", "manage_store", "manage_payments"];
    const incoming = body.permissions && typeof body.permissions === "object" ? body.permissions : {};
    const permissions: Record<string, boolean> = {};
    for (const key of allowed) permissions[key] = incoming[key] === true;
    const full = incoming.full_access === true;
    if (full) {
      permissions.full_access = true;
      for (const key of allowed) permissions[key] = true;
    } else {
      permissions.full_access = false;
    }
    if (Object.values(permissions).some(Boolean) && permissions.show_admin_panel !== true) {
      return reply({ error: "Show admin panel must be enabled when granting admin permissions" }, 400);
    }
    const existingMetadata = target.user.app_metadata && typeof target.user.app_metadata === "object"
      ? target.user.app_metadata : {};
    const tag = tagName ? { name: tagName, color: tagColor } : null;
    const { error } = await admin.auth.admin.updateUserById(body.userId, {
      app_metadata: { ...existingMetadata, voidcore_admin: { tag, permissions } },
    });
    if (error) return reply({ error: error.message }, 400);
    return reply({ success: true, tag: tagName ? { name: tagName, color: tagColor } : null, permissions });
  }
  if (!(await requirePermission("manage_accounts"))) return reply({ error: "Manage accounts permission required" }, 403);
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

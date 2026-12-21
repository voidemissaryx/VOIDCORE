import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const OWNER_USER_ID = "94b075d7-2d97-40d0-86d8-22a1b075d473";

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply({ error: "Authentication required" }, 401);

  let serviceKey: string | undefined;
  const raw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (raw) {
    try { serviceKey = (JSON.parse(raw) as Record<string, string>).default; }
    catch { return reply({ error: "Admin service secret configuration is invalid" }, 500); }
  }
  serviceKey ??= Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!serviceKey) return reply({ error: "Admin service is not configured" }, 500);

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey, { auth: { persistSession: false } });
  const { data: { user }, error: authError } = await admin.auth.getUser(authorization.slice(7));
  if (authError || !user) return reply({ error: "Invalid session" }, 401);

  let body: { action?: string; enabled?: boolean; maintenance?: boolean; force_update_enabled?: boolean; randomized_connected_users?: boolean; manual_connected_users?: boolean; manual_connected_users_count?: number; message?: string };
  try { body = await req.json(); } catch { return reply({ error: "Invalid request body" }, 400); }

  if (body.action === "get") {
    const { data, error } = await admin.from("vpn_service_config")
      .select("enabled,maintenance,force_update_enabled,message,randomized_connected_users,manual_connected_users,manual_connected_users_count,updated_at").eq("id", 1).maybeSingle();
    if (error) return reply({ error: error.message }, 500);
    if (!data) return reply({ error: "VPN service configuration is missing" }, 404);
    return reply({ service: data });
  }

  if (body.action !== "update") return reply({ error: "Unknown action" }, 400);

  const { data: profile } = await admin.from("profiles").select("role").eq("id", user.id).maybeSingle();
  const { data: accountResult } = await admin.auth.admin.getUserById(user.id);
  const storedSettings = accountResult.user?.app_metadata?.voidcore_admin;
  const access = user.id === OWNER_USER_ID
    ? { full_access: true, manage_services: true }
    : (storedSettings?.permissions && typeof storedSettings.permissions === "object"
        ? storedSettings.permissions as Record<string, boolean> : {});
  if (access.full_access !== true && access.manage_services !== true) {
    return reply({ error: "manage services permission required" }, 403);
  }
  if (typeof body.enabled !== "boolean" || typeof body.maintenance !== "boolean" || typeof body.force_update_enabled !== "boolean" || typeof body.randomized_connected_users !== "boolean" || typeof body.manual_connected_users !== "boolean" || !Number.isInteger(body.manual_connected_users_count) || (body.manual_connected_users_count ?? -1) < 0 || (body.manual_connected_users_count ?? 1000001) > 1000000) {
    return reply({ error: "Invalid service settings" }, 400);
  }
  const message = typeof body.message === "string" ? body.message.trim() : "";
  if (message.length > 500) return reply({ error: "Message must be 500 characters or fewer" }, 400);

  const { data, error } = await admin.from("vpn_service_config").upsert({
    id: 1, enabled: body.enabled, maintenance: body.maintenance,
    force_update_enabled: body.force_update_enabled,
    randomized_connected_users: body.randomized_connected_users,
    manual_connected_users: body.manual_connected_users,
    manual_connected_users_count: body.manual_connected_users_count,
    message, updated_at: new Date().toISOString(), updated_by: user.id,
  }).select("enabled,maintenance,force_update_enabled,message,randomized_connected_users,manual_connected_users,manual_connected_users_count,updated_at").single();
  if (error) return reply({ error: error.message }, 500);
  return reply({ success: true, service: data });
});

function reply(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status, headers: { ...cors, "Content-Type": "application/json" },
  });
}

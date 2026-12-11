import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const OWNER_USER_ID = "94b075d7-2d97-40d0-86d8-22a1b075d473";
type Provider = {
  id?: string; name?: string; description?: string; host?: string; path?: string;
  ips?: string[]; bootstraps?: string[]; udp?: boolean; tcp?: boolean; doh?: boolean; doq?: boolean;
  display_order?: number;
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);
  const raw = Deno.env.get("SUPABASE_SECRET_KEYS");
  let serviceKey: string | undefined;
  if (raw) {
    try { serviceKey = (JSON.parse(raw) as Record<string, string>).default; }
    catch { return reply({ error: "Admin service secret configuration is invalid" }, 500); }
  }
  serviceKey ??= Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!serviceKey) return reply({ error: "DNS service is not configured" }, 500);
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey, { auth: { persistSession: false } });
  let body: { action?: string; provider?: Provider; id?: string };
  try { body = await req.json(); } catch { return reply({ error: "Invalid request body" }, 400); }

  if (body.action === "public-get") {
    const { data, error } = await admin.from("dns_providers")
      .select("id,name,description,host,path,ips,bootstraps,udp,tcp,doh,doq,display_order")
      .order("display_order", { ascending: true }).order("name", { ascending: true });
    if (error) return reply({ error: error.message }, 500);
    return reply({ providers: data ?? [] });
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply({ error: "Authentication required" }, 401);
  const { data: { user }, error: authError } = await admin.auth.getUser(authorization.slice(7));
  if (authError || !user) return reply({ error: "Invalid session" }, 401);
  const { data: profile } = await admin.from("profiles").select("role").eq("id", user.id).maybeSingle();
  if (user.id !== OWNER_USER_ID && profile?.role !== "admin") return reply({ error: "Administrator access required" }, 403);

  if (body.action === "admin-get") {
    const { data, error } = await admin.from("dns_providers")
      .select("id,name,description,host,path,ips,bootstraps,udp,tcp,doh,doq,display_order")
      .order("display_order", { ascending: true }).order("name", { ascending: true });
    if (error) return reply({ error: error.message }, 500);
    return reply({ providers: data ?? [] });
  }
  if (body.action === "delete") {
    if (!body.id || !/^[a-z0-9][a-z0-9_-]{1,59}$/.test(body.id)) return reply({ error: "Invalid provider ID" }, 400);
    const { error } = await admin.from("dns_providers").delete().eq("id", body.id);
    if (error) return reply({ error: error.message }, 500);
    return reply({ success: true });
  }
  if (body.action !== "upsert" || !body.provider) return reply({ error: "Unknown action" }, 400);

  const p = body.provider;
  const id = String(p.id ?? "").trim().toLowerCase();
  const name = String(p.name ?? "").trim();
  const description = String(p.description ?? "").trim();
  const host = String(p.host ?? "").trim();
  const path = String(p.path ?? "/dns-query").trim() || "/dns-query";
  const ips = Array.isArray(p.ips) ? p.ips.map(String).map(v => v.trim()).filter(Boolean) : [];
  const bootstraps = Array.isArray(p.bootstraps) ? p.bootstraps.map(String).map(v => v.trim()).filter(Boolean) : [];
  const validIp = (value: string) => /^[0-9a-fA-F:.]+$/.test(value) && value.includes(".") || /^[0-9a-fA-F:]+$/.test(value) && value.includes(":");
  if (!/^[a-z0-9][a-z0-9_-]{1,59}$/.test(id) || name.length < 1 || name.length > 60 ||
      description.length > 120 || !/^[a-zA-Z0-9.-]+$/.test(host) || host.length > 253 ||
      !path.startsWith("/") || path.length > 200 || ips.length < 1 || ips.length > 8 ||
      ips.some(v => !validIp(v)) || bootstraps.some(v => !validIp(v)) ||
      ![p.udp,p.tcp,p.doh,p.doq].some(v => v === true)) {
    return reply({ error: "Invalid DNS provider. Check its name, host, protocol, and IP addresses." }, 400);
  }
  const { data, error } = await admin.from("dns_providers").upsert({
    id,name,description,host,path,ips,bootstraps,
    udp:p.udp === true,tcp:p.tcp === true,doh:p.doh === true,doq:p.doq === true,
    display_order:Number.isFinite(p.display_order) ? p.display_order : 100,
    updated_at:new Date().toISOString(),
  }).select("id,name,description,host,path,ips,bootstraps,udp,tcp,doh,doq,display_order").single();
  if (error) return reply({ error: error.message }, 500);
  return reply({ success: true, provider: data });
});

function reply(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

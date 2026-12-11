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
const DEFAULT_PROVIDERS: Provider[] = [
  {id:"cloudflare",name:"Cloudflare",description:"Standard public DNS",host:"one.one.one.one",path:"/dns-query",ips:["1.1.1.1","1.0.0.1","2606:4700:4700::1111","2606:4700:4700::1001"],bootstraps:["1.1.1.1","1.0.0.1"],udp:true,tcp:true,doh:true,doq:false,display_order:10},
  {id:"google",name:"Google",description:"Standard public DNS",host:"dns.google",path:"/dns-query",ips:["8.8.8.8","8.8.4.4","2001:4860:4860::8888","2001:4860:4860::8844"],bootstraps:["8.8.8.8","8.8.4.4"],udp:true,tcp:true,doh:true,doq:true,display_order:20},
  {id:"quad9",name:"Quad9",description:"Malware blocking and DNSSEC",host:"dns.quad9.net",path:"/dns-query",ips:["9.9.9.9","149.112.112.112","2620:fe::fe","2620:fe::9"],bootstraps:["9.9.9.9","149.112.112.112"],udp:true,tcp:true,doh:true,doq:false,display_order:30},
  {id:"adguard",name:"AdGuard",description:"Ad and tracker blocking",host:"dns.adguard-dns.com",path:"/dns-query",ips:["94.140.14.14","94.140.15.15","2a10:50c0::ad1:ff","2a10:50c0::ad2:ff"],bootstraps:["94.140.14.14","94.140.15.15"],udp:true,tcp:true,doh:true,doq:true,display_order:40},
  {id:"opendns",name:"OpenDNS",description:"Standard public DNS",host:"doh.opendns.com",path:"/dns-query",ips:["208.67.222.222","208.67.220.220","2620:119:35::35","2620:119:53::53"],bootstraps:["146.112.41.2","2620:119:fc::2"],udp:true,tcp:true,doh:true,doq:false,display_order:50},
  {id:"cleanbrowsing",name:"CleanBrowsing Security",description:"Security filtering",host:"doh.cleanbrowsing.org",path:"/doh/security-filter",ips:["185.228.168.9","185.228.169.9","2a0d:2a00:1::2","2a0d:2a00:2::2"],bootstraps:["185.228.168.10","185.228.168.168"],udp:true,tcp:true,doh:true,doq:false,display_order:60},
];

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

  const { data: configRow, error: readError } = await admin.from("voidcore_appearance_config")
    .select("config").eq("id", 1).maybeSingle();
  if (readError) return reply({ error: readError.message }, 500);
  const config = (configRow?.config && typeof configRow.config === "object" && !Array.isArray(configRow.config))
    ? configRow.config as Record<string, unknown> : {};
  const providers = Array.isArray(config.dnsProviders)
    ? config.dnsProviders as Provider[] : DEFAULT_PROVIDERS;

  if (body.action === "public-get") return reply({ providers });

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply({ error: "Authentication required" }, 401);
  const { data: { user }, error: authError } = await admin.auth.getUser(authorization.slice(7));
  if (authError || !user) return reply({ error: "Invalid session" }, 401);
  const { data: profile } = await admin.from("profiles").select("role").eq("id", user.id).maybeSingle();
  const { data: accountResult } = await admin.auth.admin.getUserById(user.id);
  const storedSettings = accountResult.user?.app_metadata?.voidcore_admin;
  const access = user.id === OWNER_USER_ID || (!storedSettings && profile?.role === "admin")
    ? { full_access: true, manage_dns: true }
    : (storedSettings?.permissions && typeof storedSettings.permissions === "object"
        ? storedSettings.permissions as Record<string, boolean> : {});
  if (access.full_access !== true && access.manage_dns !== true) {
    return reply({ error: "manage dns permission required" }, 403);
  }

  if (body.action === "admin-get") return reply({ providers });
  let next: Provider[];
  if (body.action === "delete") {
    if (!body.id || !/^[a-z0-9][a-z0-9_-]{1,59}$/.test(body.id)) return reply({ error: "Invalid provider ID" }, 400);
    next = providers.filter(p => p.id !== body.id);
  } else if (body.action === "upsert" && body.provider) {
    const p = body.provider;
    const id = String(p.id ?? "").trim().toLowerCase();
    const name = String(p.name ?? "").trim();
    const description = String(p.description ?? "").trim();
    const host = String(p.host ?? "").trim();
    const path = String(p.path ?? "/dns-query").trim() || "/dns-query";
    const ips = Array.isArray(p.ips) ? p.ips.map(String).map(v => v.trim()).filter(Boolean) : [];
    const bootstraps = Array.isArray(p.bootstraps) ? p.bootstraps.map(String).map(v => v.trim()).filter(Boolean) : [];
    const validIp = (value: string) =>
      /^(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)(?:\.(?:25[0-5]|2[0-4]\d|1?\d?\d)){3})$/.test(value) ||
      (/^[0-9a-fA-F:]+$/.test(value) && value.includes(":") && value.length <= 45);
    const validHost = /^[a-zA-Z0-9.-]+$/.test(host) || validIp(host);
    if (!/^[a-z0-9][a-z0-9_-]{1,59}$/.test(id) || name.length < 1 || name.length > 60 ||
        description.length > 120 || !validHost || host.length > 253 ||
        !path.startsWith("/") || path.length > 200 || ips.length < 1 || ips.length > 8 ||
        ips.some(v => !validIp(v)) || bootstraps.some(v => !validIp(v)) ||
        ![p.udp,p.tcp,p.doh,p.doq].some(v => v === true)) {
      return reply({ error: "Invalid DNS provider. Check its name, host, protocol, and IP addresses." }, 400);
    }
    const normalized: Provider = {
      id,name,description,host,path,ips,bootstraps,
      udp:p.udp === true,tcp:p.tcp === true,doh:p.doh === true,doq:p.doq === true,
      display_order:Number.isFinite(p.display_order) ? p.display_order : 100,
    };
    next = [...providers.filter(item => item.id !== id), normalized]
      .sort((a,b) => (a.display_order ?? 100) - (b.display_order ?? 100));
  } else {
    return reply({ error: "Unknown action" }, 400);
  }

  const { error: writeError } = await admin.from("voidcore_appearance_config").upsert({
    id: 1,
    config: { ...config, dnsProviders: next },
    updated_at: new Date().toISOString(),
    updated_by: user.id,
  });
  if (writeError) return reply({ error: writeError.message }, 500);
  return reply({ success: true, providers: next });
});

function reply(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const OWNER_USER_ID = "94b075d7-2d97-40d0-86d8-22a1b075d473";
const TEXT_KEYS: Record<string, string[]> = {"home":["connectedUsersTitle","connectedUsersSubtitle","connectedUsersLoading","connectedUsersSignedOut","smartTitle","smartDescription","smartButton","smartFootnote","connectedTitle","connectedSubtitle","connectingTitle","connectingSubtitle","disconnectingTitle","disconnectingSubtitle","failedTitle","disconnectedTitle","disconnectedSubtitle","pingLabel","myIpLabel","myIpCloudflareLabel","lanIpLabel","lanIpCopyTooltip","lanIpCopied","pingTesting","pingTest","pingTimeout","connectButton","disconnectButton","cancelButton","loginRequiredTitle","loginRequiredBody","signInButton","notNowButton"],"connection":["connectionLabel","modeLabel","exitNodeLabel","regionLabel","connectionMasque","connectionHttps","modeNormal","exitNodeTor","transportTcp","regionFastest","modeProxy","modeVpn","exitNodeDefault","exitNodePsiphon"],"account":["accountHint","accountTitle","usernameLabel","emailLabel","passwordLabel","changePassword","resendVerification","cloudflareVerification","signOut","signIn","createAccount","verifyEmail","forgotPassword","sendCode","saveButton","cancelButton","accountServiceUnavailable","verifiedAccount","verificationPending","emailVerificationTitle","verificationCodeHint","resendCode","backButton","welcomeBack","resetPassword","sendRecoveryCode","secureAccess"],"settings":["settingsHint","resetSettings","resetSettingsConfirmTitle","resetSettingsConfirmBody","cancelButton","resetButton","sourceCode","openSourceLicense","themeMode","themeColor","systemTheme","lightTheme","darkTheme","saveButton","perAppProxy","tcpFragments","scanCleanIps","scanCleanIpsDescription","h2TcpFragments","h3UdpObfuscation","scanEndpoints","scanEndpointsMasque","udpObfuscation","getBridges","freshBridges","dnsServers","dnsMode","packetMode","sourceCodeDescription","linkCopied","openSourceLicenseDescription","deleteCustomDomain","customDomain","installCertificate","certificateInstalled","installButton","warpAccount","renewWarpAccount","masqueAccount","renewMasqueAccount","typeLabel","versionLabel","xrayCore","psiphonCore","torBundle","checkUpdates","latestRelease","updateGeoAssets","latestGeoAssets","importSettings","loadSettingsFromFile","importSettingsConfirm"],"navigation":["workspaceLabel","homeLabel","settingsLabel","accountLabel","adminDashboard","connectionHistory","logs","viewConfig","openMenu"]};

const DEFAULTS = {
  home: { title: "VOIDCORE", subtitle: "Your connection, your freedom.", fontSize: 18, scale: 100, accent: "#9B72F2" },
  connection: { title: "Connection", subtitle: "Secure connection status", fontSize: 18, scale: 100, accent: "#9B72F2" },
  account: { title: "Account", subtitle: "Manage your VOIDCORE ID", fontSize: 18, scale: 100, accent: "#9B72F2" },
  settings: { title: "Settings", subtitle: "Configure your experience", fontSize: 18, scale: 100, accent: "#9B72F2" },
  navigation: { title: "VOIDCORE VPN", subtitle: "Navigation menu", fontSize: 18, scale: 100, accent: "#9B72F2" },
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);
  let serviceKey: string | undefined;
  const raw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (raw) {
    try { serviceKey = (JSON.parse(raw) as Record<string, string>).default; }
    catch { return reply({ error: "Admin service secret configuration is invalid" }, 500); }
  }
  serviceKey ??= Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!serviceKey) return reply({ error: "Admin service is not configured" }, 500);
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey, { auth: { persistSession: false } });
  let body: { action?: string; config?: Record<string, unknown> };
  try { body = await req.json(); } catch { return reply({ error: "Invalid request body" }, 400); }

  // Appearance is public app configuration, so even signed-out users can read it.
  if (body.action === "get") {
    const { data, error } = await admin.from("voidcore_appearance_config")
      .select("config,updated_at").eq("id", 1).maybeSingle();
    if (error) return reply({ error: error.message }, 500);
    return reply({ config: data?.config ?? DEFAULTS, updated_at: data?.updated_at ?? null });
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply({ error: "Authentication required" }, 401);
  const { data: { user }, error: authError } = await admin.auth.getUser(authorization.slice(7));
  if (authError || !user) return reply({ error: "Invalid session" }, 401);

  const { data: profile } = await admin.from("profiles").select("role").eq("id", user.id).maybeSingle();
  const { data: accountResult } = await admin.auth.admin.getUserById(user.id);
  const storedSettings = accountResult.user?.app_metadata?.voidcore_admin;
  const access = user.id === OWNER_USER_ID || (!storedSettings && profile?.role === "admin")
    ? { full_access: true, manage_appearance: true }
    : (storedSettings?.permissions && typeof storedSettings.permissions === "object"
        ? storedSettings.permissions as Record<string, boolean> : {});
  if (access.full_access !== true && access.manage_appearance !== true) {
    return reply({ error: "manage appearance permission required" }, 403);
  }
  const { data: existingConfigRow } = await admin.from("voidcore_appearance_config")
    .select("config").eq("id", 1).maybeSingle();
  const existingConfig = existingConfigRow?.config && typeof existingConfigRow.config === "object"
    ? existingConfigRow.config as Record<string, unknown> : {};
  const preservedDns = Array.isArray(existingConfig.dnsProviders)
    ? { dnsProviders: existingConfig.dnsProviders } : {};

  if (body.action === "reset") {
    const { data, error } = await admin.from("voidcore_appearance_config").upsert({
      id: 1, config: { ...DEFAULTS, ...preservedDns }, updated_at: new Date().toISOString(), updated_by: user.id,
    }).select("config,updated_at").single();
    if (error) return reply({ error: error.message }, 500);
    return reply({ success: true, config: data.config, updated_at: data.updated_at });
  }

  if (body.action !== "update" || !body.config || typeof body.config !== "object") {
    return reply({ error: "Invalid appearance settings" }, 400);
  }
  const clean: Record<string, unknown> = {};
  for (const key of Object.keys(DEFAULTS)) {
    const value = body.config[key] as Record<string, unknown> | undefined;
    if (!value || typeof value !== "object") return reply({ error: `Missing ${key} settings` }, 400);
    const title = String(value.title ?? "").trim();
    const subtitle = String(value.subtitle ?? "").trim();
    const fontSize = Number(value.fontSize);
    const scale = Number(value.scale);
    const accent = String(value.accent ?? "");
    if (title.length > 60 || subtitle.length > 160 || !Number.isInteger(fontSize) || fontSize < 12 || fontSize > 30 ||
        !Number.isInteger(scale) || scale < 80 || scale > 120 || !/^#[0-9A-Fa-f]{6}$/.test(accent)) {
      return reply({ error: `Invalid settings for ${key}` }, 400);
    }
    const rawTexts = value.texts && typeof value.texts === "object" && !Array.isArray(value.texts) ? value.texts as Record<string, unknown> : {};
    const texts: Record<string, string> = {};
    for (const textKey of TEXT_KEYS[key] ?? []) {
      const textValue = rawTexts[textKey];
      if (typeof textValue === "string" && textValue.length <= 240) texts[textKey] = textValue.trim();
      else if (textValue !== undefined) return reply({ error: `Invalid text setting for ${key}: ${textKey}` }, 400);
    }
    clean[key] = { title, subtitle, fontSize, scale, accent: accent.toUpperCase(), texts };
  }
  Object.assign(clean, preservedDns);
  const { data, error } = await admin.from("voidcore_appearance_config").upsert({
    id: 1, config: clean, updated_at: new Date().toISOString(), updated_by: user.id,
  }).select("config,updated_at").single();
  if (error) return reply({ error: error.message }, 500);
  return reply({ success: true, config: data.config, updated_at: data.updated_at });
});

function reply(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

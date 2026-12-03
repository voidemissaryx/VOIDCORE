import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const encoder = new TextEncoder();
const decoder = new TextDecoder();

function respond(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function toBase64(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary);
}

function fromBase64(value: string): Uint8Array {
  const binary = atob(value);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

async function encryptionKey(): Promise<CryptoKey> {
  const encoded = Deno.env.get("CLOUDFLARE_TOKEN_ENCRYPTION_KEY");
  if (!encoded) throw new Error("Cloudflare credential encryption is not configured");
  const raw = fromBase64(encoded);
  if (raw.length !== 32) throw new Error("Encryption key must decode to exactly 32 bytes");
  return crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]);
}

async function encrypt(value: string): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const encrypted = await crypto.subtle.encrypt(
    { name: "AES-GCM", iv },
    await encryptionKey(),
    encoder.encode(value),
  );
  return JSON.stringify({ v: 1, iv: toBase64(iv), data: toBase64(new Uint8Array(encrypted)) });
}

async function decrypt(value: string): Promise<string> {
  const envelope = JSON.parse(value);
  if (envelope?.v !== 1 || typeof envelope.iv !== "string" || typeof envelope.data !== "string") {
    throw new Error("Unsupported encrypted credential format");
  }
  const plain = await crypto.subtle.decrypt(
    { name: "AES-GCM", iv: fromBase64(envelope.iv) },
    await encryptionKey(),
    fromBase64(envelope.data),
  );
  return decoder.decode(plain);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return respond({ error: "Method not allowed" }, 405);

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return respond({ error: "Authentication required" }, 401);
  }

  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anonKey || !serviceKey) return respond({ error: "Service is not configured" }, 503);

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false },
  });
  const { data: { user }, error: authError } = await userClient.auth.getUser();
  if (authError || !user) return respond({ error: "Invalid session" }, 401);

  let body: { action?: string; token?: string; cloudflareAccountId?: string; cloudflareAccountName?: string; email?: string };
  try {
    body = await req.json();
  } catch {
    return respond({ error: "Invalid request body" }, 400);
  }

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

  try {
    if (body.action === "save") {
      const token = body.token?.trim();
      if (!token || token.length > 4096) {
        return respond({ error: "A valid Cloudflare API token is required" }, 400);
      }

      // Verify the credential before accepting it; never persist an unverified token.
      const cfResponse = await fetch("https://api.cloudflare.com/client/v4/user", {
        headers: { Authorization: `Bearer ${token}` },
      });
      const cfPayload = await cfResponse.json();
      if (!cfResponse.ok || cfPayload.success !== true) {
        return respond({ error: "Cloudflare API token could not be verified" }, 400);
      }

      const sealed = await encrypt(JSON.stringify({
        token,
        cloudflareAccountId: typeof body.cloudflareAccountId === "string"
          ? body["cloudflareAccountId"].slice(0, 128) : "",
        cloudflareAccountName: typeof body.cloudflareAccountName === "string"
          ? body["cloudflareAccountName"].slice(0, 128) : "",
        email: typeof body["email"] === "string" ? body["email"].slice(0, 254) : "",
      }));
      const { error } = await admin.from("profiles")
        .update({ cloudflare_token_ciphertext: sealed })
        .eq("id", user.id);
      if (error) return respond({ error: "Could not save Cloudflare credential" }, 500);
      return respond({ saved: true });
    }

    if (body.action === "get") {
      const { data, error } = await admin.from("profiles")
        .select("cloudflare_token_ciphertext")
        .eq("id", user.id)
        .maybeSingle();
      if (error) return respond({ error: "Could not load Cloudflare credential" }, 500);
      if (!data?.cloudflare_token_ciphertext) return respond({ configured: false });
      const credential = JSON.parse(await decrypt(data.cloudflare_token_ciphertext));
      if (typeof credential?.token !== "string" || !credential.token) {
        return respond({ error: "Stored Cloudflare credential is invalid" }, 500);
      }
      return respond({ configured: true, ...credential });
    }

    if (body.action === "delete") {
      const { error } = await admin.from("profiles")
        .update({ cloudflare_token_ciphertext: null })
        .eq("id", user.id);
      if (error) return respond({ error: "Could not remove Cloudflare credential" }, 500);
      return respond({ deleted: true });
    }

    return respond({ error: "Unsupported action" }, 400);
  } catch (error) {
    console.error("Cloudflare credential operation failed", error);
    return respond({ error: "Cloudflare credential service is unavailable" }, 500);
  }
});

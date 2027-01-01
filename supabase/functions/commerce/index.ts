import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const OWNER_USER_ID = "94b075d7-2d97-40d0-86d8-22a1b075d473";
type TransactionalEmailLine = {
  name: string;
  detail?: string;
  quantity?: number;
  priceToman?: number;
};

const escapeEmailHtml = (value: unknown) => String(value ?? "").replace(/[&<>"']/g, (char) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
}[char] ?? char));

const sendTransactionalEmail = async (input: {
  to: string;
  name: string;
  kind: "order_placed" | "purchase_successful";
  orderId?: string;
  items: TransactionalEmailLine[];
  totalToman: number;
  paymentMethod?: string;
}): Promise<boolean> => {
  const apiKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("EMAIL_FROM");
  if (!apiKey || !from) {
    console.warn("[commerce] transactional email skipped: RESEND_API_KEY or EMAIL_FROM is not configured");
    return false;
  }

  const placed = input.kind === "order_placed";
  const label = placed ? "ORDER PLACED" : "PURCHASE SUCCESSFUL";
  const heading = placed ? "Your order has been placed" : "Your purchase is successful";
  const intro = placed
    ? "We received your order and payment receipt. Our team will review the transfer and send another confirmation when your purchase is approved."
    : "Your payment is confirmed and your purchase has been completed. Your subscription or VCoins are being delivered to your VOIDCORE account.";
  const money = (value: number) => Math.max(0, Math.round(value)).toLocaleString("en-US") + " Toman";
  const reference = input.orderId ? input.orderId.slice(0, 8).toUpperCase() : "VOIDCORE";
  const itemRows = input.items.map((item) => {
    const quantity = Math.max(1, Math.floor(item.quantity ?? 1));
    return `<tr>
      <td style="padding:14px 0;border-bottom:1px solid #30283e;color:#f4efff;font-size:14px;">
        <strong>${escapeEmailHtml(item.name)}</strong>
        ${item.detail ? `<div style="margin-top:4px;color:#a99dbb;font-size:12px;">${escapeEmailHtml(item.detail)}</div>` : ""}
        ${quantity > 1 ? `<div style="margin-top:4px;color:#a99dbb;font-size:12px;">Quantity: ${quantity}</div>` : ""}
      </td>
      <td align="right" style="padding:14px 0;border-bottom:1px solid #30283e;color:#f4efff;font-size:13px;white-space:nowrap;">
        ${item.priceToman == null ? "" : money(item.priceToman * quantity)}
      </td>
    </tr>`;
  }).join("");
  const subject = placed ? "VOIDCORE | Order Placed" : "VOIDCORE | Purchase Successful";
  const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;padding:32px 12px;background:#090711;font-family:Arial,Helvetica,sans-serif;color:#f4efff;">
  <div style="max-width:560px;margin:0 auto;">
    <div style="padding:8px 4px 22px;text-align:center;">
      <div style="display:inline-block;padding:10px 15px;border-radius:14px;background:#241638;border:1px solid #49316b;color:#c7a6ff;font-size:18px;font-weight:800;letter-spacing:2px;">VOIDCORE</div>
      <div style="margin-top:8px;color:#8f829f;font-size:11px;letter-spacing:2px;">VPN · STORE NOTIFICATION</div>
    </div>
    <div style="padding:30px 26px;background:#15111f;border:1px solid #302442;border-radius:20px;">
      <div style="display:inline-block;padding:7px 11px;border-radius:999px;background:${placed ? "#34250f" : "#1d3328"};color:${placed ? "#ffc96b" : "#8ce0ae"};font-size:10px;font-weight:800;letter-spacing:1.2px;">${label}</div>
      <h1 style="margin:18px 0 10px;color:#fff;font-size:25px;line-height:1.25;">${heading}</h1>
      <p style="margin:0;color:#b9aec8;font-size:14px;line-height:1.75;">Hello ${escapeEmailHtml(input.name)},<br>${intro}</p>
      <div style="margin:22px 0;padding:13px 15px;background:#0e0b15;border:1px solid #302442;border-radius:12px;">
        <div style="color:#8f829f;font-size:10px;letter-spacing:1px;">ORDER REFERENCE</div>
        <div style="margin-top:5px;color:#e9ddff;font-size:15px;font-weight:800;letter-spacing:1px;">${reference}</div>
      </div>
      <div style="color:#cdb9ed;font-size:11px;font-weight:800;letter-spacing:1px;">ORDER SUMMARY</div>
      <table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="margin-top:8px;border-collapse:collapse;">${itemRows}</table>
      <div style="display:flex;justify-content:space-between;gap:12px;margin-top:18px;padding-top:14px;border-top:1px solid #49385c;">
        <span style="color:#b9aec8;font-size:13px;">Total</span>
        <strong style="color:#fff;font-size:16px;">${money(input.totalToman)}</strong>
      </div>
      ${input.paymentMethod ? `<div style="margin-top:12px;color:#8f829f;font-size:11px;">Payment method: ${escapeEmailHtml(input.paymentMethod)}</div>` : ""}
    </div>
    <div style="padding:20px 8px;text-align:center;color:#756b82;font-size:11px;line-height:1.7;">
      This is an automated message from VOIDCORE. Please do not reply to this email.<br>
      © VOIDCORE VPN
    </div>
  </div>
</body></html>`;
  const textBody = [
    "VOIDCORE - " + label,
    heading,
    "Hello " + input.name + ",",
    intro,
    "Order reference: " + reference,
    ...input.items.map((item) => item.name + (item.detail ? " (" + item.detail + ")" : "")),
    "Total: " + money(input.totalToman),
  ].join("\n");

  try {
    const response = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { "Authorization": "Bearer " + apiKey, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to: [input.to], subject, html, text: textBody }),
    });
    if (!response.ok) {
      console.error("[commerce] transactional email provider returned status", response.status);
      return false;
    }
    return true;
  } catch (error) {
    console.error("[commerce] transactional email request failed", error instanceof Error ? error.message : "unknown error");
    return false;
  }
};

const reply = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);
  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply({ error: "Authentication required" }, 401);

  const url = Deno.env.get("SUPABASE_URL");
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ??
    (() => {
      try { return JSON.parse(Deno.env.get("SUPABASE_SECRET_KEYS") ?? "{}").default; } catch { return undefined; }
    })();
  if (!url || !serviceKey) return reply({ error: "Commerce service is not configured" }, 500);

  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });
  const userClient = createClient(url, serviceKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false },
  });
  const { data: { user }, error: authError } = await admin.auth.getUser(authorization.slice(7));
  if (authError || !user) return reply({ error: "Invalid session" }, 401);
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return reply({ error: "Invalid request body" }, 400); }
  const actionError = (message: string, status = 400) => {
    console.error("[commerce]", String(body.action ?? "unknown"), message);
    return reply({ error: message }, status);
  };

  let cachedPermissions: Record<string, unknown> | null = null;
  let cachedIsProfileAdmin = false;
  const loadAdminPermissions = async () => {
    if (cachedPermissions) return cachedPermissions;
    const { data: profile } = await admin.from("profiles").select("role").eq("id", user.id).maybeSingle();
    cachedIsProfileAdmin = profile?.role === "admin";
    const { data: authUser } = await admin.auth.admin.getUserById(user.id);
    const root = authUser.user?.app_metadata?.voidcore_admin;
    const raw = root && typeof root === "object" ? (root as Record<string, unknown>).permissions : null;
    cachedPermissions = raw && typeof raw === "object" ? raw as Record<string, unknown> : {};
    return cachedPermissions;
  };
  const hasPermission = async (permission: string) => {
    if (user.id === OWNER_USER_ID) return true;
    const permissions = await loadAdminPermissions();
    return cachedIsProfileAdmin || permissions.full_access === true || permissions[permission] === true;
  };
  const requirePermission = async (permission: string) =>
    (await hasPermission(permission)) ? null : reply({ error: "Missing permission: " + permission }, 403);
  const requireAnyPermission = async (required: string[]) => {
    for (const permission of required) if (await hasPermission(permission)) return null;
    return reply({ error: "Administrator permission required" }, 403);
  };

  switch (body.action) {
    case "payment-settings": {
      const { data, error } = await admin.from("store_payment_settings")
        .select("id,card_number,cardholder_name,card_color,bank_logo_path,updated_at")
        .eq("id", 1).maybeSingle();
      if (error) return actionError(error.message);
      if (!data) return reply({ settings: null });
      let bankLogoUrl: string | null = null;
      if (data.bank_logo_path) {
        const { data: signed, error: signError } = await admin.storage
          .from("store-assets").createSignedUrl(data.bank_logo_path, 3600);
        if (signError) return actionError(signError.message);
        bankLogoUrl = signed?.signedUrl ?? null;
      }
      return reply({ settings: { ...data, bank_logo_url: bankLogoUrl } });
    }
    case "admin-save-payment-settings": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const cardNumber = String(body.cardNumber ?? "").replace(/\D/g, "");
      const cardholderName = String(body.cardholderName ?? "").trim();
      const cardColor = String(body.cardColor ?? "");
      const logoBase64 = String(body.logoBase64 ?? "");
      const logoMime = String(body.logoMime ?? "");
      if (!/^\d{16}$/.test(cardNumber) || cardholderName.length < 2 ||
          cardholderName.length > 100 || !/^#[0-9A-Fa-f]{6}$/.test(cardColor)) {
        return reply({ error: "Enter a valid 16-digit card number, cardholder name, and card color" }, 400);
      }
      const { data: current, error: currentError } = await admin.from("store_payment_settings")
        .select("bank_logo_path").eq("id", 1).maybeSingle();
      if (currentError) return actionError(currentError.message);
      let bankLogoPath = current?.bank_logo_path ?? null;
      if (logoBase64) {
        if (logoBase64.length > 3 * 1024 * 1024 ||
            !["image/jpeg", "image/png", "image/webp"].includes(logoMime)) {
          return reply({ error: "Bank logo must be a JPG, PNG, or WEBP image up to 2 MB" }, 400);
        }
        let binary: string;
        try { binary = atob(logoBase64); } catch { return reply({ error: "Invalid bank logo image data" }, 400); }
        if (!binary.length || binary.length > 2 * 1024 * 1024) {
          return reply({ error: "Bank logo must be a valid image up to 2 MB" }, 400);
        }
        const bytes = new Uint8Array(binary.length);
        for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
        const extension = logoMime === "image/jpeg" ? "jpg" : logoMime === "image/png" ? "png" : "webp";
        bankLogoPath = "bank-card/logo-" + crypto.randomUUID() + "." + extension;
        const { error: uploadError } = await admin.storage.from("store-assets").upload(
          bankLogoPath, bytes, { contentType: logoMime, cacheControl: "3600", upsert: false },
        );
        if (uploadError) return actionError(uploadError.message);
      }
      const { data, error } = await admin.from("store_payment_settings").upsert({
        id: 1, card_number: cardNumber, cardholder_name: cardholderName,
        card_color: cardColor, bank_logo_path: bankLogoPath, updated_by: user.id,
        updated_at: new Date().toISOString(),
      }).select("id,card_number,cardholder_name,card_color,bank_logo_path,updated_at").single();
      if (error) return actionError(error.message);
      let bankLogoUrl: string | null = null;
      if (data.bank_logo_path) {
        const { data: signed, error: signError } = await admin.storage
          .from("store-assets").createSignedUrl(data.bank_logo_path, 3600);
        if (signError) return actionError(signError.message);
        bankLogoUrl = signed?.signedUrl ?? null;
      }
      return reply({ settings: { ...data, bank_logo_url: bankLogoUrl } });
    }
    case "products": {
      const { data, error } = await admin.from("store_products").select("*").eq("enabled", true).order("sort_order");
      if (error) return actionError(error.message);
      return reply({ products: data ?? [] });
    }
    case "my-orders": {
      const { data, error } = await admin.from("store_orders").select("*").eq("user_id", user.id).order("created_at", { ascending: false }).limit(100);
      if (error) return actionError(error.message);
      return reply({ orders: data ?? [] });
    }
    case "my-payments": {
      const { data, error } = await admin.from("store_payments").select("*").eq("user_id", user.id).order("created_at", { ascending: false }).limit(100);
      if (error) return actionError(error.message);
      return reply({ payments: data ?? [] });
    }
    case "wallet": {
      const { data, error } = await admin.from("vcoin_wallets").select("balance").eq("user_id", user.id).maybeSingle();
      if (error) return actionError(error.message);
      return reply({ balance: data?.balance ?? 0 });
    }
    case "entitlement": {
      const { data, error } = await userClient.rpc("voidcore_get_entitlement", { p_user_id: user.id });
      if (error) return actionError(error.message);
      const { data: queuedPlans, error: queueError } = await admin.rpc(
        "voidcore_get_queued_subscriptions", { p_user_id: user.id },
      );
      if (queueError) return actionError(queueError.message);
      return reply({ entitlement: data, queuedPlans: Array.isArray(queuedPlans) ? queuedPlans : [] });
    }
    case "cancel-gift-card-plan": {
      const { data, error } = await userClient.rpc("voidcore_cancel_gift_card_plan", { p_user_id: user.id });
      if (error) return actionError(error.message);
      return reply({ success: true, entitlement: data });
    }
    case "record-usage": {
      const delta = Number(body.deltaBytes ?? 0);
      if (!Number.isSafeInteger(delta) || delta < 0 || delta > 1073741824) {
        return actionError("Invalid usage delta");
      }
      const { data, error } = await userClient.rpc("voidcore_record_usage", {
        p_user_id: user.id, p_delta_bytes: delta,
      });
      if (error) return actionError(error.message);
      return reply({ entitlement: data });
    }
    case "create-cart-vcoin-order": {
      const fullName = String(body.fullName ?? "").trim();
      const email = String(body.email ?? "").trim();
      const items = Array.isArray(body.items) ? body.items as Array<Record<string, unknown>> : [];
      if (fullName.length < 2 || !/^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/.test(email) ||
          items.length < 1 || items.length > 20) {
        return reply({ error: "Invalid subscription cart details" }, 400);
      }
      const normalizedItems: Array<{ productId: string; months: number; quantity: number }> = [];
      const emailItems: TransactionalEmailLine[] = [];
      let subtotal = 0;
      for (const entry of items) {
        const productId = String(entry.productId ?? "");
        const months = Number(entry.months ?? 0);
        const quantity = Number(entry.quantity ?? 1);
        if (!productId || ![1, 3, 6, 12].includes(months) ||
            !Number.isSafeInteger(quantity) || quantity !== 1) {
          return reply({ error: "VCoin checkout supports one unit per subscription" }, 400);
        }
        const { data: product, error: productError } = await admin.from("store_products")
          .select("id,type,name,prices,enabled").eq("id", productId).eq("enabled", true).maybeSingle();
        if (productError || !product || product.type !== "subscription") {
          return reply({ error: "VCoin cart only supports enabled subscription plans" }, 404);
        }
        const unitPrice = Number(product.prices?.[String(months)] ?? 0);
        if (!Number.isSafeInteger(unitPrice) || unitPrice <= 0) {
          return reply({ error: "A subscription price is not configured" }, 400);
        }
        subtotal += unitPrice;
        if (!Number.isSafeInteger(subtotal)) return reply({ error: "Cart total is too large" }, 400);
        normalizedItems.push({ productId, months, quantity });
        emailItems.push({ name: String(product.name), detail: months + (months === 1 ? " month" : " months"), quantity: 1, priceToman: unitPrice });
      }

      let discount = 0;
      const promoCode = String(body.promoCode ?? "").trim().toUpperCase().replaceAll(" ", "");
      let reservedPromo: { code: string; usedCount: number } | null = null;
      if (promoCode) {
        const { data: promo, error: promoError } = await admin.from("store_promo_codes")
          .select("*").eq("code", promoCode).eq("enabled", true).maybeSingle();
        if (promoError || !promo || (promo.expires_at && Date.parse(promo.expires_at) < Date.now()) ||
            (promo.max_uses > 0 && promo.used_count >= promo.max_uses)) {
          return reply({ error: "Promo code is invalid, expired, or unavailable" }, 400);
        }
        discount = promo.discount_kind === "percent"
          ? Math.round(subtotal * Number(promo.discount_value) / 100)
          : Number(promo.discount_value);
        discount = Math.max(0, Math.min(subtotal, discount));
        const { error: reserveError } = await admin.from("store_promo_codes")
          .update({ used_count: Number(promo.used_count) + 1 }).eq("code", promoCode)
          .eq("used_count", promo.used_count);
        if (reserveError) return reply({ error: "Promo code could not be reserved; please retry" }, 409);
        reservedPromo = { code: promoCode, usedCount: Number(promo.used_count) };
      }

      const { data: result, error: purchaseError } = await admin.rpc("voidcore_purchase_cart_vcoin", {
        p_user_id: user.id,
        p_items: normalizedItems,
        p_full_name: fullName,
        p_email: email,
        p_discount_toman: discount,
      });
      if (purchaseError) {
        if (reservedPromo) {
          await admin.from("store_promo_codes").update({ used_count: reservedPromo.usedCount })
            .eq("code", reservedPromo.code).eq("used_count", reservedPromo.usedCount + 1);
        }
        const message = purchaseError.message.includes("INSUFFICIENT_VCOINS")
          ? "Not enough VCoins in your wallet"
          : purchaseError.message;
        return reply({ error: message }, 400);
      }
      const totalToman = Number(result?.total_toman ?? subtotal - discount);
      const emailSent = await sendTransactionalEmail({
        to: email, name: fullName, kind: "purchase_successful",
        orderId: String(result?.orders?.[0]?.id ?? ""),
        items: emailItems, totalToman, paymentMethod: "VCoin",
      });
      return reply({
        orders: result?.orders ?? [],
        walletBalance: result?.wallet_balance,
        vcoinsCharged: result?.vcoins_charged,
        total: totalToman,
        discount: result?.discount_toman ?? discount,
        paid: true,
        emailSent,
      });
    }
    case "create-cart-order": {
      const fullName = String(body.fullName ?? "").trim();
      const email = String(body.email ?? "").trim();
      const receiptPath = String(body.receiptPath ?? "").trim();
      const items = Array.isArray(body.items) ? body.items as Array<Record<string, unknown>> : [];
      if (fullName.length < 2 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
          items.length < 1 || items.length > 20 ||
          !receiptPath.startsWith(user.id + "/") || receiptPath.length > 500) {
        return reply({ error: "Invalid cart details or missing payment receipt" }, 400);
      }
      const { data: receiptCheck, error: receiptError } = await admin.storage
        .from("payment-receipts").createSignedUrl(receiptPath, 60);
      if (receiptError || !receiptCheck?.signedUrl) {
        return reply({ error: "Payment receipt upload was not found. Please upload it again." }, 400);
      }
      const normalizedItems: Array<{ productId: string; months: number; quantity: number }> = [];
      const emailItems: TransactionalEmailLine[] = [];
      let subtotal = 0;
      for (const entry of items) {
        const productId = String(entry.productId ?? "");
        const months = Number(entry.months ?? 0);
        const quantity = Number(entry.quantity ?? 1);
        if (!productId || !Number.isSafeInteger(months) || ![0,1,3,6,12].includes(months) ||
            !Number.isSafeInteger(quantity) || quantity < 1 || quantity > 99) {
          return reply({ error: "Invalid cart item or quantity" }, 400);
        }
        const { data: product, error: productError } = await admin.from("store_products")
          .select("id,type,name,price_toman,volume_bytes,prices,enabled").eq("id", productId).eq("enabled", true).maybeSingle();
        if (productError || !product) return reply({ error: "A cart product is unavailable" }, 404);
        if ((product.type === "coin" && months !== 0) ||
            (product.type === "subscription" && (!([1,3,6,12].includes(months) || quantity !== 1))) ||
            (product.type !== "coin" && quantity !== 1)) {
          return reply({ error: "Invalid billing period or quantity for " + product.name }, 400);
        }
        const unitPrice = product.type === "coin" ? Number(product.price_toman ?? 0) : Number(product.prices?.[String(months)] ?? 0);
        const price = unitPrice * quantity;
        if (!Number.isSafeInteger(price) || price <= 0) return reply({ error: "A cart product has no configured price" }, 400);
        subtotal += price;
        if (!Number.isSafeInteger(subtotal)) return reply({ error: "Cart total is too large" }, 400);
        normalizedItems.push({ productId, months, quantity });
        emailItems.push({
          name: String(product.name),
          detail: product.type === "coin" ? "VCoin package" : months + (months === 1 ? " month" : " months"),
          quantity,
          priceToman: unitPrice,
        });
      }
      let discount = 0;
      const promoCode = String(body.promoCode ?? "").trim().toUpperCase().replaceAll(" ", "");
      let reservedPromo: { code: string; usedCount: number } | null = null;
      if (promoCode) {
        const { data: promo, error: promoError } = await admin.from("store_promo_codes")
          .select("*").eq("code", promoCode).eq("enabled", true).maybeSingle();
        if (promoError || !promo || (promo.expires_at && Date.parse(promo.expires_at) < Date.now()) ||
            (promo.max_uses > 0 && promo.used_count >= promo.max_uses)) {
          return reply({ error: "Promo code is invalid, expired, or unavailable" }, 400);
        }
        discount = promo.discount_kind === "percent"
          ? Math.round(subtotal * Number(promo.discount_value) / 100)
          : Number(promo.discount_value);
        discount = Math.max(0, Math.min(subtotal, discount));
        const { error: reserveError } = await admin.from("store_promo_codes")
          .update({ used_count: Number(promo.used_count) + 1 }).eq("code", promoCode)
          .eq("used_count", promo.used_count);
        if (reserveError) return reply({ error: "Promo code could not be reserved; please retry" }, 409);
        reservedPromo = { code: promoCode, usedCount: Number(promo.used_count) };
      }
      const { data: result, error: cartError } = await admin.rpc("voidcore_create_cart_orders", {
        p_user_id: user.id,
        p_items: normalizedItems,
        p_full_name: fullName,
        p_email: email,
        p_receipt_path: receiptPath,
        p_discount_toman: discount,
      });
      if (cartError) {
        if (reservedPromo) {
          await admin.from("store_promo_codes").update({ used_count: reservedPromo.usedCount + 0 })
            .eq("code", reservedPromo.code).eq("used_count", reservedPromo.usedCount + 1);
        }
        const message = cartError.message.includes("ACTIVE_PLAN_DOWNGRADE_NOT_ALLOWED")
          ? "Your current subscription is still active. You can buy a lower plan after it expires."
          : cartError.message;
        return reply({ error: message }, 400);
      }
      const totalToman = Number(result?.total_toman ?? subtotal - discount);
      const emailSent = await sendTransactionalEmail({
        to: email, name: fullName, kind: "order_placed",
        orderId: String(result?.orders?.[0]?.id ?? ""),
        items: emailItems, totalToman, paymentMethod: "Card to Card",
      });
      return reply({ orders: result?.orders ?? [], total: totalToman, discount: result?.discount_toman ?? discount, emailSent });
    }
    case "create-order": {
      const productId = String(body.productId ?? "");
      const fullName = String(body.fullName ?? "").trim();
      const email = String(body.email ?? "").trim();
      const method = String(body.paymentMethod ?? "");
      const months = Number(body.months ?? 0);
      const receiptPath = String(body.receiptPath ?? "").trim();
      if (!productId || fullName.length < 2 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
          !["card_to_card", "zibal", "crypto", "buy_with_vcoin"].includes(method) || ![0, 1, 3, 6, 12].includes(months) ||
          (method === "card_to_card" && (!receiptPath.startsWith(user.id + "/") || receiptPath.length > 500))) {
        return reply({ error: "Invalid order details or missing payment receipt" }, 400);
      }
      if (method === "card_to_card") {
        const { data: receiptCheck, error: receiptError } = await admin.storage
          .from("payment-receipts").createSignedUrl(receiptPath, 60);
        if (receiptError || !receiptCheck?.signedUrl) {
          return reply({ error: "Payment receipt upload was not found. Please upload it again." }, 400);
        }
      }
      const { data: product, error: productError } = await admin.from("store_products").select("*").eq("id", productId).eq("enabled", true).maybeSingle();
      if (productError || !product) return reply({ error: "Product is unavailable" }, 404);
      const price = product.type === "coin" ? Number(product.price_toman ?? 0) : Number(product.prices?.[String(months)] ?? 0);
      if (!Number.isSafeInteger(price) || price <= 0) return reply({ error: "Product price is not configured" }, 400);
      let discount = 0;
      const promoCode = String(body.promoCode ?? "").trim().toUpperCase().replaceAll(" ", "");
      if (promoCode) {
        const { data: promo, error: promoError } = await admin.from("store_promo_codes")
          .select("*").eq("code", promoCode).eq("enabled", true).maybeSingle();
        if (promoError || !promo || (promo.expires_at && Date.parse(promo.expires_at) < Date.now()) ||
            (promo.max_uses > 0 && promo.used_count >= promo.max_uses)) {
          return reply({ error: "Promo code is invalid, expired, or unavailable" }, 400);
        }
        discount = promo.discount_kind === "percent"
          ? Math.round(price * Number(promo.discount_value) / 100)
          : Number(promo.discount_value);
        discount = Math.max(0, Math.min(price, discount));
        const { error: promoUpdateError } = await admin.from("store_promo_codes")
          .update({ used_count: Number(promo.used_count) + 1 }).eq("code", promoCode)
          .eq("used_count", promo.used_count);
        if (promoUpdateError) return reply({ error: "Promo code could not be reserved; please retry" }, 409);
      }
      if (method === "buy_with_vcoin") {
        if (product.type !== "subscription" || ![1, 3, 6, 12].includes(months)) {
          return reply({ error: "VCoin can only be used to purchase subscriptions" }, 400);
        }
        const { data: result, error: vcoinError } = await admin.rpc("voidcore_purchase_subscription_vcoin", {
          p_user_id: user.id,
          p_product_id: product.id,
          p_months: months,
          p_full_name: fullName,
          p_email: email,
          p_discount_toman: discount,
        });
        if (vcoinError) {
          const message = vcoinError.message.includes("INSUFFICIENT_VCOINS")
            ? "Not enough VCoins in your wallet"
            : vcoinError.message;
          return reply({ error: message }, 400);
        }
        const emailSent = await sendTransactionalEmail({
          to: email, name: fullName, kind: "purchase_successful",
          orderId: String(result?.order?.id ?? ""),
          items: [{ name: String(product.name), detail: months + (months === 1 ? " month" : " months"), quantity: 1, priceToman: price - discount }],
          totalToman: price - discount, paymentMethod: "VCoin",
        });
        return reply({ order: result?.order, walletBalance: result?.wallet_balance, vcoinsCharged: result?.vcoins_charged, paid: true, emailSent });
      }
      if (method !== "card_to_card") return reply({ error: "This payment method is not available yet" }, 400);
      const orderPayload = {
        user_id: user.id, product_id: product.id, product_name: product.name,
        product_type: product.type, quantity: 1, months, full_name: fullName, email,
        payment_method: method,
        receipt_path: method === "card_to_card" ? receiptPath : null,
        original_price_toman: price, discount_toman: discount,
        final_price_toman: price - discount, status: "Pending payment", payment_status: "Awaiting payment",
      };
      const { data: order, error } = await admin.from("store_orders").insert(orderPayload).select("*").single();
      if (error) return actionError(error.message);
      const { error: paymentError } = await admin.from("store_payments").insert({
        order_id: order.id, user_id: user.id, amount_toman: price - discount, method,
        status: "Awaiting payment",
      });
      if (paymentError) {
        await admin.from("store_orders").delete().eq("id", order.id);
        return reply({ error: paymentError.message }, 400);
      }
      const emailSent = await sendTransactionalEmail({
        to: email, name: fullName, kind: "order_placed",
        orderId: String(order.id),
        items: [{ name: String(product.name), detail: product.type === "subscription" ? months + (months === 1 ? " month" : " months") : "VCoin package", quantity: 1, priceToman: price - discount }],
        totalToman: price - discount, paymentMethod: "Card to Card",
      });
      return reply({ order, emailSent });
    }
    case "admin-products": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const { data, error } = await admin.from("store_products").select("*").order("sort_order");
      if (error) return actionError(error.message);
      return reply({ products: data ?? [] });
    }
    case "admin-save-product": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const p = body.product as Record<string, unknown> | undefined;
      if (!p || typeof p.id !== "string" || typeof p.name !== "string" ||
          !["coin", "subscription"].includes(String(p.type))) return reply({ error: "Invalid product" }, 400);
      const row = {
        id: p.id, name: String(p.name).trim(), type: p.type,
        amount: Number(p.amount ?? 0), bonus: Number(p.bonus ?? 0),
        price_toman: Number(p.price_toman ?? 0), volume_bytes: Number(p.volume_bytes ?? 0),
        prices: p.prices && typeof p.prices === "object" ? p.prices : {},
        features: Array.isArray(p.features) ? p.features : [],
        enabled: p.enabled !== false, sort_order: Number(p.sort_order ?? 0),
      };
      const { data, error } = await admin.from("store_products").upsert(row).select("*").single();
      if (error) return actionError(error.message);
      return reply({ product: data });
    }
    case "admin-plans": {
      const denied = await requirePermission("manage_subscriptions"); if (denied) return denied;
      const { data, error } = await admin.from("store_products")
        .select("*").eq("type", "subscription").order("sort_order");
      if (error) return actionError(error.message);
      return reply({ plans: data ?? [] });
    }
    case "admin-gift-cards": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const { data, error } = await admin.from("store_gift_cards")
        .select("code,reward_type,amount,plan_name,volume_bytes,duration_days,max_uses,used_count,enabled,expires_at")
        .order("code");
      if (error) return actionError(error.message);
      return reply({ giftCards: data ?? [] });
    }
    case "admin-save-gift-card": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const code = String(body.code ?? "").trim().toUpperCase().replaceAll(" ", "");
      const rewardType = String(body.rewardType ?? "");
      const amount = Number(body.amount ?? 0);
      const planName = String(body.planName ?? "").trim();
      const volumeBytes = Number(body.volumeBytes ?? 0);
      const durationDays = Number(body.durationDays ?? 0);
      const maxUses = Number(body.maxUses ?? 0);
      const enabled = body.enabled !== false;
      if (!/^[A-Z0-9_-]{3,64}$/.test(code) || !["coins", "subscription"].includes(rewardType) ||
          !Number.isSafeInteger(maxUses) || maxUses < 0 || maxUses > 1000000 ||
          (rewardType === "coins" && (!Number.isSafeInteger(amount) || amount <= 0)) ||
          (rewardType === "subscription" && (!planName || !Number.isSafeInteger(volumeBytes) ||
            volumeBytes <= 0 || !Number.isSafeInteger(durationDays) || durationDays < 1 || durationDays > 3650))) {
        return reply({ error: "Invalid gift card details" }, 400);
      }
      const row = {
        code, reward_type: rewardType,
        amount: rewardType === "coins" ? amount : null,
        plan_name: rewardType === "subscription" ? planName : null,
        volume_bytes: rewardType === "subscription" ? volumeBytes : null,
        duration_days: rewardType === "subscription" ? durationDays : null,
        max_uses: maxUses, enabled,
      };
      const { data, error } = await admin.from("store_gift_cards")
        .upsert(row).select("*").single();
      if (error) return actionError(error.message);
      return reply({ giftCard: data });
    }
    case "admin-delete-gift-card": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const code = String(body.code ?? "").trim().toUpperCase().replaceAll(" ", "");
      if (!/^[A-Z0-9_-]{3,64}$/.test(code)) return reply({ error: "Invalid gift card code" }, 400);
      const { data, error: readError } = await admin.from("store_gift_cards")
        .select("code").eq("code", code).maybeSingle();
      if (readError) return actionError(readError.message);
      if (!data) return reply({ error: "Gift card not found" }, 404);
      const { error } = await admin.from("store_gift_cards").delete().eq("code", code);
      if (error) return actionError(error.message);
      return reply({ success: true, deletedGiftCardCode: code });
    }
    case "admin-toggle-gift-card": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const code = String(body.code ?? "").trim().toUpperCase();
      const enabled = body.enabled === true;
      const { data, error } = await admin.from("store_gift_cards")
        .update({ enabled }).eq("code", code).select("*").maybeSingle();
      if (error) return actionError(error.message);
      if (!data) return reply({ error: "Gift card not found" }, 404);
      return reply({ giftCard: data });
    }
    case "admin-promo-codes": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const { data, error } = await admin.from("store_promo_codes")
        .select("code,discount_kind,discount_value,max_uses,used_count,enabled,expires_at,created_at")
        .order("created_at", { ascending: false });
      if (error) return actionError(error.message);
      return reply({ promoCodes: data ?? [] });
    }
    case "admin-save-promo-code": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const code = String(body.code ?? "").trim().toUpperCase().replaceAll(" ", "");
      const kind = String(body.kind ?? "");
      const value = Number(body.value ?? 0);
      const maxUses = Number(body.maxUses ?? 0);
      const expiryRaw = body.expiresAt == null ? "" : String(body.expiresAt).trim();
      const expiresAt = expiryRaw ? new Date(expiryRaw) : null;
      if (!/^[A-Z0-9_-]{3,64}$/.test(code) || !["percent", "fixed"].includes(kind) ||
          !Number.isSafeInteger(value) || value <= 0 || (kind === "percent" && value > 100) ||
          !Number.isSafeInteger(maxUses) || maxUses < 0 || maxUses > 1000000 ||
          (expiresAt && !Number.isFinite(expiresAt.getTime()))) {
        return reply({ error: "Invalid promo code details" }, 400);
      }
      const { data, error } = await admin.from("store_promo_codes").upsert({
        code, discount_kind: kind, discount_value: value, max_uses: maxUses,
        enabled: body.enabled !== false, expires_at: expiresAt?.toISOString() ?? null,
      }).select("*").single();
      if (error) return actionError(error.message);
      return reply({ promoCode: data });
    }
    case "admin-delete-promo-code": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const code = String(body.code ?? "").trim().toUpperCase().replaceAll(" ", "");
      if (!/^[A-Z0-9_-]{3,64}$/.test(code)) return reply({ error: "Invalid promo code" }, 400);
      const { data, error: readError } = await admin.from("store_promo_codes")
        .select("code").eq("code", code).maybeSingle();
      if (readError) return actionError(readError.message);
      if (!data) return reply({ error: "Promo code not found" }, 404);
      const { error } = await admin.from("store_promo_codes").delete().eq("code", code);
      if (error) return actionError(error.message);
      return reply({ success: true, deletedPromoCode: code });
    }
    case "admin-toggle-promo-code": {
      const denied = await requirePermission("manage_store"); if (denied) return denied;
      const code = String(body.code ?? "").trim().toUpperCase();
      const enabled = body.enabled === true;
      const { data, error } = await admin.from("store_promo_codes")
        .update({ enabled }).eq("code", code).select("*").maybeSingle();
      if (error) return actionError(error.message);
      if (!data) return reply({ error: "Promo code not found" }, 404);
      return reply({ promoCode: data });
    }
    case "validate-promo": {
      const code = String(body.code ?? "").trim().toUpperCase().replaceAll(" ", "");
      if (!/^[A-Z0-9_-]{3,64}$/.test(code)) return reply({ promo: null });
      const { data, error } = await admin.from("store_promo_codes")
        .select("code,discount_kind,discount_value,max_uses,used_count,enabled,expires_at")
        .eq("code", code).eq("enabled", true).maybeSingle();
      if (error) return actionError(error.message);
      if (!data || (data.expires_at && Date.parse(data.expires_at) <= Date.now()) ||
          (data.max_uses > 0 && data.used_count >= data.max_uses)) return reply({ promo: null });
      return reply({ promo: { code: data.code, kind: data.discount_kind, value: data.discount_value } });
    }
    case "redeem-gift-card": {
      const code = String(body.code ?? "").trim();
      const { data, error } = await userClient.rpc("voidcore_redeem_gift_card", {
        p_user_id: user.id, p_code: code,
      });
      if (error) return actionError(error.message);
      return reply({ redemption: data });
    }
    case "admin-vcoin-wallets": {
      const denied = await requirePermission("manage_wallet"); if (denied) return denied;
      const { data: profiles, error: profileError } = await admin.from("profiles")
        .select("id,username,created_at").order("created_at", { ascending: false }).limit(500);
      if (profileError) return reply({ error: profileError.message }, 400);
      const ids = (profiles ?? []).map((profile) => profile.id);
      if (!ids.length) return reply({ wallets: [] });
      const { data: walletRows, error: walletError } = await admin.from("vcoin_wallets")
        .select("user_id,balance,updated_at").in("user_id", ids);
      if (walletError) return reply({ error: walletError.message }, 400);
      const byUser = new Map((walletRows ?? []).map((wallet) => [wallet.user_id, wallet]));
      const wallets = (profiles ?? []).map((profile) => {
        const wallet = byUser.get(profile.id);
        return {
          user_id: profile.id,
          username: profile.username,
          created_at: profile.created_at,
          balance: wallet?.balance ?? 0,
          updated_at: wallet?.updated_at ?? null,
        };
      });
      return reply({ wallets });
    }
    case "admin-adjust-vcoins": {
      const denied = await requirePermission("manage_wallet"); if (denied) return denied;
      const userId = String(body.userId ?? "");
      const amount = Number(body.amount ?? 0);
      const reason = String(body.reason ?? "").trim();
      if (!/^[0-9a-f-]{36}$/i.test(userId) || !Number.isSafeInteger(amount) ||
          amount === 0 || Math.abs(amount) > 1000000000 ||
          reason.length < 3 || reason.length > 200) {
        return reply({ error: "Enter a valid user, VCoin amount, and reason" }, 400);
      }
      const { data, error } = await admin.rpc("voidcore_admin_adjust_vcoins", {
        p_user_id: userId,
        p_amount: amount,
        p_reason: reason,
        p_admin_id: user.id,
      });
      if (error) return actionError(error.message);
      return reply({ adjustment: data });
    }
    case "admin-orders": {
      const denied = await requirePermission("manage_orders"); if (denied) return denied;
      const { data, error } = await admin.from("store_orders").select("*").order("created_at", { ascending: false }).limit(300);
      if (error) return actionError(error.message);
      const ordersWithReceipts = await Promise.all((data ?? []).map(async (order) => {
        if (!order.receipt_path) return { ...order, receipt_url: null };
        const { data: signed, error: signError } = await admin.storage
          .from("payment-receipts").createSignedUrl(order.receipt_path, 300);
        if (signError) {
          console.error("[commerce] admin-orders receipt signing failed", signError.message);
          return { ...order, receipt_url: null };
        }
        return { ...order, receipt_url: signed?.signedUrl ?? null };
      }));
      return reply({ orders: ordersWithReceipts });
    }
    case "admin-payments": {
      const denied = await requirePermission("manage_payments"); if (denied) return denied;
      const { data, error } = await admin.from("store_payments").select("*").order("created_at", { ascending: false }).limit(300);
      if (error) return actionError(error.message);
      return reply({ payments: data ?? [] });
    }
    case "admin-delete-order": {
      const denied = await requirePermission("manage_orders"); if (denied) return denied;
      const orderId = String(body.orderId ?? "");
      if (!/^[0-9a-f-]{36}$/i.test(orderId)) return reply({ error: "Invalid order ID" }, 400);
      const { data: order, error: readError } = await admin.from("store_orders")
        .select("id,receipt_path").eq("id", orderId).maybeSingle();
      if (readError) return actionError(readError.message);
      if (!order) return reply({ error: "Order not found" }, 404);
      const { error: deleteError } = await admin.from("store_orders").delete().eq("id", orderId);
      if (deleteError) return actionError(deleteError.message);
      if (order.receipt_path) {
        const { count: remainingReceiptRefs, error: referenceError } = await admin.from("store_orders")
          .select("id", { count: "exact", head: true }).eq("receipt_path", order.receipt_path);
        if (!referenceError && (remainingReceiptRefs ?? 0) === 0) {
          const { error: storageError } = await admin.storage.from("payment-receipts").remove([order.receipt_path]);
          if (storageError) console.error("[commerce] deleted order but receipt cleanup failed", storageError.message);
        }
      }
      return reply({ success: true, deletedOrderId: orderId, linkedPaymentDeleted: true });
    }
    case "admin-delete-payment": {
      const denied = await requirePermission("manage_payments"); if (denied) return denied;
      const paymentId = String(body.paymentId ?? "");
      if (!/^[0-9a-f-]{36}$/i.test(paymentId)) return reply({ error: "Invalid payment ID" }, 400);
      const { data: payment, error: readError } = await admin.from("store_payments")
        .select("id").eq("id", paymentId).maybeSingle();
      if (readError) return actionError(readError.message);
      if (!payment) return reply({ error: "Payment not found" }, 404);
      const { error } = await admin.from("store_payments").delete().eq("id", paymentId);
      if (error) return actionError(error.message);
      return reply({ success: true, deletedPaymentId: paymentId });
    }
    case "admin-review-card-payment": {
      const denied = await requireAnyPermission(["manage_payments", "manage_orders"]); if (denied) return denied;
      const orderId = String(body.orderId ?? "");
      const decision = String(body.decision ?? "");
      if (!/^[0-9a-f-]{36}$/i.test(orderId) || !["approve", "reject"].includes(decision)) {
        return reply({ error: "Invalid payment review request" }, 400);
      }
      const { data: order } = await admin.from("store_orders")
        .select("id,email,full_name,product_name,product_type,months,final_price_toman,payment_method")
        .eq("id", orderId).maybeSingle();
      const { data, error } = await admin.rpc("voidcore_review_card_payment", {
        p_order_id: orderId, p_decision: decision, p_admin_id: user.id,
      });
      if (error) return actionError(error.message);
      let emailSent: boolean | null = null;
      if (decision === "approve" && order?.email) {
        emailSent = await sendTransactionalEmail({
          to: String(order.email), name: String(order.full_name ?? "VOIDCORE user"),
          kind: "purchase_successful", orderId: String(order.id),
          items: [{
            name: String(order.product_name),
            detail: order.product_type === "subscription" ? Number(order.months) + (Number(order.months) === 1 ? " month" : " months") : "VCoin package",
            quantity: 1, priceToman: Number(order.final_price_toman ?? 0),
          }],
          totalToman: Number(order.final_price_toman ?? 0), paymentMethod: "Card to Card",
        });
      }
      return reply({ review: data, emailSent });
    }
    case "connection-start": {
      const deviceId = String(body.deviceId ?? "");
      const platform = body.platform === "windows" ? "windows" : "android";
      if (deviceId.length > 100) return reply({ error: "Invalid device ID" }, 400);
      const { data, error } = await admin.from("vpn_connection_history").insert({
        user_id: user.id, device_id: deviceId || null, platform,
        app_version: typeof body.appVersion === "string" ? body.appVersion.slice(0, 40) : null,
      }).select("id").single();
      if (error) return actionError(error.message);
      return reply({ sessionId: data.id });
    }
    case "connection-end": {
      const sessionId = String(body.sessionId ?? "");
      const { data: session, error: readError } = await admin.from("vpn_connection_history")
        .select("id,connected_at").eq("id", sessionId).eq("user_id", user.id).is("disconnected_at", null).maybeSingle();
      if (readError || !session) return reply({ error: "Connection session not found" }, 404);
      const disconnectedAt = new Date();
      const seconds = Math.max(0, Math.floor((disconnectedAt.getTime() - Date.parse(session.connected_at)) / 1000));
      const { error } = await admin.from("vpn_connection_history").update({
        disconnected_at: disconnectedAt.toISOString(), duration_seconds: seconds,
        uploaded_bytes: Math.max(0, Number(body.uploadedBytes ?? 0)),
        downloaded_bytes: Math.max(0, Number(body.downloadedBytes ?? 0)),
      }).eq("id", sessionId).eq("user_id", user.id);
      if (error) return actionError(error.message);
      return reply({ success: true });
    }
    case "connection-history": {
      const { data, error } = await admin.from("vpn_connection_history").select("*")
        .eq("user_id", user.id).order("connected_at", { ascending: false }).limit(100);
      if (error) return actionError(error.message);
      return reply({ connections: data ?? [] });
    }
    default:
      return actionError("Unknown commerce action");
  }
});

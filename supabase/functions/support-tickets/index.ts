import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const OWNER_USER_ID = "94b075d7-2d97-40d0-86d8-22a1b075d473";
const BUCKET = "support-ticket-files";
const priorities = ["low", "normal", "high", "urgent"];
const statuses = ["open", "in_progress", "answered", "closed"];

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply({ error: "Method not allowed" }, 405);
  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply({ error: "Authentication required" }, 401);

  let serviceKey: string | undefined;
  const raw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (raw) {
    try { serviceKey = (JSON.parse(raw) as Record<string, string>).default; }
    catch { return reply({ error: "Support service secret configuration is invalid" }, 500); }
  }
  serviceKey ??= Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!serviceKey) return reply({ error: "Support service is not configured" }, 500);

  const supabase = createClient(Deno.env.get("SUPABASE_URL")!, serviceKey, { auth: { persistSession: false } });
  const { data: { user }, error: authError } = await supabase.auth.getUser(authorization.slice(7));
  if (authError || !user) return reply({ error: "Invalid session" }, 401);

  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return reply({ error: "Invalid request body" }, 400); }
  const action = String(body.action ?? "");
  const isOwner = user.id === OWNER_USER_ID;
  const stored = user.app_metadata?.voidcore_admin;
  const permissions = stored?.permissions && typeof stored.permissions === "object" ? stored.permissions : {};
  const isStaff = isOwner || permissions.full_access === true || permissions.manage_tickets === true;
  const usernameFor = async (id: string) => {
    const { data } = await supabase.from("profiles").select("username").eq("id", id).maybeSingle();
    if (id === OWNER_USER_ID) return "voidemissaryx";
    return data?.username ?? "VOIDCORE User";
  };
  const ticketFor = async (id: string) => {
    const { data, error } = await supabase.from("support_tickets").select("*").eq("id", id).is("deleted_at", null).maybeSingle();
    if (error) throw error;
    if (!data) throw new Error("Ticket not found");
    if (!isStaff && data.user_id !== user.id) throw new Error("You cannot access this ticket");
    return data;
  };
  const log = async (ticketId: string, event: string, details: Record<string, unknown> = {}) => {
    await supabase.from("support_ticket_audit_logs").insert({ ticket_id: ticketId, actor_id: user.id, event, details });
  };

  try {
    if (action === "list") {
      const adminView = isStaff && body.admin === true;
      let query = supabase.from("support_tickets").select("*").is("deleted_at", null).order("updated_at", { ascending: false }).limit(200);
      if (!adminView) query = query.eq("user_id", user.id);
      if (adminView && typeof body.status === "string" && statuses.includes(body.status)) query = query.eq("status", body.status);
      if (adminView && typeof body.priority === "string" && priorities.includes(body.priority)) query = query.eq("priority", body.priority);
      if (adminView && body.unassigned === true) query = query.is("assigned_to", null);
      const { data, error } = await query;
      if (error) throw error;
      const ids = [...new Set((data ?? []).flatMap((t) => [t.user_id, t.assigned_to].filter(Boolean)))];
      const names: Record<string, string> = {};
      const avatars: Record<string, string | null> = {};
      for (const id of ids) {
        names[id] = await usernameFor(id);
        const { data: account } = await supabase.auth.admin.getUserById(id);
        const photo = account.user?.user_metadata?.avatar_url;
        avatars[id] = typeof photo === "string" && photo.startsWith("https://") ? photo : null;
      }

      const unreadByTicket: Record<string, number> = {};
      const latestMessageByTicket: Record<string, Record<string, unknown>> = {};
      const ticketIds = (data ?? []).map((t) => t.id);
      if (ticketIds.length) {
        const [{ data: readRows, error: readsError }, { data: incomingMessages, error: messagesError }, { data: latestMessages, error: latestMessagesError }] = await Promise.all([
          supabase.from("support_ticket_reads").select("ticket_id,last_read_at").eq("user_id", user.id).in("ticket_id", ticketIds),
          supabase.from("support_ticket_messages").select("ticket_id,sender_id,created_at").in("ticket_id", ticketIds).is("deleted_at", null),
          supabase.from("support_ticket_messages").select("ticket_id,body,message_type,attachments,created_at,deleted_for").in("ticket_id", ticketIds).is("deleted_at", null).order("created_at", { ascending: false }),
        ]);
        if (readsError) throw readsError;
        if (messagesError) throw messagesError;
        if (latestMessagesError) throw latestMessagesError;
        const lastReadByTicket: Record<string, number> = {};
        const ownerByTicket: Record<string, string> = {};
        for (const ticket of data ?? []) ownerByTicket[ticket.id] = ticket.user_id;
        for (const row of readRows ?? []) lastReadByTicket[row.ticket_id] = Date.parse(row.last_read_at);
        for (const message of latestMessages ?? []) {
          if (Array.isArray(message.deleted_for) && message.deleted_for.includes(user.id)) continue;
          if (!latestMessageByTicket[message.ticket_id]) {
            latestMessageByTicket[message.ticket_id] = {
              body: message.body,
              message_type: message.message_type,
              attachments: message.attachments,
              created_at: message.created_at,
            };
          }
        }
        for (const message of incomingMessages ?? []) {
          // In the admin inbox, only customer-authored messages count as new.
          // In a user's inbox, messages from anyone other than that user count.
          const isIncoming = adminView
            ? message.sender_id === ownerByTicket[message.ticket_id]
            : message.sender_id !== user.id;
          if (!isIncoming) continue;
          const lastReadAt = lastReadByTicket[message.ticket_id] ?? 0;
          if (Date.parse(message.created_at) > lastReadAt) {
            unreadByTicket[message.ticket_id] = (unreadByTicket[message.ticket_id] ?? 0) + 1;
          }
        }
      }
      return reply({ tickets: (data ?? []).map((t) => ({
        ...t,
        username: names[t.user_id],
        avatar_url: avatars[t.user_id] ?? null,
        assignee: t.assigned_to ? names[t.assigned_to] : null,
        unread_count: unreadByTicket[t.id] ?? 0,
        latest_message: latestMessageByTicket[t.id] ?? null,
      })) });
    }

    if (action === "create") {
      const subject = String(body.subject ?? "").trim();
      const description = String(body.description ?? "").trim();
      const category = String(body.category ?? "General").trim().slice(0, 40);
      const priority = priorities.includes(String(body.priority)) ? String(body.priority) : "normal";
      if (subject.length < 3 || subject.length > 120 || !description || description.length > 10000) return reply({ error: "Enter a subject and description within the allowed length." }, 400);
      const { data: ticket, error } = await supabase.from("support_tickets").insert({ user_id: user.id, subject, category, priority }).select("*").single();
      if (error) throw error;
      const { error: messageError } = await supabase.from("support_ticket_messages").insert({ ticket_id: ticket.id, sender_id: user.id, body: description, message_type: "text" });
      if (messageError) throw messageError;
      await log(ticket.id, "created", { category, priority });
      return reply({ ticket });
    }

    if (action === "messages") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      const now = new Date().toISOString();
      const { error: readError } = await supabase.from("support_ticket_reads").upsert({
        ticket_id: ticket.id, user_id: user.id, last_read_at: now,
      }, { onConflict: "ticket_id,user_id" });
      if (readError) throw readError;
      const { data: readRows, error: readRowsError } = await supabase.from("support_ticket_reads")
        .select("user_id,last_read_at").eq("ticket_id", ticket.id);
      if (readRowsError) throw readRowsError;
      const { data: allMessages, error } = await supabase.from("support_ticket_messages").select("*").eq("ticket_id", ticket.id).is("deleted_at", null).order("created_at", { ascending: true }).limit(500);
      if (error) throw error;
      const data = (allMessages ?? []).filter((message) =>
        !Array.isArray(message.deleted_for) || !message.deleted_for.includes(user.id)
      );
      const { data: notes, error: notesError } = isStaff
        ? await supabase.from("support_ticket_internal_notes").select("*").eq("ticket_id", ticket.id).is("deleted_at", null).order("created_at", { ascending: true })
        : { data: [], error: null };
      if (notesError) throw notesError;
      const senderIds = [...new Set((data ?? []).map((m) => m.sender_id))];
      const senders: Record<string, { username: string; badge: string | null; tag: { name: string; color: string } | null; avatar_url: string | null }> = {};
      for (const id of senderIds) {
        const { data: authUser } = await supabase.auth.admin.getUserById(id);
        const meta = authUser.user?.app_metadata?.voidcore_admin;
        const perms = meta?.permissions && typeof meta.permissions === "object" ? meta.permissions : {};
        const photo = authUser.user?.user_metadata?.avatar_url;
        const rawTag = meta?.tag;
        const tag = rawTag && typeof rawTag === "object"
          && typeof rawTag.name === "string" && rawTag.name.trim().length > 0
          && typeof rawTag.color === "string" && /^#[0-9A-Fa-f]{6}$/.test(rawTag.color)
          ? { name: rawTag.name.trim().slice(0, 32), color: rawTag.color.toUpperCase() }
          : null;
        senders[id] = {
          username: await usernameFor(id),
          badge: id === OWNER_USER_ID ? "OWNER" : (perms.full_access === true || perms.manage_tickets === true ? "STAFF" : null),
          tag,
          avatar_url: typeof photo === "string" && photo.startsWith("https://") ? photo : null,
        };
      }
      const reads = readRows ?? [];
      const messages = (data ?? []).map((m) => {
        const reader = m.sender_id === ticket.user_id
          ? reads.find((row) => row.user_id !== ticket.user_id)
          : reads.find((row) => row.user_id === ticket.user_id);
        const readByOther = Boolean(reader && Date.parse(reader.last_read_at) >= Date.parse(m.created_at));
        return { ...m, sender: senders[m.sender_id], read_by_other: readByOther };
      });
      return reply({ ticket, messages, notes: notes ?? [] });
    }

    if (action === "reply") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      if (ticket.status === "closed" && !isStaff) return reply({ error: "This ticket is closed. Reopen it by contacting support." }, 409);
      const message = String(body.message ?? "").trim();
      const attachments = Array.isArray(body.attachments) ? body.attachments.slice(0, 10) : [];
      if ((!message && !attachments.length) || message.length > 10000) return reply({ error: "Write a message or attach a file." }, 400);
      const safeAttachments = attachments.filter((a) => a && typeof a === "object" && typeof a.path === "string" && a.path.startsWith(ticket.id + "/")).map((a) => ({
        path: String(a.path), name: String(a.name ?? "Attachment").slice(0, 180),
        mime: String(a.mime ?? "application/octet-stream").slice(0, 120),
        size: Math.max(0, Math.min(Number(a.size) || 0, 52428800)),
        ...(String(a.mime ?? "").startsWith("audio/") && Number.isFinite(Number(a.duration_ms)) && Number(a.duration_ms) >= 0
          ? { duration_ms: Math.min(Math.round(Number(a.duration_ms)), 86400000) }
          : {}),
      }));
      if (safeAttachments.length !== attachments.length) return reply({ error: "One or more attachments are invalid." }, 400);
      const replyToId = body.replyToId == null ? null : String(body.replyToId);
      if (replyToId) {
        const { data: parent, error: parentError } = await supabase.from("support_ticket_messages")
          .select("id").eq("id", replyToId).eq("ticket_id", ticket.id).is("deleted_at", null).maybeSingle();
        if (parentError) throw parentError;
        if (!parent) return reply({ error: "The message you are replying to is no longer available." }, 404);
      }
      const { data, error } = await supabase.from("support_ticket_messages").insert({
        ticket_id: ticket.id, sender_id: user.id, body: message,
        message_type: message && safeAttachments.length ? "mixed" : safeAttachments.length ? "attachment" : "text",
        attachments: safeAttachments, reply_to_id: replyToId,
      }).select("*").single();
      if (error) throw error;
      await supabase.from("support_tickets").update({
        updated_at: new Date().toISOString(),
        status: isStaff ? (ticket.status === "open" ? "answered" : ticket.status) : "open",
      }).eq("id", ticket.id);
      const { data: senderAccount } = await supabase.auth.admin.getUserById(user.id);
      const senderPhoto = senderAccount.user?.user_metadata?.avatar_url;
      const senderMeta = senderAccount.user?.app_metadata?.voidcore_admin;
      const rawSenderTag = senderMeta?.tag;
      const senderTag = rawSenderTag && typeof rawSenderTag === "object"
        && typeof rawSenderTag.name === "string" && rawSenderTag.name.trim().length > 0
        && typeof rawSenderTag.color === "string" && /^#[0-9A-Fa-f]{6}$/.test(rawSenderTag.color)
        ? { name: rawSenderTag.name.trim().slice(0, 32), color: rawSenderTag.color.toUpperCase() }
        : null;
      return reply({ message: { ...data, sender: {
        username: await usernameFor(user.id),
        badge: isOwner ? "OWNER" : isStaff ? "STAFF" : null,
        tag: senderTag,
        avatar_url: typeof senderPhoto === "string" && senderPhoto.startsWith("https://") ? senderPhoto : null,
      } } });
    }

    if (action === "upload-url") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      const name = String(body.name ?? "file").split(/[\\/]/).pop()!.slice(0, 180);
      const mime = String(body.mime ?? "application/octet-stream").slice(0, 120);
      const size = Number(body.size);
      if (!Number.isFinite(size) || size < 1 || size > 52428800) return reply({ error: "Files must be between 1 byte and 50 MB." }, 400);
      const allowed = /^(image\/(jpeg|png|webp|gif)|video\/(mp4|quicktime)|audio\/(mpeg|mp4|aac|ogg|wav)|application\/(pdf|zip|msword|vnd\.|octet-stream)|text\/plain)/;
      if (!allowed.test(mime)) return reply({ error: "This file type is not supported." }, 415);
      const path = ticket.id + "/" + crypto.randomUUID();
      const { data, error } = await supabase.storage.from(BUCKET).createSignedUploadUrl(path, { upsert: false });
      if (error) throw error;
      return reply({ path, token: data.token, bucket: BUCKET, name, mime, size });
    }

    if (action === "download-url") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      const path = String(body.path ?? "");
      if (!path.startsWith(ticket.id + "/")) return reply({ error: "Invalid attachment path." }, 400);
      const { data, error } = await supabase.storage.from(BUCKET).createSignedUrl(path, 120);
      if (error) throw error;
      return reply({ url: data.signedUrl });
    }

    if (action === "update-ticket") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      const isTicketOwner = ticket.user_id === user.id;
      const patch: Record<string, unknown> = {};
      if (!isStaff && !isTicketOwner) return reply({ error: "You cannot update this ticket." }, 403);
      if (typeof body.subject === "string") {
        const subject = body.subject.trim();
        if (subject.length < 3 || subject.length > 120) return reply({ error: "Subject must be 3–120 characters." }, 400);
        patch.subject = subject;
      }
      if (typeof body.status === "string" && statuses.includes(body.status)) {
        if (isStaff || (isTicketOwner && body.status === "closed")) patch.status = body.status;
        else return reply({ error: "Only staff can change the ticket status." }, 403);
      }
      if (typeof body.priority === "string" && priorities.includes(body.priority)) {
        if (isStaff) patch.priority = body.priority;
        else return reply({ error: "Only staff can change priority." }, 403);
      }
      if (body.assignedTo === null || typeof body.assignedTo === "string") {
        if (!isStaff) return reply({ error: "Only staff can assign tickets." }, 403);
        if (typeof body.assignedTo === "string") {
          const { data: assignee, error: assigneeError } = await supabase.auth.admin.getUserById(body.assignedTo);
          if (assigneeError || !assignee.user) return reply({ error: "Assignee account not found." }, 404);
          const assigneePermissions = assignee.user.app_metadata?.voidcore_admin?.permissions ?? {};
          if (body.assignedTo !== OWNER_USER_ID && assigneePermissions.full_access !== true && assigneePermissions.manage_tickets !== true) {
            return reply({ error: "Tickets can only be assigned to support staff." }, 400);
          }
        }
        patch.assigned_to = body.assignedTo;
      }
      if (!Object.keys(patch).length) return reply({ error: "No valid ticket changes supplied." }, 400);
      patch.updated_at = new Date().toISOString();
      const { data, error } = await supabase.from("support_tickets").update(patch).eq("id", ticket.id).select("*").single();
      if (error) throw error;
      await log(ticket.id, "updated", patch);
      return reply({ ticket: data });
    }

    if (action === "internal-note") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      if (!isStaff) return reply({ error: "Manage Tickets permission required." }, 403);
      const note = String(body.note ?? "").trim();
      if (!note || note.length > 5000) return reply({ error: "Internal note is required." }, 400);
      const { data, error } = await supabase.from("support_ticket_internal_notes").insert({ ticket_id: ticket.id, author_id: user.id, body: note }).select("*").single();
      if (error) throw error;
      await log(ticket.id, "internal_note_added");
      return reply({ note: data });
    }

    if (action === "delete-message") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      const messageId = String(body.messageId ?? "");
      const forEveryone = body.forEveryone === true;
      const { data: message, error } = await supabase.from("support_ticket_messages").select("*").eq("id", messageId).eq("ticket_id", ticket.id).is("deleted_at", null).maybeSingle();
      if (error) throw error;
      if (!message) return reply({ error: "Message not found." }, 404);
      if (forEveryone) {
        if (message.sender_id !== user.id && !isStaff) return reply({ error: "You can only delete your own messages for everyone." }, 403);
        for (const attachment of (message.attachments ?? [])) {
          if (attachment.path) await supabase.storage.from(BUCKET).remove([attachment.path]);
        }
        const { error: deleteError } = await supabase.from("support_ticket_messages").update({
          deleted_at: new Date().toISOString(), deleted_by: user.id, body: "", attachments: [],
        }).eq("id", messageId);
        if (deleteError) throw deleteError;
      } else {
        const deletedFor = Array.isArray(message.deleted_for) ? [...message.deleted_for] : [];
        if (!deletedFor.includes(user.id)) deletedFor.push(user.id);
        const { error: hideError } = await supabase.from("support_ticket_messages").update({ deleted_for: deletedFor }).eq("id", messageId);
        if (hideError) throw hideError;
      }
      await log(ticket.id, forEveryone ? "message_deleted_for_everyone" : "message_hidden_for_user", { messageId });
      return reply({ success: true });
    }

    if (action === "update-message") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      const messageId = String(body.messageId ?? "");
      const messageText = String(body.message ?? "").trim();
      if (messageText.length > 10000) return reply({ error: "Message is too long." }, 400);
      const { data: message, error } = await supabase.from("support_ticket_messages").select("*").eq("id", messageId).eq("ticket_id", ticket.id).maybeSingle();
      if (error) throw error;
      if (!message || (!isStaff && message.sender_id !== user.id)) return reply({ error: "You cannot edit this message." }, 403);
      const { error: updateError } = await supabase.from("support_ticket_messages").update({ body: messageText, edited_at: new Date().toISOString() }).eq("id", messageId);
      if (updateError) throw updateError;
      await log(ticket.id, "message_edited", { messageId });
      return reply({ success: true });
    }

    if (action === "delete-attachment") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      const messageId = String(body.messageId ?? "");
      const index = Number(body.index);
      const { data: message, error } = await supabase.from("support_ticket_messages").select("*").eq("id", messageId).eq("ticket_id", ticket.id).maybeSingle();
      if (error) throw error;
      if (!message || (!isStaff && message.sender_id !== user.id)) return reply({ error: "You cannot delete this attachment." }, 403);
      const attachments = Array.isArray(message.attachments) ? [...message.attachments] : [];
      if (!Number.isInteger(index) || !attachments[index]) return reply({ error: "Attachment not found." }, 404);
      const [removed] = attachments.splice(index, 1);
      if (removed?.path) await supabase.storage.from(BUCKET).remove([removed.path]);
      const { error: updateError } = await supabase.from("support_ticket_messages").update({
        attachments, message_type: message.body ? "text" : attachments.length ? "attachment" : "text",
      }).eq("id", messageId);
      if (updateError) throw updateError;
      await log(ticket.id, "attachment_deleted", { messageId, index });
      return reply({ success: true });
    }

    if (action === "rename-attachment") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      const messageId = String(body.messageId ?? "");
      const index = Number(body.index);
      const name = String(body.name ?? "").trim().slice(0, 180);
      if (!name) return reply({ error: "Enter a file name." }, 400);
      const { data: message, error } = await supabase.from("support_ticket_messages").select("*").eq("id", messageId).eq("ticket_id", ticket.id).maybeSingle();
      if (error) throw error;
      if (!message || (!isStaff && message.sender_id !== user.id)) return reply({ error: "You cannot rename this attachment." }, 403);
      const attachments = Array.isArray(message.attachments) ? [...message.attachments] : [];
      if (!Number.isInteger(index) || !attachments[index]) return reply({ error: "Attachment not found." }, 404);
      attachments[index] = { ...attachments[index], name };
      const { error: updateError } = await supabase.from("support_ticket_messages").update({ attachments }).eq("id", messageId);
      if (updateError) throw updateError;
      await log(ticket.id, "attachment_renamed", { messageId, index });
      return reply({ success: true });
    }

    if (action === "delete-ticket") {
      const ticket = await ticketFor(String(body.ticketId ?? ""));
      if (!isStaff && ticket.user_id !== user.id) return reply({ error: "You cannot delete this ticket." }, 403);
      if (!isStaff && ticket.status !== "closed") return reply({ error: "Close the ticket before deleting it." }, 409);
      const { data: ticketMessages, error: messagesError } = await supabase.from("support_ticket_messages").select("attachments").eq("ticket_id", ticket.id);
      if (messagesError) throw messagesError;
      const storedPaths = (ticketMessages ?? []).flatMap((message) =>
        Array.isArray(message.attachments) ? message.attachments.map((file) => file?.path).filter((path): path is string => typeof path === "string" && path.startsWith(ticket.id + "/")) : []
      );
      if (storedPaths.length) {
        const { error: storageError } = await supabase.storage.from(BUCKET).remove(storedPaths);
        if (storageError) throw storageError;
      }
      const { error } = await supabase.from("support_tickets").update({ deleted_at: new Date().toISOString(), deleted_by: user.id }).eq("id", ticket.id);
      if (error) throw error;
      await log(ticket.id, "ticket_deleted", { filesRemoved: storedPaths.length });
      return reply({ success: true });
    }

    return reply({ error: "Unknown support action." }, 400);
  } catch (error) {
    // Supabase/PostgREST errors are plain objects, not always Error instances.
    // Preserve their useful message instead of hiding every database failure
    // behind the generic "Support request failed" text.
    const details = error && typeof error === "object"
      ? error as Record<string, unknown>
      : {};
    const candidates = [
      error instanceof Error ? error.message : null,
      typeof error === "string" ? error : null,
      details.message,
      details.details,
      details.hint,
    ];
    const message = candidates.find((value): value is string =>
      typeof value === "string" && value.trim().length > 0
    )?.trim() ?? "Support request failed.";
    const code = typeof details.code === "string" ? details.code : undefined;
    console.error("support-tickets request failed", { action, code, message });
    return reply({ error: message, ...(code ? { code } : {}) }, message === "Ticket not found" ? 404 : 400);
  }
});

function reply(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), { status, headers: { ...cors, "Content-Type": "application/json" } });
}

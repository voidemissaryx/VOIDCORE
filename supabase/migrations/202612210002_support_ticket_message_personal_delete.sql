alter table public.support_ticket_messages
  add column if not exists deleted_for uuid[] not null default '{}'::uuid[];

create index if not exists support_ticket_messages_deleted_for_gin_idx
  on public.support_ticket_messages using gin (deleted_for);

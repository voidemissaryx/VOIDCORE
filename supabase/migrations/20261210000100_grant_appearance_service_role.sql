-- The admin-appearance Edge Function accesses this table with the service_role key.
-- Keep anon/authenticated blocked; grant the backend role the required table privileges.
grant select, insert, update, delete
on table public.voidcore_appearance_config
to service_role;

-- Edge Functions use the service_role key for privileged server-side operations.
-- Granting table privileges does not expose data to app users; service_role is
-- only used by trusted server functions and continues to bypass RLS.
grant all privileges on all tables in schema public to service_role;
grant all privileges on all sequences in schema public to service_role;

-- Preserve access for tables and sequences created by future postgres-owned migrations.
alter default privileges for role postgres in schema public
  grant all privileges on tables to service_role;
alter default privileges for role postgres in schema public
  grant all privileges on sequences to service_role;

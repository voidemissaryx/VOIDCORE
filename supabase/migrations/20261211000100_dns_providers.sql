-- Centrally managed DNS providers displayed in the DNS Changer.
create table if not exists public.dns_providers (
  id text primary key,
  name text not null check (char_length(name) between 1 and 60),
  description text not null default '' check (char_length(description) <= 120),
  host text not null,
  path text not null default '/dns-query',
  ips text[] not null default '{}',
  bootstraps text[] not null default '{}',
  udp boolean not null default true,
  tcp boolean not null default true,
  doh boolean not null default false,
  doq boolean not null default false,
  display_order integer not null default 0,
  updated_at timestamptz not null default now()
);
alter table public.dns_providers enable row level security;
revoke all on public.dns_providers from anon, authenticated;
grant select, insert, update, delete on public.dns_providers to service_role;

insert into public.dns_providers
  (id,name,description,host,path,ips,bootstraps,udp,tcp,doh,doq,display_order)
values
  ('cloudflare','Cloudflare','Standard public DNS','one.one.one.one','/dns-query',
   array['1.1.1.1','1.0.0.1','2606:4700:4700::1111','2606:4700:4700::1001'],
   array['1.1.1.1','1.0.0.1'],true,true,true,false,10),
  ('google','Google','Standard public DNS','dns.google','/dns-query',
   array['8.8.8.8','8.8.4.4','2001:4860:4860::8888','2001:4860:4860::8844'],
   array['8.8.8.8','8.8.4.4'],true,true,true,true,20),
  ('quad9','Quad9','Malware blocking and DNSSEC','dns.quad9.net','/dns-query',
   array['9.9.9.9','149.112.112.112','2620:fe::fe','2620:fe::9'],
   array['9.9.9.9','149.112.112.112'],true,true,true,false,30),
  ('adguard','AdGuard','Ad and tracker blocking','dns.adguard-dns.com','/dns-query',
   array['94.140.14.14','94.140.15.15','2a10:50c0::ad1:ff','2a10:50c0::ad2:ff'],
   array['94.140.14.14','94.140.15.15'],true,true,true,true,40),
  ('opendns','OpenDNS','Standard public DNS','doh.opendns.com','/dns-query',
   array['208.67.222.222','208.67.220.220','2620:119:35::35','2620:119:53::53'],
   array['146.112.41.2','2620:119:fc::2'],true,true,true,false,50),
  ('cleanbrowsing','CleanBrowsing Security','Security filtering','doh.cleanbrowsing.org','/doh/security-filter',
   array['185.228.168.9','185.228.169.9','2a0d:2a00:1::2','2a0d:2a00:2::2'],
   array['185.228.168.10','185.228.168.168'],true,true,true,false,60)
on conflict (id) do nothing;

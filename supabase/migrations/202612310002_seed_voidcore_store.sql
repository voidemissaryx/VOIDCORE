-- Initial VOIDCORE catalog. Prices intentionally remain zero until configured by an administrator.
insert into public.store_products
  (id,type,name,amount,bonus,price_toman,volume_bytes,prices,features,enabled,sort_order)
values
  ('c200','coin','200 VCoins',200,0,0,0,'{}'::jsonb,'[]'::jsonb,true,10),
  ('c500','coin','500 VCoins',500,0,0,0,'{}'::jsonb,'[]'::jsonb,true,20),
  ('c1000','coin','1,000 VCoins',1000,100,0,0,'{}'::jsonb,'[]'::jsonb,true,30),
  ('c2500','coin','2,500 VCoins',2500,250,0,0,'{}'::jsonb,'[]'::jsonb,true,40),
  ('plus','subscription','VOIDCORE Plus',null,0,0,53687091200,
    '{"1":0,"3":0,"6":0,"12":0}'::jsonb,
    '["50 GB subscription traffic","Priority connection support","Monthly, 3-month, 6-month and yearly terms"]'::jsonb,true,50),
  ('pro','subscription','VOIDCORE Pro',null,0,0,161061273600,
    '{"1":0,"3":0,"6":0,"12":0}'::jsonb,
    '["150 GB subscription traffic","Priority connection support","Monthly, 3-month, 6-month and yearly terms"]'::jsonb,true,60)
on conflict (id) do nothing;

-- iyzico ödeme: sipariş tablosu ve RPC'ler.
create table if not exists aikocu.payment_orders(
  id uuid primary key default gen_random_uuid(),
  user_id uuid references aikocu.users(id) on delete set null,
  pack integer not null check (pack in (25,50)),
  credits integer not null check (credits>0),
  amount numeric(10,2) not null check (amount>0),
  currency text not null default 'TRY',
  buyer_name text not null,
  buyer_email text not null,
  mode text,
  status text not null default 'created' check (status in ('created','pending','paid','credited','failed')),
  token text unique,
  payment_id text,
  paid_amount numeric(10,2),
  credited boolean not null default false,
  error text,
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
alter table aikocu.payment_orders enable row level security;
create index if not exists payment_orders_user_idx on aikocu.payment_orders(user_id, created_at desc);

-- Sandbox (test) modunda yalnız bu hesaplara kredi yüklenir.
create table if not exists aikocu.payment_test_users(user_id uuid primary key references aikocu.users(id) on delete cascade);
alter table aikocu.payment_test_users enable row level security;
insert into aikocu.payment_test_users(user_id)
  select id from auth.users where lower(email)='keremuzlu@gmail.com' and id in (select id from aikocu.users)
  on conflict do nothing;

create or replace function public.aikocu_order_create(p_pack integer, p_name text, p_email text)
returns jsonb language plpgsql security definer set search_path to '' as $f$
declare v uuid:=auth.uid(); o aikocu.payment_orders; amt numeric; nm text:=btrim(coalesce(p_name,'')); em text:=lower(btrim(coalesce(p_email,'')));
begin
  if v is null or not exists(select 1 from aikocu.users where id=v) then
    return jsonb_build_object('status','no_user');
  end if;
  if p_pack not in (25,50) then return jsonb_build_object('status','bad_pack'); end if;
  if length(nm)<2 or length(nm)>80 then return jsonb_build_object('status','bad_name'); end if;
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(em)>120 then return jsonb_build_object('status','bad_email'); end if;
  if (select count(*) from aikocu.payment_orders where user_id=v and created_at>now()-interval '1 hour')>=10 then
    return jsonb_build_object('status','too_many');
  end if;
  amt:=case p_pack when 25 then 25.00 else 45.00 end;
  insert into aikocu.payment_orders(user_id,pack,credits,amount,buyer_name,buyer_email)
    values(v,p_pack,p_pack,amt,nm,em) returning * into o;
  return jsonb_build_object('status','ok','order_id',o.id,'credits',o.credits,'amount',o.amount,'name',o.buyer_name,'email',o.buyer_email);
end $f$;
revoke all on function public.aikocu_order_create(integer,text,text) from public, anon;
grant execute on function public.aikocu_order_create(integer,text,text) to authenticated, service_role;

create or replace function public.aikocu_order_token(p_order uuid, p_token text, p_mode text)
returns void language sql security definer set search_path to '' as $f$
  update aikocu.payment_orders set token=p_token, mode=p_mode, status='pending' where id=p_order and status='created';
$f$;
create or replace function public.aikocu_order_fail(p_order uuid, p_error text)
returns void language sql security definer set search_path to '' as $f$
  update aikocu.payment_orders set status='failed', error=left(coalesce(p_error,''),300) where id=p_order and status in ('created','pending');
$f$;
create or replace function public.aikocu_order_get(p_token text)
returns jsonb language sql security definer set search_path to '' as $f$
  select coalesce((select jsonb_build_object('id',o.id,'amount',o.amount,'currency',o.currency,'status',o.status,'credits',o.credits) from aikocu.payment_orders o where o.token=p_token),'{}'::jsonb);
$f$;

create or replace function public.aikocu_order_complete(p_order uuid, p_payment_id text, p_paid numeric, p_mode text)
returns jsonb language plpgsql security definer set search_path to '' as $f$
declare o aikocu.payment_orders; ok boolean;
begin
  select * into o from aikocu.payment_orders where id=p_order for update;
  if not found then return jsonb_build_object('status','no_order'); end if;
  if o.status in ('paid','credited') then
    return jsonb_build_object('status','already','credited',o.credited,'credits',o.credits);
  end if;
  if p_paid is null or p_paid<>o.amount then
    update aikocu.payment_orders set status='failed', error='amount_mismatch' where id=o.id;
    return jsonb_build_object('status','amount_mismatch');
  end if;
  ok:=(p_mode='live') or exists(select 1 from aikocu.payment_test_users t where t.user_id=o.user_id);
  update aikocu.payment_orders set status='paid', payment_id=p_payment_id, paid_amount=p_paid, paid_at=now() where id=o.id;
  if ok and o.user_id is not null then
    perform aikocu.credit_add(o.user_id,o.credits,'purchase','iyzico:'||p_payment_id);
    update aikocu.payment_orders set status='credited', credited=true where id=o.id;
    return jsonb_build_object('status','credited','credits',o.credits);
  end if;
  return jsonb_build_object('status','paid_test','credits',o.credits);
end $f$;

revoke all on function public.aikocu_order_token(uuid,text,text), public.aikocu_order_fail(uuid,text), public.aikocu_order_get(text), public.aikocu_order_complete(uuid,text,numeric,text) from public, anon, authenticated;
grant execute on function public.aikocu_order_token(uuid,text,text), public.aikocu_order_fail(uuid,text), public.aikocu_order_get(text), public.aikocu_order_complete(uuid,text,numeric,text) to service_role;

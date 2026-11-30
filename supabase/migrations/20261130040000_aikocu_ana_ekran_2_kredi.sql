-- Ana ekrana ekleyene 2 kredi (hesap başına bir kez; ref='install' tekrarı engeller).
create or replace function public.aikocu_install_claim()
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare v uuid:=auth.uid();
begin
  if v is null or not exists(select 1 from aikocu.users where id=v) then
    return jsonb_build_object('status','no_user');
  end if;
  if aikocu.credit_add(v,2,'install','install') then
    return jsonb_build_object('status','ok','credits',2);
  end if;
  return jsonb_build_object('status','already');
end $function$;
revoke all on function public.aikocu_install_claim() from public, anon;
grant execute on function public.aikocu_install_claim() to authenticated;

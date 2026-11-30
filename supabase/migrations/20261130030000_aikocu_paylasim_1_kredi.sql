-- Paylaşım ödülü: +5 puan yerine 1 kredi (hesap başına bir kez).
do $$
declare d text; nd text;
begin
  d:=pg_get_functiondef('public.aikocu_share_claim'::regproc);
  nd:=replace(d,'insert into aikocu.share_bonus(user_id,points) values(v,5) on conflict do nothing;','insert into aikocu.share_bonus(user_id,points) values(v,1) on conflict do nothing;');
  nd:=replace(nd,E'  insert into aikocu.scores(user_id,points,type) values(v,5,''bonus_share'');\n  return jsonb_build_object(''status'',''ok'',''points'',5);',E'  perform aikocu.credit_add(v,1,''share'',''share'');\n  return jsonb_build_object(''status'',''ok'',''credits'',1);');
  assert nd<>d and position('credit_add' in nd)>0 and position('bonus_share' in nd)=0, 'patch_failed';
  execute nd;
end $$;

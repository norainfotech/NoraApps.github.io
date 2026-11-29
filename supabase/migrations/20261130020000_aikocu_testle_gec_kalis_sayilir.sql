-- Testle geç'te kalmak da 24 saat kilidi için hata sayısına eklenir (limit 2).
do $mig$
declare d text; n text;
begin
  select pg_get_functiondef('public.aikocu_test_out(text,integer[],numeric,uuid)'::regprocedure) into d;
  n:=replace(d,'passed boolean; output jsonb; notes jsonb;','passed boolean; output jsonb; notes jsonb; f integer;');
  assert n<>d, 'declare not patched';
  d:=n;
  n:=replace(d,E'insert into aikocu.testout_used(user_id,lesson_id) values(u,p_lesson) on conflict do nothing;',
  E'insert into aikocu.testout_used(user_id,lesson_id) values(u,p_lesson) on conflict do nothing;\n    if not (a->>''bypass'')::boolean then\n      update aikocu.lesson_attempts set failures=least(aikocu.attempt_limit(u),failures+1),updated_at=now() where user_id=u and lesson_id=p_lesson returning failures into f;\n      if f>=aikocu.attempt_limit(u) then update aikocu.lesson_attempts set locked_until=now()+interval ''24 hours'',reason=''retry'' where user_id=u and lesson_id=p_lesson; end if;\n    end if;');
  assert n<>d, 'failure branch not patched';
  execute n;
end $mig$;

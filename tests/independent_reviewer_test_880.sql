begin;
do $T$
declare
  o uuid:='11111111-0000-0000-0000-0000000000aa'; h uuid:='aaaaaaaa-0000-0000-0000-000000000001';
  w uuid:='aaaaaaaa-0000-0000-0000-000000000002'; b uuid:='aaaaaaaa-0000-0000-0000-000000000003'; a uuid:='aaaaaaaa-0000-0000-0000-000000000004';
  c uuid; n int; ok boolean; r public.pi_records;
  procedure_dummy int;
begin
  insert into auth.users(id,email) values (h,'h@x'),(w,'w@x'),(b,'b@x'),(a,'a@x');
  insert into public.app_users(id,org_owner_id,username,role,nurse_id,active) values
   (h,o,'h','head','NH',true),(w,o,'w','nurse','NW',true),(b,o,'b','nurse','NB',true),(a,o,'a','nurse','NA',true);
  perform set_config('role','authenticated',true);
  -- helper via claims
  perform set_config('request.jwt.claims',json_build_object('sub',h,'role','authenticated')::text,true);
  insert into public.pi_records(org_owner_id,nurse_id,an,admit_date,diseases) values(o::text,'NW','AN1',current_date,'["pi"]') returning id into c;
  -- 1 head temp -> B
  r:=public.pi_transfer(c,'temp','NB',now()+interval '1 day',null,'t'); assert r.nurse_id='NB','1'; raise notice 'C1 ok';
  -- 2 B view/edit/daily
  perform set_config('request.jwt.claims',json_build_object('sub',b,'role','authenticated')::text,true);
  select count(*) into n from public.pi_records where id=c; assert n=1,'2v';
  update public.pi_records set pt_name='x' where id=c; get diagnostics n=row_count; assert n=1,'2e';
  insert into public.pi_daily(org_owner_id,record_id,d,nurse_id) values(o::text,c,current_date,'NB'); raise notice 'C2 ok';
  -- 3 B delete -> 0
  delete from public.pi_records where id=c; get diagnostics n=row_count; assert n=0,'3 B deleted'; raise notice 'C3 ok (0 rows)';
  -- 4 B onward transfer
  ok:=false; begin perform public.pi_transfer(c,'temp','NA',now()+interval '1 day',null,'x'); exception when others then ok := sqlerrm='forbidden_transfer'; end; assert ok,'4a';
  ok:=false; begin perform public.pi_transfer(c,'permanent','NA',null,null,'x'); exception when others then ok := sqlerrm='forbidden_transfer'; end; assert ok,'4b'; raise notice 'C4 ok';
  -- 6 owner W delete during active temp -> 0
  perform set_config('request.jwt.claims',json_build_object('sub',w,'role','authenticated')::text,true);
  delete from public.pi_records where id=c; get diagnostics n=row_count; assert n=0,'6'; raise notice 'C6 ok';
  -- 9 A unrelated
  perform set_config('request.jwt.claims',json_build_object('sub',a,'role','authenticated')::text,true);
  select count(*) into n from public.pi_records where id=c; assert n=0,'9v';
  update public.pi_records set pt_name='y' where id=c; get diagnostics n=row_count; assert n=0,'9e';
  delete from public.pi_records where id=c; get diagnostics n=row_count; assert n=0,'9d';
  ok:=false; begin perform public.pi_transfer(c,'return'); exception when others then ok:=true; end; assert ok,'9t'; raise notice 'C9 ok';
  -- 5 B return early
  perform set_config('request.jwt.claims',json_build_object('sub',b,'role','authenticated')::text,true);
  r:=public.pi_transfer(c,'return'); assert r.nurse_id='NW' and not (r.hapi ? 'tempTransfer'),'5'; raise notice 'C5 ok';
  -- 7 owner deletes after return -> need a fresh case to keep c for 8; test 7 on c2
  perform set_config('request.jwt.claims',json_build_object('sub',w,'role','authenticated')::text,true);
  -- W (perm owner) can temp transfer own case
  r:=public.pi_transfer(c,'temp','NB',now()+interval '1 day',null,'w'); assert r.nurse_id='NB','W temp';
  r:=public.pi_transfer(c,'return'); assert r.nurse_id='NW','W return';
  -- 8 permanent to B -> B deletes
  r:=public.pi_transfer(c,'permanent','NB',null,null,'move'); assert r.nurse_id='NB','8p';
  delete from public.pi_records where id=c; get diagnostics n=row_count; assert n=0,'8 W still deletes after permanent';
  perform set_config('request.jwt.claims',json_build_object('sub',b,'role','authenticated')::text,true);
  delete from public.pi_records where id=c; get diagnostics n=row_count; assert n=1,'8'; raise notice 'C8 ok (+old owner cannot delete)';
  -- 7 on new case
  perform set_config('request.jwt.claims',json_build_object('sub',w,'role','authenticated')::text,true);
  insert into public.pi_records(org_owner_id,nurse_id,an,admit_date) values(o::text,'NW','AN2',current_date) returning id into c;
  r:=public.pi_transfer(c,'temp','NB',now()+interval '1 day',null,'w'); r:=public.pi_transfer(c,'return');
  delete from public.pi_records where id=c; get diagnostics n=row_count; assert n=1,'7'; raise notice 'C7 ok';
  -- 10 head deletes during temp
  perform set_config('request.jwt.claims',json_build_object('sub',h,'role','authenticated')::text,true);
  insert into public.pi_records(org_owner_id,nurse_id,an,admit_date) values(o::text,'NW','AN3',current_date) returning id into c;
  r:=public.pi_transfer(c,'temp','NB',now()+interval '1 day',null,'t');
  delete from public.pi_records where id=c; get diagnostics n=row_count; assert n=1,'10'; raise notice 'C10 ok';
  -- E1 expired-but-not-returned: B cannot delete/return; W can delete
  insert into public.pi_records(org_owner_id,nurse_id,an,admit_date) values(o::text,'NW','AN4',current_date) returning id into c;
  r:=public.pi_transfer(c,'temp','NB',now()+interval '1 day',null,'t');
  reset role; perform set_config('app.pi_xfer','on',true);
  update public.pi_records set hapi=jsonb_set(hapi,'{tempTransfer,untilAt}',to_jsonb('2020-01-01T00:00:00.000Z'::text)) where id=c;
  perform set_config('app.pi_xfer','off',true); perform set_config('role','authenticated',true);
  perform set_config('request.jwt.claims',json_build_object('sub',b,'role','authenticated')::text,true);
  delete from public.pi_records where id=c; get diagnostics n=row_count; assert n=0,'E1 B';
  ok:=false; begin perform public.pi_transfer(c,'return'); exception when others then ok:=true; end; assert ok,'E1 B return';
  perform set_config('request.jwt.claims',json_build_object('sub',w,'role','authenticated')::text,true);
  delete from public.pi_records where id=c; get diagnostics n=row_count; assert n=1,'E1 W'; raise notice 'E1 expired ok';
  raise notice 'ALL CLAUDE 880 CASES PASSED';
  raise exception 'rollback-by-design';
end $T$;

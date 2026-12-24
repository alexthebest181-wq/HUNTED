create schema t;
create function t.id(n int) returns uuid language sql immutable as $$ select ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
create function t.be(u uuid) returns void language sql as $$ select set_config('request.jwt.claim.sub',u::text,false) $$;
create function t.be(n int) returns void language sql as $$ select t.be(t.id(n)) $$;
create function t.ok(c boolean, what text) returns void language plpgsql as $$ begin if c is not true then raise exception 'FAILED: %',what; end if; raise notice 'ok - %',what; end $$;
create function t.fails(q text, code text, what text) returns void language plpgsql as $$
begin execute q; raise exception 'FAILED: % (no error)',what; exception when others then
  if sqlerrm like 'FAILED:%' then raise; end if;
  if sqlerrm not like '%'||code||'%' then raise exception 'FAILED: % (got: %)',what,sqlerrm; end if; raise notice 'ok - %',what; end $$;
create function t.users(n int) returns void language plpgsql as $$ begin
  for i in 1..n loop insert into auth.users values(t.id(i),'p'||i||'@example.test',jsonb_build_object('username','Player_'||i)); perform t.be(i); perform public.accept_safety(); end loop; end $$;
-- A party of n at 45,25 with 24 host-confirmed points, everyone ready.
create function t.party(n int, r int default 100) returns uuid language plpgsql as $$
declare c text; p uuid; begin
  perform t.be(1); p := public.create_party(); select code into c from game.parties where id=p;
  for i in 2..n loop perform t.be(i); perform public.join_party(c); perform public.set_ready(true); end loop;
  perform t.be(1); perform public.set_area(45,25,r);
  for i in 0..23 loop perform public.add_safe_point(45+(i/6*15-22)/111320.0, 25+(i%6*15-37)/(111320*cos(radians(45)))); end loop;
  return p; end $$;
-- Travel in time by moving every stored timestamp into the past.
create function t.skip(m uuid, s int, keep_online boolean default true) returns void language plpgsql as $$
declare c record; begin
  for c in select table_name tn,column_name cn from information_schema.columns where table_schema='game' and data_type='timestamp with time zone'
     and table_name in ('matches','players','positions','crumbs','objectives','sessions','match_items','traces','photos') loop
    execute format('update game.%I set %I=%I-make_interval(secs=>%s) where %s=$1',c.tn,c.cn,c.cn,s,case when c.tn='matches' then 'id' else 'match_id' end) using m;
  end loop;
  if keep_online then update game.players set last_seen=clock_timestamp() where match_id=m; update game.positions set fix_at=clock_timestamp()-interval '0.5 seconds' where match_id=m; end if;
end $$;
create function t.put(m uuid, u uuid, la float8, lo float8) returns void language sql as $$
  insert into game.positions(match_id,user_id,lat,lng,acc,fix_at,samples,anchor_lat,anchor_lng,crumb_at) values(m,u,la,lo,4,clock_timestamp()-interval '0.1 seconds',5,la,lo,clock_timestamp())
  on conflict(match_id,user_id) do update set lat=excluded.lat,lng=excluded.lng,acc=4,fix_at=excluded.fix_at,samples=5,rejects=0 $$;
create function t.shop(m uuid, u uuid, north float8 default 0) returns void language sql as $$
  select t.put(m,u,shop_lat+north/111320,shop_lng) from game.matches where id=m $$;
create function t.gps(m uuid, u uuid, north float8, acc real default 5) returns jsonb language plpgsql as $$
begin perform t.be(u); perform pg_sleep(0.002); return public.heartbeat(m,45+north/111320,25,acc,0,false); end $$;
create function t.answer(o uuid, u uuid) returns jsonb language plpgsql as $$
declare s game.sessions; k text; a int[]; res jsonb := '[]'; i int; j int; n int; c int; inp int; outp int; tiles int[]; path int[]; g int[]; r int[];
begin
  select * into s from game.sessions where objective_id=o and user_id=u; select kind into k from game.objectives where id=o; return t.solve(k,s.puzzle,s.secret); end $$;
create function t.solve(k text, pz jsonb, sc jsonb) returns jsonb language plpgsql as $$
declare a int[]; res jsonb := '[]'; j int; n int; g int[]; r int[]; best jsonb;
begin
  if k in ('memory','memory_master') then return pz->'seq'; end if;
  if k in ('container','override') then return sc->'code'; end if;
  if k='signal' then return jsonb_build_array(pz->'freq',pz->'gain'); end if;
  if k='tiles' then
    select array_agg(value::int order by ordinality) into a from jsonb_array_elements_text(pz->'tiles') with ordinality;
    for i in 1..9 loop if a[i]<>i then j := array_position(a,i); res := res||jsonb_build_array(jsonb_build_array(i-1,j-1)); a[j]:=a[i]; a[i]:=i; end if; end loop; return res; end if;
  if k='gears' then
    -- Try every turn count 0..7 for each gear.
    for x in 0..4095 loop
      r := array[x&7,(x>>3)&7,(x>>6)&7,(x>>9)&7]; select array_agg(value::int order by ordinality) into g from jsonb_array_elements_text(pz->'gears') with ordinality;
      if (g[1]+r[1]-r[2]+16)%8=0 and (g[2]+r[2]-r[1]-r[3]+16)%8=0 and (g[3]+r[3]-r[2]-r[4]+16)%8=0 and (g[4]+r[4]-r[3]+16)%8=0 then
        for i in 1..4 loop for q in 1..r[i] loop res := res||jsonb_build_array(jsonb_build_array(i-1,1)); end loop; end loop; return res; end if;
    end loop; return null; end if;
  -- circuits: search monotone paths, which the generator always leaves open
  n := (pz->>'n')::int; return t.wire(n,pz->'tiles',0,8,array_fill(0,array[n*n]));
end $$;
create function t.wire(n int, tiles jsonb, c int, inp int, rots int[]) returns jsonb language plpgsql as $$
declare o int; res jsonb; w int;
begin
  foreach o in array array[2,4] loop
    w := null; for q in 0..3 loop if game.rot((tiles->>c)::int,q)=(inp|o) then w:=q; end if; end loop;
    if w is null then continue; end if; rots[c+1] := w;
    if c=n*n-1 then if o=2 then return to_jsonb(rots); end if; continue; end if;
    if o=2 and c%n<n-1 then res := t.wire(n,tiles,c+1,8,rots); elsif o=4 and c<n*(n-1) then res := t.wire(n,tiles,c+n,1,rots); else res := null; end if;
    if res is not null then return res; end if;
  end loop; return null; end $$;
-- Walk to an objective, solve it and wait out the required time.
create function t.complete(m uuid, o uuid, u uuid) returns void language plpgsql as $$
declare x game.objectives; begin
  select * into x from game.objectives where id=o; perform t.put(m,u,x.lat,x.lng); perform t.be(u); perform public.start_objective(m,o);
  perform public.submit_objective(m,o,t.answer(o,u)); update game.sessions set active=required where objective_id=o; perform t.put(m,u,x.lat,x.lng); perform public.heartbeat(m); end $$;
create function t.killer(m uuid) returns uuid language sql as $$ select user_id from game.players where match_id=m and team='killer' order by user_id limit 1 $$;
create function t.surv(m uuid, k int) returns uuid language sql as $$ select user_id from game.players where match_id=m and team='survivor' order by user_id offset k-1 limit 1 $$;
create function t.hunt(n int) returns uuid language plpgsql as $$ declare m uuid; u uuid; begin
  perform t.party(n); perform t.be(1); m := public.start_match(); perform t.skip(m,181); perform game.advance(m);
  for u in select user_id from game.players where match_id=m loop perform t.put(m,u,45,25); end loop; return m; end $$;

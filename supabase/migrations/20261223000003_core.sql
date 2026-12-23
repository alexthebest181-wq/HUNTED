-- Internal rules. Nothing here can be called by a phone.
create function game.cfg(k text) returns numeric language sql stable as $$ select (value#>>'{}')::numeric from game.config where key=k $$;

create function game.dist(a1 float8, o1 float8, a2 float8, o2 float8) returns float8 language sql immutable as $$
  select 12742000 * asin(least(1, sqrt(sin(radians(a2-a1)/2)^2 + cos(radians(a1))*cos(radians(a2))*sin(radians(o2-o1)/2)^2))) $$;

create function game.shift(lat float8, lng float8, metres float8, out olat float8, out olng float8) language plpgsql volatile as $$
declare a float8 := random()*2*pi(); r float8 := metres*sqrt(random());
begin olat := lat + r*cos(a)/111320; olng := lng + r*sin(a)/(111320*greatest(cos(radians(lat)),0.01)); end $$;

create function game.uid() returns uuid language plpgsql stable as $$
declare u uuid := auth.uid();
begin
  if u is null or not exists(select 1 from game.profiles where id=u) then raise exception 'NOT_SIGNED_IN'; end if;
  return u;
end $$;

create function game.limit_rate(u uuid, act text, maxhits int, secs int) returns void language plpgsql as $$
declare h int;
begin
  insert into game.rate as r values(u,act,clock_timestamp(),1)
  on conflict(user_id,action) do update set
    hits = case when r.window_start < clock_timestamp()-make_interval(secs=>secs) then 1 else r.hits+1 end,
    window_start = case when r.window_start < clock_timestamp()-make_interval(secs=>secs) then clock_timestamp() else r.window_start end
  returning hits into h;
  if h > maxhits then raise exception 'TOO_FAST'; end if;
end $$;

create function game.level_info(xp int) returns jsonb language plpgsql stable as $$
declare bands jsonb := (select value from game.config where key='levels'); lvl int := 1; rest int := xp; need int; b jsonb;
begin
  loop
    for b in select * from jsonb_array_elements(bands) loop
      need := (b->>1)::int; exit when b->>0 is null or lvl <= (b->>0)::int;
    end loop;
    exit when rest < need;
    rest := rest - need; lvl := lvl + 1;
  end loop;
  return jsonb_build_object('level',lvl,'xp',rest,'needed',need,'total',xp);
end $$;

create function game.give_coins(u uuid, amt int, why text, m uuid, idem text) returns boolean language plpgsql as $$
declare bal int;
begin
  if amt = 0 or exists(select 1 from game.coin_ledger where idem_key=idem) then return false; end if;
  update game.profiles set coins=coins+amt where id=u and coins+amt>=0 returning coins into bal;
  if bal is null then raise exception 'NOT_ENOUGH_COINS'; end if;
  insert into game.coin_ledger(user_id,amount,balance_after,reason,match_id,idem_key) values(u,amt,bal,why,m,idem);
  if amt > 0 and m is not null then update game.players set coins_earned=coins_earned+amt where match_id=m and user_id=u; end if;
  return true;
end $$;

create function game.give_xp(u uuid, amt int, why text, m uuid, idem text) returns boolean language plpgsql as $$
declare lv int;
begin
  insert into game.xp_ledger(user_id,amount,reason,match_id,idem_key) values(u,amt,why,m,idem) on conflict(idem_key) do nothing;
  if not found then return false; end if;
  update game.profiles set total_xp=total_xp+amt where id=u returning (game.level_info(total_xp)->>'level')::int into lv;
  update game.players set xp_earned=xp_earned+amt where match_id=m and user_id=u;
  insert into game.user_cosmetics(user_id,cosmetic_id) select u,id from game.cosmetics where level_required<=lv on conflict do nothing;
  return true;
end $$;

create function game.pulse(m uuid) returns void language sql as $$
  insert into public.match_pulse values(m,1) on conflict(match_id) do update set seq=match_pulse.seq+1 $$;
create function game.ppulse(p uuid) returns void language sql as $$
  insert into public.party_pulse values(p,1) on conflict(party_id) do update set seq=party_pulse.seq+1 $$;

create function game.event(m uuid, tm text, u uuid, k text, d jsonb default '{}') returns void language sql as $$
  insert into game.events(match_id,team,user_id,kind,data) values(m,tm,u,k,d); select game.pulse(m) $$;

-- Digital activity: rough, delayed areas. Cloak suppresses it, Ghost blurs it.
create function game.activity(m uuid, u uuid, src text, instant boolean default false) returns void language plpgsql as $$
declare p game.players; pos game.positions; r float8; s record; mt game.matches;
begin
  select * into p from game.players where match_id=m and user_id=u;
  select * into pos from game.positions where match_id=m and user_id=u;
  select * into mt from game.matches where id=m;
  if pos is null or p.team<>'survivor' or (p.cloak_until>clock_timestamp() and not instant) then return; end if;
  r := greatest(25, mt.radius*0.3) * case when p.role='ghost' then 2 else 1 end;
  s := game.shift(pos.lat,pos.lng,r*0.8);
  insert into game.traces(match_id,lat,lng,radius,visible_at,expires_at,source) values(m,s.olat,s.olng,r::int,
    clock_timestamp()+make_interval(secs=>case when instant then 0 else game.cfg('trace_delay')::int end),
    clock_timestamp()+make_interval(secs=>case when instant then 0 else game.cfg('trace_delay')::int end + game.cfg('trace_life')::int),src);
end $$;

-- ---------- puzzles ----------
create function game.rot(mask int, n int) returns int language plpgsql immutable as $$
begin for i in 1..(n%4) loop mask := ((mask<<1)&15)|(mask>>3); end loop; return mask; end $$;

create function game.gear_turn(st int[], links jsonb, i int, dir int) returns int[] language plpgsql immutable as $$
declare j int;
begin
  st[i+1] := (st[i+1]+dir+8)%8;
  for j in select value::int from jsonb_array_elements_text(links->i) loop st[j+1] := (st[j+1]-dir+8)%8; end loop;
  return st;
end $$;

create function game.make_puzzle(kind text, out puzzle jsonb, out secret jsonb) language plpgsql volatile as $$
declare n int; mv text[]; tiles int[]; c int; inp int; outp int; a int[]; b int[]; i int; j int; t int; links jsonb; d1 int;d2 int;d3 int;k int;
begin
  secret := '{}';
  if kind in ('circuit','circuit_adv') then
    -- Bits: 1 north, 2 east, 4 south, 8 west. Current enters top-left from the west and leaves bottom-right to the east.
    n := case kind when 'circuit' then 3 else 5 end;
    select array_agg(x order by random()) into mv from (select unnest(array_fill('E'::text,array[n-1])||array_fill('S'::text,array[n-1])) x) q;
    tiles := array(select case when random()<0.5 then 5 else 3 end from generate_series(1,n*n)); c := 0; inp := 8;
    for i in 1..(2*n-1) loop
      outp := case when i=2*n-1 or mv[i]='E' then 2 else 4 end;
      tiles[c+1] := inp|outp;
      if outp=2 then c:=c+1; inp:=8; else c:=c+n; inp:=1; end if;
    end loop;
    for i in 1..n*n loop tiles[i] := game.rot(tiles[i], floor(random()*4)::int); end loop;
    puzzle := jsonb_build_object('n',n,'tiles',to_jsonb(tiles));
  elsif kind in ('memory','memory_master') then
    n := case kind when 'memory' then 4 else 9 end;
    a := array(select floor(random()*n)::int from generate_series(1,case kind when 'memory' then 5 else 8 end));
    puzzle := jsonb_build_object('pads',n,'seq',to_jsonb(a));
  elsif kind='container' then
    puzzle := '{"digits":3}'; secret := jsonb_build_object('code',to_jsonb(array(select floor(random()*10)::int from generate_series(1,3))));
  elsif kind='tiles' then
    loop
      select array_agg(x order by random()) into a from generate_series(1,9) x;
      exit when (select count(*) from generate_series(1,9) x where a[x]=x) <= 2;
    end loop;
    puzzle := jsonb_build_object('tiles',to_jsonb(a));
  elsif kind='signal' then
    puzzle := jsonb_build_object('freq',10+floor(random()*81)::int,'gain',10+floor(random()*81)::int,'tolerance',3);
  elsif kind='override' then
    d3 := 1+floor(random()*5)::int; k := 1+floor(random()*4)::int; d1 := d3+k; d2 := floor(random()*10)::int; t := 1+floor(random()*4)::int;
    puzzle := jsonb_build_object('digits',4,'clues',jsonb_build_array(
      format('Digit 3 is %s minus %s.',d3+t,t), format('Digit 1 is %s more than digit 3.',k),
      format('Digits 1 and 2 add up to %s.',d1+d2), 'Digit 4 is the gap between digits 1 and 2.'));
    secret := jsonb_build_object('code',jsonb_build_array(d1,d2,d3,abs(d1-d2)));
  elsif kind='gears' then
    links := '[[1],[0,2],[1,3],[2]]';
    loop
      b := array[0,0,0,0];
      for i in 1..4 loop b := game.gear_turn(b,links,i-1,floor(random()*5)::int-2); end loop;
      exit when (select count(*) from unnest(b) x where x<>0)>=3;
    end loop;
    puzzle := jsonb_build_object('steps',8,'links',links,'gears',to_jsonb(b));
  else raise exception 'BAD_KIND %',kind; end if;
end $$;

create function game.check_puzzle(kind text, puzzle jsonb, secret jsonb, ans jsonb) returns jsonb language plpgsql stable as $$
declare n int; tiles int[]; c int := 0; port int := 8; outp int; a int[]; g int[]; s jsonb; i int; j int; hints text[] := '{}';
begin
  if jsonb_typeof(ans) <> 'array' or jsonb_array_length(ans) > 200 then return '{"ok":false}'; end if;
  if kind in ('circuit','circuit_adv') then
    n := (puzzle->>'n')::int; if jsonb_array_length(ans)<>n*n then return '{"ok":false}'; end if;
    for i in 0..n*n-1 loop tiles[i+1] := game.rot((puzzle->'tiles'->>i)::int, abs((ans->>i)::int)); end loop;
    for i in 1..n*n loop
      if tiles[c+1]&port=0 then return '{"ok":false}'; end if;
      outp := tiles[c+1]-port;
      if c=n*n-1 and outp=2 then return '{"ok":true}'; end if;
      if (outp=1 and c<n) or (outp=4 and c>=n*(n-1)) or (outp=2 and c%n=n-1) or (outp=8 and c%n=0) then return '{"ok":false}'; end if;
      c := c + case outp when 1 then -n when 4 then n when 2 then 1 else -1 end;
      port := case outp when 1 then 4 when 4 then 1 when 2 then 8 else 2 end;
    end loop;
    return '{"ok":false}';
  elsif kind in ('memory','memory_master') then return jsonb_build_object('ok',ans=puzzle->'seq');
  elsif kind in ('container','override') then
    if jsonb_array_length(ans)<>jsonb_array_length(secret->'code') then return '{"ok":false}'; end if;
    if ans=secret->'code' then return '{"ok":true}'; end if;
    if kind='override' then return '{"ok":false}'; end if;
    for i in 0..jsonb_array_length(ans)-1 loop
      hints := hints || case when (ans->>i)::int<(secret->'code'->>i)::int then 'higher' when (ans->>i)::int>(secret->'code'->>i)::int then 'lower' else 'correct' end;
    end loop;
    return jsonb_build_object('ok',false,'hints',to_jsonb(hints));
  elsif kind='tiles' then
    select array_agg(value::int order by ordinality) into a from jsonb_array_elements_text(puzzle->'tiles') with ordinality;
    for s in select * from jsonb_array_elements(ans) loop
      i := (s->>0)::int+1; j := (s->>1)::int+1;
      if i not between 1 and 9 or j not between 1 and 9 then return '{"ok":false}'; end if;
      c := a[i]; a[i] := a[j]; a[j] := c;
    end loop;
    return jsonb_build_object('ok',a=array[1,2,3,4,5,6,7,8,9]);
  elsif kind='signal' then
    return jsonb_build_object('ok',jsonb_array_length(ans)=2 and abs((ans->>0)::numeric-(puzzle->>'freq')::int)<=(puzzle->>'tolerance')::int
      and abs((ans->>1)::numeric-(puzzle->>'gain')::int)<=(puzzle->>'tolerance')::int);
  elsif kind='gears' then
    select array_agg(value::int order by ordinality) into g from jsonb_array_elements_text(puzzle->'gears') with ordinality;
    for s in select * from jsonb_array_elements(ans) loop
      if (s->>0)::int not between 0 and 3 or (s->>1)::int not in (-1,1) then return '{"ok":false}'; end if;
      g := game.gear_turn(g,puzzle->'links',(s->>0)::int,(s->>1)::int);
    end loop;
    return jsonb_build_object('ok',g=array[0,0,0,0]);
  end if;
  return '{"ok":false}';
end $$;

-- ---------- match lifecycle ----------
create function game.fresh_pos(m uuid, u uuid) returns game.positions language sql stable as $$
  select * from game.positions where match_id=m and user_id=u and acc<=game.cfg('fix_max_acc')
    and fix_at>clock_timestamp()-make_interval(secs=>game.cfg('fix_max_age')::int) $$;

create function game.in_range(m uuid, u uuid, o game.objectives) returns boolean language sql stable as $$
  select coalesce((select game.dist(p.lat,p.lng,o.lat,o.lng) <= game.cfg('objective_radius')+least(p.acc*0.5,game.cfg('gps_tolerance_max'))
    from game.fresh_pos(m,u) p),false) $$;

-- Gives Accelerator / Contract back when an objective vanishes under a player's feet.
create function game.drop_sessions(oid uuid, except_user uuid) returns void language sql as $$
  update game.players p set accel=p.accel or s.accel, contract=p.contract or s.contract
    from game.sessions s where s.objective_id=oid and s.user_id is distinct from except_user and p.match_id=s.match_id and p.user_id=s.user_id;
  delete from game.sessions where objective_id=oid and user_id is distinct from except_user $$;

create function game.award(u uuid, m uuid) returns void language plpgsql as $$
declare s game.stats; p game.players; mt game.matches; a record; v int; lv int;
begin
  select * into s from game.stats where user_id=u; select * into p from game.players where match_id=m and user_id=u;
  select * into mt from game.matches where id=m;
  lv := (game.level_info((select total_xp from game.profiles where id=u))->>'level')::int;
  for a in select * from game.achievements x where not exists(select 1 from game.user_achievements where user_id=u and achievement_id=x.id) loop
    v := case a.metric when 'matches' then s.matches when 'escapes' then s.escapes when 'clean_escapes' then s.clean_escapes
      when 'killer_wins' then s.killer_wins when 'hard_objectives' then s.hard_objectives when 'match_objectives' then p.objectives
      when 'match_tags' then p.tags when 'level' then lv
      when 'clutch' then (mt.winner=p.team and p.status in ('alive','escaped') and mt.ended_at<mt.ends_at and mt.ended_at>mt.ends_at-interval '60 seconds')::int
      when 'roles_won' then (select count(distinct q.role) from game.players q join game.matches w on w.id=q.match_id where q.user_id=u and w.winner=q.team and q.role not in ('survivor','killer'))
      else 0 end;
    if v >= a.threshold then
      insert into game.user_achievements(user_id,achievement_id,match_id) values(u,a.id,m) on conflict do nothing;
      if a.cosmetic_id is not null then insert into game.user_cosmetics(user_id,cosmetic_id) values(u,a.cosmetic_id) on conflict do nothing; end if;
    end if;
  end loop;
end $$;

create function game.finish(m uuid, win text, at_time timestamptz) returns void language plpgsql as $$
declare p game.players; mt game.matches; done boolean;
begin
  update game.matches set phase='ended',winner=win,ended_at=at_time where id=m and phase<>'ended' returning * into mt;
  if not found then return; end if;
  for p in select * from game.players where match_id=m order by user_id loop
    done := p.status <> 'abandoned';
    if done then
      perform game.give_xp(p.user_id,game.cfg('xp_match')::int,'match',m,m||':match:'||p.user_id);
      perform game.give_coins(p.user_id,game.cfg('participation_coins')::int,'match',m,m||':match:'||p.user_id);
      if p.team=win then perform game.give_coins(p.user_id,game.cfg('win_coins')::int,'win',m,m||':win:'||p.user_id); end if;
      if p.team='killer' and win='killer' then perform game.give_xp(p.user_id,game.cfg('xp_killer_win')::int,'killer_win',m,m||':kwin:'||p.user_id); end if;
      if p.team='survivor' and p.status='alive' then perform game.give_xp(p.user_id,game.cfg('xp_survive')::int,'survived',m,m||':alive:'||p.user_id); end if;
    end if;
    update game.stats set matches=matches+done::int, survivor_matches=survivor_matches+(done and p.team='survivor')::int,
      survivor_wins=survivor_wins+(done and win='survivor' and p.team='survivor')::int, killer_wins=killer_wins+(done and win='killer' and p.team='killer')::int,
      eliminated=eliminated+(p.status='eliminated')::int, escapes=escapes+(p.status='escaped')::int,
      clean_escapes=clean_escapes+(p.status='escaped' and not p.last_chance_used)::int,
      survival_seconds=survival_seconds+case when done and p.team='survivor' then greatest(0,extract(epoch from coalesce(p.out_at,at_time)-mt.hunt_at))::bigint else 0 end
      where user_id=p.user_id;
    perform game.award(p.user_id,m);
  end loop;
  -- Location data is not kept after the match.
  delete from game.positions where match_id=m; delete from game.crumbs where match_id=m; delete from game.traces where match_id=m; delete from game.sessions where match_id=m;
  update game.matches set points='[]' where id=m;
  update game.parties set match_id=null where match_id=m;
  update game.party_members set ready=false where party_id=mt.party_id;
  perform game.event(m,null,null,'match_ended',jsonb_build_object('winner',win));
  if exists(select 1 from game.parties where id=mt.party_id) then perform game.ppulse(mt.party_id); end if;
end $$;

-- Moves time forward. Called under a row lock before every action and by a scheduled job.
create function game.advance(m uuid) returns game.matches language plpgsql as $$
declare mt game.matches; p game.players; t timestamptz := clock_timestamp();
begin
  select * into mt from game.matches where id=m for update;
  if not found then raise exception 'NO_MATCH'; end if;
  if mt.phase='ended' then return mt; end if;
  if mt.phase='prep' and t>=mt.hunt_at then
    update game.matches set phase='hunt' where id=m returning * into mt; perform game.event(m,null,null,'hunt_started');
  end if;
  if mt.phase='hunt' and t>=mt.ends_at then
    perform game.finish(m,'survivor',mt.ends_at); select * into mt from game.matches where id=m; return mt;
  end if;
  for p in select * from game.players where match_id=m and status='alive' and last_seen<t-make_interval(secs=>game.cfg('disconnect_seconds')::int) order by user_id loop
    if not p.disconnected then
      update game.players set disconnected=true,extract_since=null where match_id=m and user_id=p.user_id;
      perform game.event(m,p.team,null,'disconnected',jsonb_build_object('name',(select username from game.profiles where id=p.user_id)));
    end if;
    if p.last_seen<t-make_interval(secs=>game.cfg('abandon_seconds')::int) then
      update game.players set status='abandoned',out_at=t where match_id=m and user_id=p.user_id; perform game.pulse(m);
    end if;
  end loop;
  if not exists(select 1 from game.players where match_id=m and team='survivor' and status='alive') then
    perform game.finish(m,case when exists(select 1 from game.players where match_id=m and status='escaped') then 'survivor' else 'killer' end,t);
    select * into mt from game.matches where id=m;
  end if;
  return mt;
end $$;

-- Lock, advance, and check that this player may act now.
create function game.actor(m uuid, need_team text, need_phase text) returns game.players language plpgsql as $$
declare mt game.matches; p game.players;
begin
  if not exists(select 1 from game.players where match_id=m and user_id=game.uid()) then raise exception 'NO_MATCH'; end if;
  mt := game.advance(m);
  select * into p from game.players where match_id=m and user_id=game.uid();
  if mt.phase='ended' then raise exception 'MATCH_ENDED'; end if;
  if p.status<>'alive' then raise exception 'NOT_ALIVE'; end if;
  if need_team is not null and p.team<>need_team then raise exception 'WRONG_TEAM'; end if;
  if need_phase is not null and mt.phase<>need_phase then raise exception 'WRONG_PHASE'; end if;
  if p.restricted then raise exception 'OUTSIDE_AREA'; end if;
  return p;
end $$;

create function game.try_complete(o game.objectives, u uuid) returns boolean language plpgsql as $$
declare s game.sessions; p game.players; mt game.matches; m uuid := o.match_id; r int; total int; hards int; pt jsonb; c record; sh record;
begin
  select * into s from game.sessions where objective_id=o.id and user_id=u;
  if s is null or not s.solved or s.active<s.required or o.sabotaged_until>clock_timestamp() or not game.in_range(m,u,o) then return false; end if;
  update game.objectives set done_by=u,done_at=clock_timestamp() where id=o.id and done_at is null;
  if not found then return false; end if;
  select * into p from game.players where match_id=m and user_id=u;
  r := o.reward + case when p.role='scavenger' then game.cfg('scavenger_bonus')::int else 0 end;
  perform game.give_coins(u,r,'objective',m,'obj:'||o.id);
  if s.contract then perform game.give_coins(u,game.cfg('contract_bonus')::int,'contract',m,'contract:'||m||':'||u); end if;
  perform game.give_xp(u,o.xp,'objective',m,'obj:'||o.id);
  update game.players set objectives=objectives+1,hard=hard+o.hard::int where match_id=m and user_id=u;
  update game.stats set objectives=objectives+1,hard_objectives=hard_objectives+o.hard::int where user_id=u;
  perform game.drop_sessions(o.id,u); delete from game.sessions where objective_id=o.id;
  if o.team='killer' then
    -- Clue box: rough, at least a minute old, never live.
    for c in select * from game.crumbs k where k.match_id=m and k.at<clock_timestamp()-interval '60 seconds'
      order by random() limit case when p.role='tracker' then 2 else 1 end loop
      sh := game.shift(c.lat,c.lng,20);
      insert into game.traces(match_id,lat,lng,radius,visible_at,expires_at,source) values(m,sh.olat,sh.olng,35,clock_timestamp(),clock_timestamp()+interval '120 seconds','clue');
    end loop;
    perform game.event(m,'killer',null,'clue_found'); return true;
  end if;
  perform game.activity(m,u,'objective');
  perform game.event(m,'survivor',null,'objective_done',jsonb_build_object('hard',o.hard));
  select count(*),count(*) filter(where hard) into total,hards from game.objectives where match_id=m and team='survivor' and done_at is not null;
  select * into mt from game.matches where id=m;
  if mt.extraction_at is null and total>=mt.need_total and hards>=mt.need_hard then
    select x into pt from jsonb_array_elements(mt.points) x order by random() limit 1;
    update game.matches set ex_lat=(pt->>0)::float8,ex_lng=(pt->>1)::float8,extraction_at=clock_timestamp() where id=m;
    perform game.event(m,null,null,'extraction_active');
  end if;
  return true;
end $$;

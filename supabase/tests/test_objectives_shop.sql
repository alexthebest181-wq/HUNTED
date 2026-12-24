do $$ declare k text; z record; a jsonb; begin
  foreach k in array array['circuit','circuit_adv','memory','memory_master','container','tiles','signal','override','gears'] loop
    for i in 1..40 loop
      select * into z from game.make_puzzle(k); a := t.solve(k,z.puzzle,z.secret);
      if a is null or not (game.check_puzzle(k,z.puzzle,z.secret,a)->>'ok')::boolean then raise exception 'FAILED: % unsolvable %',k,z.puzzle; end if;
      if (game.check_puzzle(k,z.puzzle,z.secret,'[]')->>'ok')::boolean then raise exception 'FAILED: % accepts nothing %',k,z.puzzle; end if;
    end loop; perform t.ok(true,k||': 40 random puzzles solvable, empty answer refused');
  end loop;
  perform t.ok(game.check_puzzle('container','{"digits":3}','{"code":[5,5,5]}','[1,5,9]')->'hints'='["higher","correct","lower"]','container hints');
end $$;
select t.users(5);
do $$ declare m uuid; s uuid; s2 uuid; k uuid; o game.objectives; o2 game.objectives; kob uuid; c0 int; j jsonb; e int; la float8; begin
  m := t.hunt(5); s := t.surv(m,1); s2 := t.surv(m,2); k := t.killer(m);
  update game.players set role='survivor' where match_id=m and team='survivor'; update game.players set role='killer' where user_id=k;
  perform t.ok((select count(*) filter(where not hard)=6 and count(*) filter(where hard)=4 from game.objectives where match_id=m and team='survivor'),'6 normal + 4 hard');
  perform t.ok((select count(*) from game.objectives where match_id=m and team='killer')=3,'3 killer objectives');
  perform t.ok(not exists(select 1 from game.objectives where match_id=m and game.dist(45,25,lat,lng)>100),'objectives inside the area');
  select * into o from game.objectives where match_id=m and team='survivor' and not hard limit 1;
  perform t.be(s); perform t.put(m,s,o.lat+20/111320.0,o.lng); perform t.fails(format('select public.start_objective(%L,%L)',m,o.id),'TOO_FAR','20 m away cannot start');
  perform t.put(m,s,o.lat+4/111320.0,o.lng); perform public.start_objective(m,o.id); j := public.submit_objective(m,o.id,t.answer(o.id,s));
  perform t.ok((j->>'ok')::boolean and not (j->>'done')::boolean,'solving instantly does not finish early');
  update game.sessions set last_ok=clock_timestamp()-interval '3 seconds' where objective_id=o.id; perform t.put(m,s,o.lat+30/111320.0,o.lng); perform public.heartbeat(m);
  perform t.ok((select active from game.sessions where objective_id=o.id)=0,'time pauses out of range');
  perform t.put(m,s,o.lat,o.lng); perform public.heartbeat(m); perform t.ok((select active from game.sessions where objective_id=o.id) between 2.9 and 4,'time resumes in range');
  c0 := (select coins from game.profiles where id=s); update game.sessions set active=15 where objective_id=o.id; perform public.heartbeat(m);
  perform t.ok((select coins from game.profiles where id=s)=c0+50,'normal objective pays 50');
  perform t.fails(format('select public.submit_objective(%L,%L,%L)',m,o.id,'[]'),'ALREADY_DONE','cannot complete twice'); perform public.heartbeat(m);
  perform t.ok((select coins from game.profiles where id=s)=c0+50 and (select total_xp from game.profiles where id=s)=50,'no repeat reward');
  perform t.be(k); j := public.match_state(m); perform t.ok(j->'progress'->>'done'='1' and jsonb_array_length(j->'objectives')=3 and j->'shop' is null and j->'extraction' is null,'killers see total progress and only their own objectives');
  perform t.ok(not exists(select 1 from game.objectives z, jsonb_path_query(j,'$.** ? (@.lat != null)') q where z.match_id=m and z.team='survivor' and jsonb_typeof(q)='object' and (q->>'lat')::float8=z.lat and (q->>'lng')::float8=z.lng),'survivor objective coordinates never reach a killer');
  -- sabotage
  perform public.sabotage(m); perform t.fails(format('select public.sabotage(%L)',m),'COOLDOWN','killer sabotage cooldown'); select * into o2 from game.objectives where match_id=m and sabotaged_until is not null;
  perform t.be(s); perform t.put(m,s,o2.lat,o2.lng); perform t.fails(format('select public.start_objective(%L,%L)',m,o2.id),'SABOTAGED','sabotaged objective blocked');
  perform t.ok((select x->>'sabotaged_until' from jsonb_array_elements(public.match_state(m)->'objectives') x where x->>'id'=o2.id::text) is not null,'survivors see the sabotage');
  -- shop
  j := public.match_state(m); perform t.ok(j->'shop_at'->>'in_range'='false' and jsonb_array_length(j->'shop')=10,'survivors see where the shop is');
  perform t.ok((select game.dist(x.shop_lat,x.shop_lng,x.lat,x.lng)<=x.radius and not exists(select 1 from game.objectives z where z.match_id=m and game.dist(z.lat,z.lng,x.shop_lat,x.shop_lng)<5)
    and not exists(select 1 from jsonb_array_elements(x.points) q where game.dist((q->>0)::float8,(q->>1)::float8,x.shop_lat,x.shop_lng)<5) from game.matches x where x.id=m),'shop is inside the area and on no objective or extraction spot');
  update game.profiles set coins=500 where id=s; perform t.shop(m,s,12); perform t.fails(format('select public.buy_item(%L,''cloak'')',m),'NOT_AT_SHOP','cannot buy 12 metres away');
  perform t.ok((select coins from game.profiles where id=s)=500 and not exists(select 1 from game.match_items where match_id=m),'buying from afar costs nothing');
  perform t.be(k); perform t.ok(public.match_state(m)->'shop_at' is null and not exists(select 1 from game.matches x, jsonb_path_query(public.match_state(m),'$.** ? (@.lat != null)') q where x.id=m and jsonb_typeof(q)='object' and (q->>'lat')::float8=x.shop_lat and (q->>'lng')::float8=x.shop_lng),'killers are never told where the shop is'); perform t.be(s);
  perform t.shop(m,s,3); perform t.ok(public.match_state(m)->'shop_at'->>'in_range'='true','standing at the shop');
  update game.profiles set coins=0 where id=s; perform t.fails(format('select public.buy_item(%L,''cloak'')',m),'NOT_ENOUGH_COINS','no coins, no item');
  perform t.ok(not exists(select 1 from game.match_items where match_id=m),'failed purchase leaves nothing');
  update game.profiles set coins=2000 where id in(s,s2);
  perform t.ok((select jsonb_object_agg(id,price) from game.items)='{"cloak":100,"decoy":100,"radio_reset":100,"override":75,"accelerator":100,"route_planner":50,"last_chance":300,"relocator":150,"emergency":150,"contract":75}','agreed prices');
  for j in select to_jsonb(id) from game.items loop perform public.buy_item(m,j#>>'{}'); end loop;
  perform t.ok((select coins from game.profiles where id=s)=800,'all ten items cost 1200'); perform t.fails(format('select public.buy_item(%L,''cloak'')',m),'ALREADY_BOUGHT','one of each per match');
  perform t.ok((select sum(amount) from game.coin_ledger where user_id=s and reason like 'item:%')=-1200,'purchases are in the ledger');
  perform t.be(k); perform t.fails(format('select public.buy_item(%L,''cloak'')',m),'WRONG_TEAM','killers cannot use the survivor shop'); perform t.be(s);
  perform t.put(m,s,o2.lat,o2.lng);
  perform public.use_item(m,'override',o2.id); perform t.ok((select sabotaged_until is null from game.objectives where id=o2.id),'Override clears sabotage'); perform t.fails(format('select public.use_item(%L,''override'',%L)',m,o2.id),'ALREADY_USED','items are single use');
  perform public.use_item(m,'accelerator'); perform public.use_item(m,'contract'); perform public.start_objective(m,o2.id);
  perform t.ok((select required=(case when o2.hard then 12.5 else 7.5 end) from game.sessions where objective_id=o2.id and user_id=s),'Accelerator halves the time');
  perform t.complete(m,o2.id,s2); perform t.ok((select accel and contract from game.players where match_id=m and user_id=s),'modifiers return if a teammate finishes first');
  select * into o from game.objectives where match_id=m and team='survivor' and done_at is null and hard limit 1; perform t.complete(m,o.id,s);
  perform t.ok((select coins from game.profiles where id=s)=950,'hard 100 + contract 50');
  select * into o from game.objectives where match_id=m and team='survivor' and done_at is null and hard limit 1; perform t.complete(m,o.id,s); perform t.ok((select coins from game.profiles where id=s)=1050,'contract pays once');
  select * into o from game.objectives where match_id=m and team='survivor' and done_at is null limit 1; perform t.be(s); perform public.use_item(m,'relocator',o.id);
  perform t.ok((select game.dist(lat,lng,o.lat,o.lng)>3 from game.objectives where id=o.id) and (select count(*) from game.objectives where match_id=m and team='survivor')=10,'Relocator moves without duplicating');
  -- radio items
  perform t.fails(format('select public.use_item(%L,''radio_reset'')',m),'NOT_DISRUPTED','Radio Reset needs a disruption'); update game.players set role='disrupter' where match_id=m and user_id=k; perform t.be(k); perform public.use_ability(m); perform t.fails(format('select public.use_ability(%L)',m),'COOLDOWN','disruption cooldown');
  perform t.ok((select extract(epoch from ability_ready_at-clock_timestamp()) between 118 and 120 from game.players where match_id=m and user_id=k),'120 s cooldown'); perform t.be(s);
  perform t.ok((public.radio_transmit(m)->>'disrupted')::boolean,'disrupted transmit asks first'); perform t.ok(not exists(select 1 from game.traces where match_id=m and source='radio'),'asking makes no ping');
  perform public.use_item(m,'emergency',null,'north gate'); perform t.ok(not exists(select 1 from game.traces where match_id=m and source='radio'),'Emergency Transmission makes no ping');
  j := public.radio_transmit(m,true); perform t.ok((j->>'allowed')::boolean and exists(select 1 from game.traces where match_id=m and source='radio'),'forced transmit makes a rough ping');
  perform t.be(k); j := public.match_state(m); perform t.ok(jsonb_array_length(j->'traces')>=1 and not (j->'traces'->0 ? 'source') and j::text not like '%north gate%','ping is anonymous and messages stay private'); perform t.be(s);
  perform public.use_item(m,'radio_reset'); perform t.ok((public.radio_transmit(m)->>'allowed')::boolean,'Radio Reset restores radio');
  select count(*) into e from game.traces where match_id=m; perform public.use_item(m,'cloak'); perform game.activity(m,s,'item'); perform t.ok((select count(*) from game.traces where match_id=m)=e,'Cloak hides activity');
  perform public.use_item(m,'decoy'); perform t.put(m,s,45.0005,25); perform public.use_item(m,'decoy'); perform t.ok(exists(select 1 from game.traces where match_id=m and source='decoy'),'Decoy activates remotely');
  -- killer objective
  c0 := (select coins from game.profiles where id=k); select id into kob from game.objectives where match_id=m and team='killer' limit 1; e := (public.match_state(m)->'progress'->>'done')::int;
  perform t.complete(m,kob,k); perform t.ok((select coins from game.profiles where id=k)=c0+50,'killer objective pays 50'); perform t.be(s); perform t.ok((public.match_state(m)->'progress'->>'done')::int=e,'and leaves survivor progress alone');
  perform t.fails(format('select public.start_objective(%L,%L)',m,kob),'BAD_TARGET','survivors cannot touch killer objectives');
end $$;

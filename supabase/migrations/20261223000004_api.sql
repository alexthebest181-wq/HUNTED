-- The complete public API. Every function identifies the caller with auth.uid().

-- ---------- accounts ----------
create function game.on_signup() returns trigger language plpgsql security definer set search_path='' as $$
declare n text := new.raw_user_meta_data->>'username';
begin
  if n is null or n !~ '^[A-Za-z0-9_]{3,16}$' then raise exception 'BAD_USERNAME'; end if;
  if exists(select 1 from game.profiles where lower(username)=lower(n)) then raise exception 'USERNAME_TAKEN'; end if;
  insert into game.profiles(id,username) values(new.id,n);
  insert into game.stats(user_id) values(new.id);
  return new;
end $$;
create trigger hunted_signup after insert on auth.users for each row execute function game.on_signup();

create function public.username_available(name text) returns boolean language sql stable security definer set search_path='' as $$
  select name ~ '^[A-Za-z0-9_]{3,16}$' and not exists(select 1 from game.profiles where lower(username)=lower(name)) $$;

create function public.my_profile() returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('id',p.id,'username',p.username,'avatar',p.avatar_path,'coins',p.coins,'level',game.level_info(p.total_xp),
    'frame',p.frame,'title',p.title,'badge',p.badge,'safety_accepted',p.safety_accepted_at is not null,
    'stats',to_jsonb(s)-'user_id',
    'roles',coalesce((select jsonb_agg(x) from (select r.name,q.team,count(*) as played,count(*) filter(where m.winner=q.team) as won
      from game.players q join game.matches m on m.id=q.match_id and m.phase='ended' join game.roles r on r.id=q.role where q.user_id=p.id group by 1,2 order by 3 desc) x),'[]'),
    'achievements',(select jsonb_agg(jsonb_build_object('id',a.id,'name',a.name,'description',a.description,'at',ua.at) order by a.sort)
      from game.achievements a left join game.user_achievements ua on ua.achievement_id=a.id and ua.user_id=p.id),
    'cosmetics',(select jsonb_agg(jsonb_build_object('id',c.id,'kind',c.kind,'name',c.name,'price',c.price,'level',c.level_required,'color',c.color,
      'owned',uc.user_id is not null,'equipped',c.id in (coalesce(p.frame,''),coalesce(p.title,''),coalesce(p.badge,''))) order by c.kind,c.level_required,c.price,c.id)
      from game.cosmetics c left join game.user_cosmetics uc on uc.cosmetic_id=c.id and uc.user_id=p.id),
    'history',coalesce((select jsonb_agg(x) from (select m.id,m.ended_at,m.winner,q.team,r.name as role,q.status,q.objectives,q.tags,q.coins_earned as coins,q.xp_earned as xp
      from game.players q join game.matches m on m.id=q.match_id and m.phase='ended' join game.roles r on r.id=q.role where q.user_id=p.id order by m.ended_at desc limit 20) x),'[]'),
    'active_match',(select q.match_id from game.players q join game.matches m on m.id=q.match_id where q.user_id=p.id and m.phase<>'ended' limit 1),
    'party',(select party_id from game.party_members where user_id=p.id))
  from game.profiles p join game.stats s on s.user_id=p.id where p.id=game.uid() $$;

create function public.set_username(name text) returns void language plpgsql security definer set search_path='' as $$
begin
  perform game.limit_rate(game.uid(),'username',5,3600);
  if name !~ '^[A-Za-z0-9_]{3,16}$' then raise exception 'BAD_USERNAME'; end if;
  update game.profiles set username=name where id=game.uid();
exception when unique_violation then raise exception 'USERNAME_TAKEN'; end $$;

create function public.set_avatar(path text) returns void language plpgsql security definer set search_path='' as $$
begin
  if path !~ ('^'||game.uid()||'/[A-Za-z0-9_-]+\.jpg$') then raise exception 'BAD_PATH'; end if;
  update game.profiles set avatar_path=path where id=game.uid();
end $$;

create function public.accept_safety() returns void language sql security definer set search_path='' as $$
  update game.profiles set safety_accepted_at=clock_timestamp() where id=game.uid() $$;

create function public.buy_cosmetic(cosmetic text) returns void language plpgsql security definer set search_path='' as $$
declare c game.cosmetics; u uuid := game.uid();
begin
  select * into c from game.cosmetics where id=cosmetic;
  if c.price is null then raise exception 'NOT_FOR_SALE'; end if;
  insert into game.user_cosmetics(user_id,cosmetic_id) values(u,c.id) on conflict do nothing;
  if not found then raise exception 'ALREADY_OWNED'; end if;
  perform game.give_coins(u,-c.price,'cosmetic',null,'cosmetic:'||c.id||':'||u);
end $$;

create function public.equip_cosmetic(cosmetic text) returns void language plpgsql security definer set search_path='' as $$
declare c game.cosmetics; u uuid := game.uid();
begin
  select x.* into c from game.cosmetics x join game.user_cosmetics uc on uc.cosmetic_id=x.id and uc.user_id=u where x.id=cosmetic;
  if c.id is null then raise exception 'NOT_OWNED'; end if;
  update game.profiles set frame=case when c.kind='frame' then nullif(c.id,frame) else frame end,
    title=case when c.kind='title' then nullif(c.id,title) else title end, badge=case when c.kind='badge' then nullif(c.id,badge) else badge end where id=u;
end $$;

create function public.delete_account() returns void language plpgsql security definer set search_path='' as $$
declare u uuid := game.uid();
begin
  if exists(select 1 from game.players p join game.matches m on m.id=p.match_id where p.user_id=u and m.phase<>'ended') then raise exception 'IN_MATCH'; end if;
  delete from auth.users where id=u;
end $$;

-- ---------- parties ----------
create function game.my_party(host_only boolean) returns game.parties language plpgsql as $$
declare p game.parties;
begin
  select x.* into p from game.parties x join game.party_members m on m.party_id=x.id where m.user_id=game.uid() for update of x;
  if p.id is null then raise exception 'NO_PARTY'; end if;
  if host_only and p.host_id<>game.uid() then raise exception 'HOST_ONLY'; end if;
  if p.match_id is not null then raise exception 'MATCH_RUNNING'; end if;
  return p;
end $$;

create function public.create_party() returns uuid language plpgsql security definer set search_path='' as $$
declare c text; p uuid; u uuid := game.uid(); abc text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
begin
  perform game.limit_rate(u,'create_party',10,300);
  if exists(select 1 from game.party_members where user_id=u) then raise exception 'ALREADY_IN_PARTY'; end if;
  loop
    select string_agg(substr(abc,1+floor(random()*31)::int,1),'') into c from generate_series(1,6);
    exit when not exists(select 1 from game.parties where code=c);
  end loop;
  insert into game.parties(code,host_id) values(c,u) returning id into p;
  insert into game.party_members(party_id,user_id,ready) values(p,u,true); perform game.ppulse(p);
  return p;
end $$;

create function public.join_party(party_code text) returns uuid language plpgsql security definer set search_path='' as $$
declare p game.parties; u uuid := game.uid();
begin
  perform game.limit_rate(u,'join',15,60);
  select * into p from game.parties where code=upper(trim(party_code)) for update;
  if p.id is null then raise exception 'BAD_CODE'; end if;
  if exists(select 1 from game.party_members where party_id=p.id and user_id=u) then return p.id; end if;
  if exists(select 1 from game.party_members where user_id=u) then raise exception 'ALREADY_IN_PARTY'; end if;
  if exists(select 1 from game.party_kicks where party_id=p.id and user_id=u) then raise exception 'REMOVED_FROM_PARTY'; end if;
  if p.match_id is not null then raise exception 'MATCH_RUNNING'; end if;
  if (select count(*) from game.party_members where party_id=p.id)>=game.cfg('max_players') then raise exception 'PARTY_FULL'; end if;
  insert into game.party_members(party_id,user_id) values(p.id,u); perform game.ppulse(p.id);
  return p.id;
end $$;

create function public.leave_party() returns void language plpgsql security definer set search_path='' as $$
declare p game.parties := game.my_party(false); u uuid := game.uid(); nh uuid;
begin
  delete from game.party_members where user_id=u;
  select user_id into nh from game.party_members where party_id=p.id order by joined_at limit 1;
  if nh is null then delete from game.parties where id=p.id; return; end if;
  if p.host_id=u then update game.parties set host_id=nh where id=p.id; update game.party_members set ready=true where user_id=nh; end if;
  perform game.ppulse(p.id);
end $$;

create function public.set_ready(is_ready boolean) returns void language plpgsql security definer set search_path='' as $$
declare p game.parties := game.my_party(false);
begin update game.party_members set ready=is_ready where user_id=game.uid(); perform game.ppulse(p.id); end $$;

create function public.kick_player(target uuid) returns void language plpgsql security definer set search_path='' as $$
declare p game.parties := game.my_party(true);
begin
  if target=game.uid() then raise exception 'BAD_TARGET'; end if;
  delete from game.party_members where party_id=p.id and user_id=target;
  if not found then raise exception 'BAD_TARGET'; end if;
  insert into game.party_kicks(party_id,user_id) values(p.id,target) on conflict do nothing; perform game.ppulse(p.id);
end $$;

create function public.set_area(new_lat float8, new_lng float8, new_radius int) returns void language plpgsql security definer set search_path='' as $$
declare p game.parties := game.my_party(true);
begin
  if new_lat not between -85 and 85 or new_lng not between -180 and 180 or new_radius not between game.cfg('radius_min') and game.cfg('radius_max') then raise exception 'BAD_AREA'; end if;
  update game.parties set lat=new_lat,lng=new_lng,radius=new_radius where id=p.id;
  delete from game.safe_points where party_id=p.id and game.dist(lat,lng,new_lat,new_lng)>new_radius*0.95;
  if p.lat is distinct from new_lat or p.lng is distinct from new_lng or p.radius<>new_radius then delete from game.safe_points where party_id=p.id and source='map'; end if;
  perform game.ppulse(p.id);
end $$;

create function game.points_needed() returns int language sql stable as $$
  select (game.cfg('normal_objectives')+game.cfg('hard_objectives')+game.cfg('killer_objectives')+1)::int $$;

-- Host confirms a spot in person or on the map.
create function public.add_safe_point(at_lat float8, at_lng float8) returns void language plpgsql security definer set search_path='' as $$
declare p game.parties := game.my_party(true);
begin
  if p.lat is null or game.dist(p.lat,p.lng,at_lat,at_lng)>p.radius*0.95 then raise exception 'BAD_AREA'; end if;
  if (select count(*) from game.safe_points where party_id=p.id)>=120 then raise exception 'TOO_MANY_POINTS'; end if;
  if exists(select 1 from game.safe_points where party_id=p.id and enabled and game.dist(lat,lng,at_lat,at_lng)<6) then raise exception 'TOO_CLOSE'; end if;
  insert into game.safe_points(party_id,lat,lng,source) values(p.id,at_lat,at_lng,'host'); perform game.ppulse(p.id);
end $$;
create function public.toggle_safe_point(point bigint) returns void language plpgsql security definer set search_path='' as $$
declare p game.parties := game.my_party(true);
begin update game.safe_points set enabled=not enabled where id=point and party_id=p.id; perform game.ppulse(p.id); end $$;

-- Called only by the safe-points Edge Function with the service role.
create function public.service_store_points(host uuid, pts jsonb) returns int language plpgsql security definer set search_path='' as $$
declare p game.parties; n int := 0; x jsonb;
begin
  select * into p from game.parties where host_id=host and match_id is null for update;
  if p.id is null then raise exception 'HOST_ONLY'; end if;
  delete from game.safe_points where party_id=p.id and source='map';
  for x in select * from jsonb_array_elements(pts) loop
    exit when n>=60;
    if game.dist(p.lat,p.lng,(x->>0)::float8,(x->>1)::float8)<=p.radius*0.92 and not exists(select 1 from game.safe_points where party_id=p.id and game.dist(lat,lng,(x->>0)::float8,(x->>1)::float8)<greatest(7,p.radius*0.08)) then
      insert into game.safe_points(party_id,lat,lng,source) values(p.id,(x->>0)::float8,(x->>1)::float8,'map'); n:=n+1;
    end if;
  end loop;
  perform game.ppulse(p.id); return n;
end $$;
create function public.service_party_area(host uuid) returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('lat',lat,'lng',lng,'radius',radius) from game.parties where host_id=host and match_id is null and lat is not null $$;

create function public.party_state() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid := game.uid(); p game.parties; k uuid;
begin
  select x.* into p from game.parties x join game.party_members m on m.party_id=x.id where m.user_id=u;
  if p.id is null then
    update game.party_kicks set seen=true where user_id=u and not seen returning party_id into k;
    return jsonb_build_object('party',null,'removed',k is not null);
  end if;
  return jsonb_build_object('party',p.id,'code',p.code,'host',p.host_id,'is_host',p.host_id=u,'match',p.match_id,'lat',p.lat,'lng',p.lng,'radius',p.radius,
    'min',game.cfg('min_players'),'max',game.cfg('max_players'),'points_needed',game.points_needed(),
    'points_ready',(select count(*) from game.safe_points where party_id=p.id and enabled),
    -- The host previews every candidate; the server later picks from them at random.
    'points',case when p.host_id=u then coalesce((select jsonb_agg(jsonb_build_object('id',id,'lat',lat,'lng',lng,'on',enabled)) from game.safe_points where party_id=p.id),'[]') else '[]' end,
    'members',(select jsonb_agg(jsonb_build_object('id',f.id,'username',f.username,'avatar',f.avatar_path,'ready',m.ready,'host',f.id=p.host_id,
      'level',game.level_info(f.total_xp)->'level','frame',(select color from game.cosmetics where id=f.frame),'title',(select name from game.cosmetics where id=f.title)) order by m.joined_at)
      from game.party_members m join game.profiles f on f.id=m.user_id where m.party_id=p.id));
end $$;

create function public.start_match() returns uuid language plpgsql security definer set search_path='' as $$
declare p game.parties := game.my_party(true); n int; k int; m uuid; t timestamptz := clock_timestamp(); ids uuid[]; pts jsonb; i int; tm text; ro text[]; so text[]; nk int; kinds text[]; kd text; hrd boolean;
begin
  select array_agg(user_id order by gen_random_uuid()) into ids from game.party_members where party_id=p.id; n := array_length(ids,1);
  if n<game.cfg('min_players') then raise exception 'NEED_4_PLAYERS'; end if;
  if n>game.cfg('max_players') then raise exception 'PARTY_FULL'; end if;
  if exists(select 1 from game.party_members where party_id=p.id and not ready) then raise exception 'NOT_READY'; end if;
  if exists(select 1 from game.party_members x join game.profiles f on f.id=x.user_id where x.party_id=p.id and f.safety_accepted_at is null) then raise exception 'SAFETY_NOT_ACCEPTED'; end if;
  if p.lat is null then raise exception 'NO_AREA'; end if;
  select jsonb_agg(jsonb_build_array(lat,lng) order by gen_random_uuid()) into pts from game.safe_points where party_id=p.id and enabled;
  if coalesce(jsonb_array_length(pts),0)<game.points_needed() then raise exception 'NEED_SAFE_POINTS'; end if;
  select (x->>1)::int into nk from jsonb_array_elements((select value from game.config where key='killer_counts')) x where n<=(x->>0)::int order by (x->>0)::int limit 1;
  insert into game.matches(party_id,host_id,lat,lng,radius,started_at,hunt_at,ends_at,need_total,need_hard,points)
    values(p.id,p.host_id,p.lat,p.lng,p.radius,t,t+make_interval(secs=>game.cfg('prep_seconds')::int),
      t+make_interval(secs=>(game.cfg('prep_seconds')+game.cfg('hunt_seconds'))::int),game.cfg('need_total')::int,game.cfg('need_hard')::int,pts) returning id into m;
  select array_agg(id order by gen_random_uuid()) into ro from game.roles where team='killer' and enabled and id<>'killer';
  select array_agg(id order by gen_random_uuid()) into so from game.roles where team='survivor' and enabled and id<>'survivor';
  for i in 1..n loop
    tm := case when i<=nk then 'killer' else 'survivor' end;
    insert into game.players(match_id,user_id,team,role,last_seen,level_before) select m,ids[i],tm,
      case when i<=nk then coalesce(ro[i],'killer') else coalesce(so[i-nk],'survivor') end,t,(game.level_info(total_xp)->>'level')::int from game.profiles where id=ids[i];
  end loop;
  k := 0;
  for tm,hrd,n in values('survivor',false,game.cfg('normal_objectives')::int),('survivor',true,game.cfg('hard_objectives')::int),('killer',false,game.cfg('killer_objectives')::int) loop
    kinds := case when hrd then array['circuit_adv','memory_master','override','gears'] else array['circuit','memory','container','tiles','signal'] end;
    select array_agg(x order by gen_random_uuid()) into kinds from unnest(kinds) x;
    for i in 1..n loop
      kd := kinds[1+(i-1)%array_length(kinds,1)];
      insert into game.objectives(match_id,team,kind,hard,lat,lng,reward,xp) values(m,tm,kd,hrd,(pts->k->>0)::float8,(pts->k->>1)::float8,
        game.cfg(case when tm='killer' then 'killer_coins' when hrd then 'hard_coins' else 'normal_coins' end)::int,
        game.cfg(case when tm='killer' then 'xp_killer_objective' when hrd then 'xp_hard' else 'xp_normal' end)::int);
      k := k+1;
    end loop;
  end loop;
  update game.parties set match_id=m where id=p.id;
  perform game.event(m,null,null,'match_started'); perform game.ppulse(p.id);
  return m;
end $$;

-- ---------- live match ----------
create function public.match_state(m uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare u uuid := game.uid(); p game.players; mt game.matches; t timestamptz := clock_timestamp(); pos game.positions; r game.roles; out jsonb; near float8; lv int := 0; surv boolean; L jsonb;
begin
  select * into p from game.players where match_id=m and user_id=u; if p.user_id is null then raise exception 'NO_MATCH'; end if;
  select * into mt from game.matches where id=m; select * into r from game.roles where id=p.role; surv := p.team='survivor';
  out := jsonb_build_object('id',m,'now',t,'phase',mt.phase,'hunt_at',mt.hunt_at,'ends_at',mt.ends_at,'lat',mt.lat,'lng',mt.lng,'radius',mt.radius,'team',p.team,'status',p.status,
    'role',jsonb_build_object('id',r.id,'name',r.name,'description',r.description,'ability',r.ability,'ready_at',p.ability_ready_at));
  -- Eliminated and escaped players learn nothing further.
  if p.status<>'alive' or mt.phase='ended' then return out; end if;
  select * into pos from game.fresh_pos(m,u);
  if surv and mt.phase='hunt' and pos.user_id is not null then
    select min(game.dist(pos.lat,pos.lng,q.lat,q.lng)) into near from game.players k join lateral game.fresh_pos(m,k.user_id) q on q.user_id is not null
      where k.match_id=m and k.team='killer' and k.status='alive' and (k.phantom_until is null or k.phantom_until<t);
    L := (select value from game.config where key='proximity_levels');
    lv := (near<=(L->>0)::float8)::int+(near<=(L->>1)::float8)::int+(near<=(L->>2)::float8)::int;
  end if;
  out := out || jsonb_build_object('coins',(select coins from game.profiles where id=u),'gps_ok',pos.user_id is not null,'proximity',coalesce(lv,0),
    'restricted',p.restricted,'outside_left',case when p.outside_since is not null then greatest(0,ceil(game.cfg('boundary_grace')-extract(epoch from t-p.outside_since))) end,
    'moved_early',p.team='killer' and mt.phase='prep' and coalesce((select samples>=3 and game.dist(lat,lng,anchor_lat,anchor_lng)>25 from game.positions where match_id=m and user_id=u),false),
    'role_revealed',p.role_revealed,'send_moving',game.cfg('send_interval_moving'),'send_still',game.cfg('send_interval_still'),
    'progress',(select jsonb_build_object('done',count(*) filter(where done_at is not null),'need',mt.need_total,'hard_done',count(*) filter(where hard and done_at is not null),'need_hard',mt.need_hard,'extraction',mt.extraction_at is not null)
      from game.objectives where match_id=m and team='survivor'),
    'objectives',case when mt.phase='hunt' then coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'lat',o.lat,'lng',o.lng,'hard',o.hard,'done',o.done_at is not null,
        'kind',case when p.role='strategist' or not surv then o.kind end,'sabotaged_until',case when o.sabotaged_until>t then o.sabotaged_until end,'shielded',coalesce(o.shielded_until>t,false),'in_range',game.in_range(m,u,o)))
      from game.objectives o where o.match_id=m and o.team=p.team),'[]') else '[]' end,
    'session',(select jsonb_build_object('objective',s.objective_id,'kind',o.kind,'puzzle',s.puzzle,'solved',s.solved,'active',s.active,'required',s.required) from game.sessions s join game.objectives o on o.id=s.objective_id where s.match_id=m and s.user_id=u and s.last_ok>t-interval '10 minutes' order by s.last_ok desc limit 1),
    'team_list',(select jsonb_agg(jsonb_build_object('name',f.username,'avatar',f.avatar_path,'status',case when q.disconnected then 'disconnected' else 'active' end,'role',case when q.role_revealed or q.user_id=u then (select name from game.roles where id=q.role) end,'me',q.user_id=u))
      from game.players q join game.profiles f on f.id=q.user_id where q.match_id=m and q.team=p.team and q.status='alive'),
    'teammates',case when pos.user_id is null then '[]' else coalesce((select jsonb_agg(jsonb_build_object('name',f.username,'lat',q.lat,'lng',q.lng,'range',case when game.dist(pos.lat,pos.lng,q.lat,q.lng)<=10 then 'Close' else 'Nearby' end))
      from game.players k join lateral game.fresh_pos(m,k.user_id) q on q.user_id is not null join game.profiles f on f.id=k.user_id
      where k.match_id=m and k.team=p.team and k.user_id<>u and k.status='alive' and game.dist(pos.lat,pos.lng,q.lat,q.lng)<=game.cfg('teammate_radius')),'[]') end,
    'disrupted_until',case when surv and mt.disrupted_until>t then mt.disrupted_until end,
    'events',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'kind',e.kind,'data',e.data) order by e.id) from (select * from game.events where match_id=m and (team is null or team=p.team) and (user_id is null or user_id=u) order by id desc limit 12) e),'[]'));
  if surv then
    out := out || jsonb_build_object('ble_token',p.ble_token,'cloak_until',case when p.cloak_until>t then p.cloak_until end,'accel',p.accel,'contract',p.contract,
      'extraction',case when mt.extraction_at is not null then jsonb_build_object('lat',mt.ex_lat,'lng',mt.ex_lng,'radius',game.cfg('extraction_radius'),'holding',p.extract_since is not null) end,
      'shop',(select jsonb_agg(jsonb_build_object('id',i.id,'name',i.name,'description',i.description,'price',i.price,'bought',mi.item_id is not null,'used',mi.used_at is not null,'data',coalesce(mi.data,'{}')-'lat'-'lng') order by i.sort)
        from game.items i left join game.match_items mi on mi.item_id=i.id and mi.match_id=m and mi.user_id=u where i.enabled));
  else
    out := out || jsonb_build_object('sabotage_ready_at',p.sabotage_ready_at,'phantom_until',case when p.phantom_until>t then p.phantom_until end,
      'traces',case when mt.phase='hunt' then coalesce((select jsonb_agg(jsonb_build_object('id',x.id,'lat',x.lat,'lng',x.lng,'radius',x.radius)) from game.traces x where x.match_id=m and x.visible_at<=t and x.expires_at>t),'[]') else '[]' end,
      'photos',case when mt.phase='hunt' then coalesce((select jsonb_agg(jsonb_build_object('path',path,'lat',lat,'lng',lng,'minutes_ago',ceil(extract(epoch from t-taken_at)/60))) from game.photos where match_id=m),'[]') else '[]' end);
  end if;
  return out;
end $$;

create function public.heartbeat(m uuid, at_lat float8 default null, at_lng float8 default null, accuracy real default null, age_ms int default 0, mocked boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid := game.uid(); p game.players; mt game.matches; pos game.positions; t timestamptz := clock_timestamp(); ft timestamptz; d float8; k float8; outside boolean; s game.sessions; o game.objectives; gap float8; inzone boolean;
begin
  if not exists(select 1 from game.players where match_id=m and user_id=u) then raise exception 'NO_MATCH'; end if;
  mt := game.advance(m); select * into p from game.players where match_id=m and user_id=u;
  if mt.phase='ended' or p.status<>'alive' then return public.match_state(m); end if;
  update game.players set last_seen=t,disconnected=false where match_id=m and user_id=u;
  select * into pos from game.positions where match_id=m and user_id=u; ft := t-make_interval(secs=>greatest(age_ms,0)/1000.0);
  if at_lat between -90 and 90 and at_lng between -180 and 180 and accuracy between 0 and game.cfg('fix_max_acc') and ft>t-make_interval(secs=>game.cfg('fix_max_age')::int) and (pos.user_id is null or ft>pos.fix_at) then
    if mocked then insert into game.suspicions(match_id,user_id,kind) values(m,u,'mock_location'); end if;
    if pos.user_id is null then
      insert into game.positions(match_id,user_id,lat,lng,acc,fix_at,anchor_lat,anchor_lng,crumb_at) values(m,u,at_lat,at_lng,accuracy,ft,at_lat,at_lng,t) returning * into pos;
    else
      d := game.dist(pos.lat,pos.lng,at_lat,at_lng); gap := extract(epoch from ft-pos.fix_at);
      if d > game.cfg('max_speed')*gap+pos.acc+accuracy+5 and pos.rejects<2 then
        -- Impossible jump: hold the old fix and wait for confirmation.
        update game.positions set rejects=rejects+1,suspicious=suspicious+1,samples=0 where match_id=m and user_id=u returning * into pos;
        if pos.suspicious%5=0 then insert into game.suspicions(match_id,user_id,kind,data) values(m,u,'jumps',jsonb_build_object('count',pos.suspicious)); end if;
      else
        k := case when d<accuracy then 0.5 else 1 end;
        update game.positions set lat=lat+(at_lat-lat)*k,lng=lng+(at_lng-lng)*k,acc=accuracy,fix_at=ft,rejects=0,
          samples=case when gap>game.cfg('fix_max_age') or pos.rejects>=2 then 1 else samples+1 end where match_id=m and user_id=u returning * into pos;
      end if;
    end if;
    if pos.rejects=0 then
      if mt.phase='hunt' and p.team='survivor' and (pos.crumb_at is null or pos.crumb_at<t-interval '45 seconds') then
        if p.cloak_until is null or p.cloak_until<t then insert into game.crumbs(match_id,user_id,lat,lng,at) values(m,u,pos.lat,pos.lng,t); end if;
        update game.positions set crumb_at=t where match_id=m and user_id=u;
      end if;
      outside := game.dist(mt.lat,mt.lng,pos.lat,pos.lng) > mt.radius + case when p.outside_since is null then least(pos.acc,20) else 0 end;
      if outside then
        update game.players set inside_hits=0,outside_hits=outside_hits+1,outside_since=case when outside_since is null and outside_hits+1>=game.cfg('boundary_hits') then t else outside_since end where match_id=m and user_id=u returning * into p;
      else
        update game.players set outside_hits=0,inside_hits=inside_hits+1,outside_since=case when inside_hits+1>=2 then null else outside_since end,restricted=case when inside_hits+1>=2 then false else restricted end where match_id=m and user_id=u returning * into p;
      end if;
    end if;
  end if;
  if p.outside_since is not null and not p.restricted and p.outside_since<t-make_interval(secs=>game.cfg('boundary_grace')::int) then
    update game.players set restricted=true,extract_since=null where match_id=m and user_id=u returning * into p;
    perform game.event(m,null,mt.host_id,'player_outside',jsonb_build_object('name',(select username from game.profiles where id=u)));
  end if;
  if mt.phase='hunt' and not p.restricted then
    -- Objective time only runs while in range, unsabotaged and connected.
    for s in select * from game.sessions where match_id=m and user_id=u loop
      select * into o from game.objectives where id=s.objective_id;
      if game.in_range(m,u,o) and (o.sabotaged_until is null or o.sabotaged_until<t) then
        gap := extract(epoch from t-s.last_ok);
        update game.sessions set active=active+case when gap<=8 then gap else 0 end,last_ok=t where objective_id=o.id and user_id=u;
        perform game.try_complete(o,u);
      end if;
    end loop;
    select * into mt from game.matches where id=m;
    if p.team='survivor' and mt.extraction_at is not null then
      select * into pos from game.fresh_pos(m,u);
      inzone := pos.user_id is not null and pos.samples>=2 and game.dist(pos.lat,pos.lng,mt.ex_lat,mt.ex_lng)<=game.cfg('extraction_radius');
      if not inzone then update game.players set extract_since=null,extract_last=null where match_id=m and user_id=u;
      elsif p.extract_since is null or p.extract_last<t-interval '8 seconds' then update game.players set extract_since=t,extract_last=t where match_id=m and user_id=u;
      elsif p.extract_since<=t-make_interval(secs=>game.cfg('extraction_seconds')::int) then
        update game.players set status='escaped',out_at=t where match_id=m and user_id=u;
        perform game.give_xp(u,game.cfg('xp_escape')::int,'escape',m,m||':escape:'||u);
        perform game.event(m,'survivor',null,'escaped',jsonb_build_object('name',(select username from game.profiles where id=u)));
        perform game.advance(m);
      else update game.players set extract_last=t where match_id=m and user_id=u; end if;
    end if;
  end if;
  return public.match_state(m);
end $$;

create function public.start_objective(m uuid, objective uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,null,'hunt'); o game.objectives; z record; req numeric; s game.sessions;
begin
  select * into o from game.objectives where id=objective and match_id=m and team=p.team;
  if o.id is null then raise exception 'BAD_TARGET'; end if;
  if o.done_at is not null then raise exception 'ALREADY_DONE'; end if;
  if o.sabotaged_until>clock_timestamp() then raise exception 'SABOTAGED'; end if;
  if not game.in_range(m,p.user_id,o) then raise exception 'TOO_FAR'; end if;
  select * into s from game.sessions where objective_id=o.id and user_id=p.user_id;
  if s.objective_id is null then
    -- One objective at a time; leaving for another gives back its modifiers.
    update game.players q set accel=q.accel or x.accel,contract=q.contract or x.contract from game.sessions x where x.match_id=m and x.user_id=p.user_id and q.match_id=m and q.user_id=p.user_id returning q.* into z;
    if z.user_id is not null then p.accel := z.accel; p.contract := z.contract; end if;
    delete from game.sessions where match_id=m and user_id=p.user_id;
    select * into z from game.make_puzzle(o.kind);
    req := game.cfg(case when o.hard then 'hard_seconds' else 'normal_seconds' end)
      * case when (p.role='engineer' and o.kind in ('circuit','circuit_adv','gears')) or (p.role='locksmith' and o.kind in ('container','override')) then game.cfg('role_speed') else 1 end
      * case when p.accel then game.cfg('accelerator_speed') else 1 end;
    insert into game.sessions(objective_id,user_id,match_id,puzzle,secret,required,last_ok,accel,contract) values(o.id,p.user_id,m,z.puzzle,z.secret,req,clock_timestamp(),p.accel,p.contract) returning * into s;
    update game.players set accel=false,contract=false where match_id=m and user_id=p.user_id;
  end if;
  return jsonb_build_object('objective',o.id,'kind',o.kind,'puzzle',s.puzzle,'solved',s.solved,'active',s.active,'required',s.required);
end $$;

create function public.submit_objective(m uuid, objective uuid, answer jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,null,'hunt'); o game.objectives; s game.sessions; r jsonb;
begin
  perform game.limit_rate(p.user_id,'submit',12,10);
  select * into o from game.objectives where id=objective and match_id=m; select * into s from game.sessions where objective_id=objective and user_id=p.user_id;
  if o.done_at is not null then raise exception 'ALREADY_DONE'; end if;
  if s.objective_id is null then raise exception 'NO_SESSION'; end if;
  if o.sabotaged_until>clock_timestamp() then raise exception 'SABOTAGED'; end if;
  if not game.in_range(m,p.user_id,o) then raise exception 'TOO_FAR'; end if;
  if not s.solved then
    r := game.check_puzzle(o.kind,s.puzzle,s.secret,answer);
    update game.sessions set attempts=attempts+1,solved=(r->>'ok')::boolean where objective_id=o.id and user_id=p.user_id;
  else r := '{"ok":true}'; end if;
  return r || jsonb_build_object('done',game.try_complete(o,p.user_id),'active',s.active,'required',s.required);
end $$;

create function public.sabotage(m uuid) returns void language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,'killer','hunt'); o uuid; t timestamptz := clock_timestamp();
begin
  if p.sabotage_ready_at>t then raise exception 'COOLDOWN'; end if;
  -- The server picks the target, so the Killer never learns where it is.
  select id into o from game.objectives where match_id=m and team='survivor' and done_at is null and (sabotage_ready_at is null or sabotage_ready_at<t) and (shielded_until is null or shielded_until<t) order by random() limit 1;
  if o is null then raise exception 'NOTHING_TO_SABOTAGE'; end if;
  update game.objectives set sabotaged_until=t+make_interval(secs=>game.cfg('sabotage_seconds')::int),sabotage_ready_at=t+make_interval(secs=>(game.cfg('sabotage_seconds')+game.cfg('sabotage_objective_cooldown'))::int) where id=o;
  update game.players set sabotage_ready_at=t+make_interval(secs=>game.cfg('sabotage_killer_cooldown')::int) where match_id=m and user_id=p.user_id;
  perform game.event(m,'survivor',null,'sabotaged',jsonb_build_object('objective',o)); perform game.event(m,'killer',null,'sabotage_done');
end $$;

create function public.tag(m uuid, seen jsonb default '[]') returns jsonb language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,'killer','hunt'); me game.positions; v record; t timestamptz := clock_timestamp(); allow float8; hit record; best float8 := 1e9; ble boolean;
begin
  if p.tag_ready_at>t then return '{"ok":false,"reason":"COOLDOWN"}'; end if;
  update game.players set tag_ready_at=t+make_interval(secs=>game.cfg('tag_cooldown')::int) where match_id=m and user_id=p.user_id;
  select * into me from game.fresh_pos(m,p.user_id);
  if me.user_id is null or me.samples<2 then return '{"ok":false,"reason":"WEAK_GPS"}'; end if;
  if jsonb_typeof(seen)<>'array' or jsonb_array_length(seen)>40 then seen := '[]'; end if;
  for v in select k.*,q.lat,q.lng,q.acc,q.samples from game.players k join lateral game.fresh_pos(m,k.user_id) q on q.user_id is not null where k.match_id=m and k.team='survivor' and k.status='alive' and q.samples>=2 loop
    ble := exists(select 1 from jsonb_array_elements(seen) x where lower(x->>'token')=v.ble_token::text and (x->>'rssi')::numeric between game.cfg('tag_ble_rssi') and 0);
    allow := case when ble then game.cfg('tag_ble_distance') else game.cfg('tag_distance')+least((me.acc+v.acc)*0.3,game.cfg('tag_gps_allowance_max')) end;
    if game.dist(me.lat,me.lng,v.lat,v.lng)<=allow and game.dist(me.lat,me.lng,v.lat,v.lng)<best then best := game.dist(me.lat,me.lng,v.lat,v.lng); hit := v; end if;
  end loop;
  if best=1e9 then return '{"ok":false,"reason":"NO_ONE_CLOSE"}'; end if;
  update game.match_items set used_at=t where match_id=m and user_id=hit.user_id and item_id='last_chance' and used_at is null;
  if found then
    update game.players set last_chance_used=true where match_id=m and user_id=hit.user_id;
    perform game.event(m,null,hit.user_id,'last_chance'); perform game.event(m,null,p.user_id,'tag_blocked');
    return '{"ok":false,"reason":"BLOCKED"}';
  end if;
  update game.players set status='eliminated',out_at=t,extract_since=null where match_id=m and user_id=hit.user_id and status='alive';
  if not found then return '{"ok":false,"reason":"NO_ONE_CLOSE"}'; end if;
  delete from game.positions where match_id=m and user_id=hit.user_id;
  update game.players set tags=tags+1 where match_id=m and user_id=p.user_id; update game.stats set tags=tags+1 where user_id=p.user_id;
  perform game.give_xp(p.user_id,game.cfg('xp_tag')::int,'tag',m,m||':tag:'||hit.user_id);
  perform game.event(m,null,hit.user_id,'eliminated'); perform game.event(m,null,null,'someone_eliminated'); perform game.advance(m);
  return jsonb_build_object('ok',true,'name',(select username from game.profiles where id=hit.user_id));
end $$;

create function public.buy_item(m uuid, item text) returns void language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,'survivor','hunt'); i game.items;
begin
  select * into i from game.items where id=item and enabled; if i.id is null then raise exception 'BAD_ITEM'; end if;
  insert into game.match_items(match_id,user_id,item_id) values(m,p.user_id,i.id) on conflict do nothing;
  if not found then raise exception 'ALREADY_BOUGHT'; end if;
  perform game.give_coins(p.user_id,-i.price,'item:'||i.id,m,'item:'||m||':'||i.id||':'||p.user_id); perform game.pulse(m);
end $$;

create function public.use_item(m uuid, item text, target uuid default null, message text default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,'survivor','hunt'); x game.match_items; o game.objectives; pos game.positions; mt game.matches; t timestamptz := clock_timestamp(); pt jsonb; s record; r int;
begin
  select * into x from game.match_items where match_id=m and user_id=p.user_id and item_id=item;
  if x.item_id is null then raise exception 'NOT_OWNED'; end if; if x.used_at is not null then raise exception 'ALREADY_USED'; end if;
  select * into mt from game.matches where id=m; select * into pos from game.fresh_pos(m,p.user_id);
  if target is not null then select * into o from game.objectives where id=target and match_id=m and team='survivor' and done_at is null; end if;
  if item in ('override','route_planner','relocator') and o.id is null then raise exception 'PICK_OBJECTIVE'; end if;
  case item
  when 'cloak' then update game.players set cloak_until=t+make_interval(secs=>game.cfg('cloak_seconds')::int) where match_id=m and user_id=p.user_id;
  when 'decoy' then
    if x.data='{}' then
      if pos.user_id is null then raise exception 'WEAK_GPS'; end if;
      update game.match_items set data=jsonb_build_object('lat',pos.lat,'lng',pos.lng,'until',t+make_interval(secs=>game.cfg('decoy_seconds')::int)) where match_id=m and user_id=p.user_id and item_id=item;
      perform game.pulse(m); return '{"placed":true}';
    end if;
    if (x.data->>'until')::timestamptz>t then
      r := greatest(25,mt.radius*0.3)::int; s := game.shift((x.data->>'lat')::float8,(x.data->>'lng')::float8,r*0.8);
      insert into game.traces(match_id,lat,lng,radius,visible_at,expires_at,source) values(m,s.olat,s.olng,r,t,t+make_interval(secs=>game.cfg('trace_life')::int),'decoy'); perform game.pulse(m);
    else update game.match_items set used_at=t where match_id=m and user_id=p.user_id and item_id=item; return '{"expired":true}'; end if;
  when 'radio_reset' then if mt.disrupted_until is null or mt.disrupted_until<t then raise exception 'NOT_DISRUPTED'; end if;
    update game.matches set disrupted_until=null where id=m; perform game.event(m,'survivor',null,'radio_restored');
  when 'override' then if o.sabotaged_until is null or o.sabotaged_until<t then raise exception 'NOT_SABOTAGED'; end if;
    update game.objectives set sabotaged_until=null where id=o.id; perform game.event(m,'survivor',null,'repaired');
  when 'accelerator' then update game.players set accel=true where match_id=m and user_id=p.user_id;
  when 'contract' then update game.players set contract=true where match_id=m and user_id=p.user_id;
  when 'route_planner' then if pos.user_id is null then raise exception 'WEAK_GPS'; end if;
    update game.match_items set data=jsonb_build_object('objective',o.id) where match_id=m and user_id=p.user_id and item_id=item;
  when 'last_chance' then raise exception 'AUTOMATIC';
  when 'relocator' then
    select q into pt from jsonb_array_elements(mt.points) q where not exists(select 1 from game.objectives z where z.match_id=m and z.done_at is null and game.dist(z.lat,z.lng,(q->>0)::float8,(q->>1)::float8)<5) order by random() limit 1;
    if pt is null then raise exception 'NO_FREE_SPOT'; end if;
    perform game.drop_sessions(o.id,null); update game.objectives set lat=(pt->>0)::float8,lng=(pt->>1)::float8 where id=o.id; perform game.event(m,'survivor',null,'relocated');
  when 'emergency' then
    if mt.disrupted_until is null or mt.disrupted_until<t then raise exception 'NOT_DISRUPTED'; end if;
    if length(trim(coalesce(message,''))) not between 1 and 80 then raise exception 'BAD_MESSAGE'; end if;
    perform game.event(m,'survivor',null,'emergency',jsonb_build_object('name',(select username from game.profiles where id=p.user_id),'text',trim(message)));
  end case;
  update game.match_items set used_at=t where match_id=m and user_id=p.user_id and item_id=item;
  if item not in ('cloak','decoy','emergency') then perform game.activity(m,p.user_id,'item'); end if;
  perform game.pulse(m); return '{"used":true}';
end $$;

create function public.use_ability(m uuid, target uuid default null) returns jsonb language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,null,'hunt'); r game.roles; o game.objectives; t timestamptz := clock_timestamp(); pos game.positions; res jsonb := '{}';
begin
  select * into r from game.roles where id=p.role; if r.ability is null then raise exception 'NO_ABILITY'; end if;
  if p.ability_ready_at>t then raise exception 'COOLDOWN'; end if;
  if target is not null then select * into o from game.objectives where id=target and match_id=m and team='survivor' and done_at is null; end if;
  case p.role
  when 'engineer' then if o.id is null then raise exception 'PICK_OBJECTIVE'; end if;
    if o.sabotaged_until is null or o.sabotaged_until<t then raise exception 'NOT_SABOTAGED'; end if;
    if not game.in_range(m,p.user_id,o) then raise exception 'TOO_FAR'; end if;
    update game.objectives set sabotaged_until=null where id=o.id; perform game.event(m,'survivor',null,'repaired');
  when 'hacker' then if o.id is null then raise exception 'PICK_OBJECTIVE'; end if;
    update game.objectives set shielded_until=t+make_interval(secs=>r.duration) where id=o.id;
  when 'strategist' then
    select * into pos from game.fresh_pos(m,p.user_id); if pos.user_id is null then raise exception 'WEAK_GPS'; end if;
    select z.* into o from game.objectives z, game.matches mt where mt.id=m and z.match_id=m and z.team='survivor' and z.done_at is null and (z.sabotaged_until is null or z.sabotaged_until<t)
      order by (z.hard and (select count(*) from game.objectives h where h.match_id=m and h.hard and h.done_at is not null)<mt.need_hard) desc, game.dist(pos.lat,pos.lng,z.lat,z.lng) limit 1;
    if o.id is null then raise exception 'NOTHING_LEFT'; end if; res := jsonb_build_object('objective',o.id,'kind',o.kind,'hard',o.hard);
  when 'phantom' then update game.players set phantom_until=t+make_interval(secs=>r.duration) where match_id=m and user_id=p.user_id;
  when 'disrupter' then update game.matches set disrupted_until=t+make_interval(secs=>r.duration) where id=m;
  end case;
  update game.players set ability_ready_at=t+make_interval(secs=>r.cooldown) where match_id=m and user_id=p.user_id;
  if p.team='survivor' then perform game.activity(m,p.user_id,'ability'); end if;
  perform game.pulse(m); return res;
end $$;

create function public.reveal_role(m uuid) returns void language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,null,null);
begin update game.players set role_revealed=true where match_id=m and user_id=p.user_id; perform game.pulse(m); end $$;

-- Ask before every push-to-talk.
create function public.radio_transmit(m uuid, confirmed boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,null,'hunt');
begin
  perform game.limit_rate(p.user_id,'radio',30,30);
  if p.team='survivor' and exists(select 1 from game.matches where id=m and disrupted_until>clock_timestamp()) then
    if not confirmed then return '{"allowed":false,"disrupted":true}'; end if;
    perform game.activity(m,p.user_id,'radio',true); perform game.event(m,'killer',null,'radio_ping');
  end if;
  return '{"allowed":true}';
end $$;

create function public.add_photo(m uuid, photo_path text) returns void language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,'survivor','prep'); pos game.positions; pt jsonb; la float8; lo float8;
begin
  if photo_path !~ ('^'||m||'/'||p.user_id||'/[A-Za-z0-9_-]+\.jpg$') then raise exception 'BAD_PATH'; end if;
  if (select count(*) from game.photos where match_id=m and user_id=p.user_id)>=5 then raise exception 'TOO_MANY_PHOTOS'; end if;
  select * into pos from game.fresh_pos(m,p.user_id); if pos.user_id is null then raise exception 'WEAK_GPS'; end if;
  la := pos.lat; lo := pos.lng;
  if p.role='photographer' then
    select x into pt from game.matches g, jsonb_array_elements(g.points) x where g.id=m order by game.dist(la,lo,(x->>0)::float8,(x->>1)::float8)>g.radius*0.4 desc, random() limit 1; la := (pt->>0)::float8; lo := (pt->>1)::float8;
  end if;
  insert into game.photos(match_id,user_id,path,lat,lng) values(m,p.user_id,photo_path,la,lo);
end $$;

create function public.match_results(m uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare p game.players; mt game.matches;
begin
  select * into p from game.players where match_id=m and user_id=game.uid(); select * into mt from game.matches where id=m;
  if p.user_id is null then raise exception 'NO_MATCH'; end if; if mt.phase<>'ended' then raise exception 'STILL_RUNNING'; end if;
  return jsonb_build_object('winner',mt.winner,'duration',greatest(0,extract(epoch from mt.ended_at-mt.hunt_at))::int,'team',p.team,'role',(select name from game.roles where id=p.role),'status',p.status,
    'objectives',p.objectives,'hard',p.hard,'tags',p.tags,'survival',case when p.team='survivor' then greatest(0,extract(epoch from coalesce(p.out_at,mt.ended_at)-mt.hunt_at))::int end,
    'coins',p.coins_earned,'xp',p.xp_earned,'level_before',p.level_before,'level',game.level_info((select total_xp from game.profiles where id=p.user_id)),
    'team_stats',jsonb_build_object('objectives',(select count(*) from game.objectives where match_id=m and team='survivor' and done_at is not null),'escaped',(select count(*) from game.players where match_id=m and status='escaped'),
      'eliminated',(select count(*) from game.players where match_id=m and status='eliminated'),'survivors',(select count(*) from game.players where match_id=m and team='survivor'),'killers',(select count(*) from game.players where match_id=m and team='killer')),
    'achievements',coalesce((select jsonb_agg(jsonb_build_object('name',a.name,'description',a.description)) from game.user_achievements ua join game.achievements a on a.id=ua.achievement_id where ua.user_id=p.user_id and ua.match_id=m),'[]'));
end $$;

-- ---------- service-role helpers for Edge Functions ----------
create function public.service_radio(m uuid, u uuid) returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('team',p.team,'name',f.username) from game.players p join game.matches g on g.id=p.match_id join game.profiles f on f.id=p.user_id where p.match_id=m and p.user_id=u and p.status='alive' and g.phase='hunt' $$;
create function public.service_radio_out(m uuid) returns jsonb language sql stable security definer set search_path='' as $$
  select coalesce(jsonb_agg(jsonb_build_object('user',p.user_id,'team',p.team)),'[]') from game.players p join game.matches g on g.id=p.match_id where p.match_id=m and (p.status<>'alive' or g.phase='ended') $$;
create function public.service_route(m uuid, u uuid) returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('from',jsonb_build_array(q.lat,q.lng),'to',jsonb_build_array(o.lat,o.lng)) from game.match_items i join game.positions q on q.match_id=m and q.user_id=u join game.objectives o on o.id=(i.data->>'objective')::uuid
    where i.match_id=m and i.user_id=u and i.item_id='route_planner' and i.used_at is not null $$;
create function public.service_expired_photos() returns setof text language sql stable security definer set search_path='' as $$
  select p.path from game.photos p join game.matches m on m.id=p.match_id where m.phase='ended' and m.ended_at<clock_timestamp()-interval '1 hour' limit 500 $$;
create function public.service_forget_photos(paths text[]) returns void language sql security definer set search_path='' as $$ delete from game.photos where path=any(paths) $$;

create function game.tick() returns void language plpgsql security definer set search_path='' as $$
declare m uuid;
begin
  for m in select id from game.matches where phase<>'ended' loop perform game.advance(m); end loop;
  delete from game.parties where match_id is null and created_at<clock_timestamp()-interval '24 hours';
  delete from game.events e using game.matches g where g.id=e.match_id and g.phase='ended' and g.ended_at<clock_timestamp()-interval '1 day';
  delete from game.rate where window_start<clock_timestamp()-interval '1 day';
end $$;

-- ---------- access control ----------
create function public.in_match(m uuid) returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from game.players where match_id=m and user_id=auth.uid()) $$;
create function public.in_party(p uuid) returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from game.party_members where party_id=p and user_id=auth.uid()) or exists(select 1 from game.party_kicks where party_id=p and user_id=auth.uid()) $$;
create function public.photo_access(path text, writing boolean) returns boolean language sql stable security definer set search_path='' as $$
  select exists(select 1 from game.players p join game.matches g on g.id=p.match_id where p.user_id=auth.uid() and p.match_id::text=split_part(path,'/',1) and p.status='alive'
    and case when writing then p.team='survivor' and g.phase='prep' and split_part(path,'/',2)=auth.uid()::text
      else p.team='killer' and g.phase='hunt' and exists(select 1 from game.photos f where f.path=photo_access.path) end) $$;

create policy pulse_read on public.match_pulse for select to authenticated using (public.in_match(match_id));
create policy pulse_read on public.party_pulse for select to authenticated using (public.in_party(party_id));
revoke all on public.match_pulse, public.party_pulse from anon, authenticated;
grant select on public.match_pulse, public.party_pulse to authenticated;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname n, s.nspname s from pg_proc p join pg_namespace s on s.oid=p.pronamespace
    where s.nspname='game' or (s.nspname='public' and p.proname = any(array['username_available','my_profile','set_username','set_avatar','accept_safety','buy_cosmetic','equip_cosmetic','delete_account',
      'create_party','join_party','leave_party','set_ready','kick_player','set_area','add_safe_point','toggle_safe_point','party_state','start_match','match_state','heartbeat','start_objective','submit_objective','sabotage','tag',
      'buy_item','use_item','use_ability','reveal_role','radio_transmit','add_photo','match_results','in_match','in_party','photo_access']) or (s.nspname='public' and p.proname like 'service\_%')) loop
    execute format('revoke all on function %s from public, anon, authenticated',f.sig);
    if f.s='public' and f.n like 'service\_%' then execute format('grant execute on function %s to service_role',f.sig);
    elsif f.s='public' then execute format('grant execute on function %s to authenticated',f.sig); end if;
  end loop;
end $$;
grant execute on function public.username_available(text) to anon;

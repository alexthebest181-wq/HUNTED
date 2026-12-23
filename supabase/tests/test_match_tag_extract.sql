select t.users(5);
-- Preparation, GPS and boundary
do $$ declare m uuid; s uuid; k uuid; j jsonb; begin
  perform t.party(5); perform t.be(1); m := public.start_match(); s := t.surv(m,1); k := t.killer(m); update game.players set role='survivor' where match_id=m and team='survivor'; update game.players set role='killer' where user_id=k;
  perform t.ok((select hunt_at-started_at=interval '3 minutes' and ends_at-hunt_at=interval '15 minutes' from game.matches where id=m),'3 minute preparation, 15 minute hunt');
  perform t.gps(m,s,0); perform t.ok(jsonb_array_length(public.match_state(m)->'objectives')=0,'objectives hidden in preparation');
  perform public.add_photo(m,m||'/'||s||'/a.jpg'); perform t.fails(format('select public.add_photo(%L,%L)',m,m||'/'||k||'/b.jpg'),'BAD_PATH','cannot register someone else''s photo');
  perform t.be(k); perform t.ok(jsonb_array_length(public.match_state(m)->'photos')=0 and not public.photo_access(m||'/'||s||'/a.jpg',false),'killers cannot see photos in preparation');
  perform t.fails(format('select public.tag(%L)',m),'WRONG_PHASE','no tagging in preparation');
  perform t.skip(m,181); perform t.gps(m,k,0); perform t.ok(public.match_state(m)->>'phase'='hunt' and jsonb_array_length(public.match_state(m)->'photos')=1 and public.photo_access(m||'/'||s||'/a.jpg',false),'hunt starts and photos appear');
  perform t.be(s); perform t.fails(format('select public.add_photo(%L,%L)',m,m||'/'||s||'/c.jpg'),'WRONG_PHASE','camera is off in the hunt');
  -- jitter
  perform t.put(m,s,45,25); perform t.gps(m,s,400); perform t.ok((select game.dist(45,25,lat,lng)<1 and rejects=1 from game.positions where match_id=m and user_id=s),'impossible jump ignored');
  perform t.ok((public.match_state(m)->>'outside_left') is null,'one bad fix gives no boundary warning');
  perform t.gps(m,s,1); perform t.gps(m,s,0,80); perform t.ok((select acc<=35 from game.positions where match_id=m and user_id=s),'very inaccurate fix ignored');
  -- boundary
  perform t.put(m,s,45+130/111320.0,25); perform t.gps(m,s,130); perform t.gps(m,s,130); perform t.ok((public.match_state(m)->>'outside_left') is null,'two outside fixes: no warning yet');
  j := t.gps(m,s,130); perform t.ok((j->>'outside_left')::int between 14 and 15,'three outside fixes: 15 second warning');
  update game.players set outside_since=outside_since-interval '16 seconds' where match_id=m and user_id=s; j := t.gps(m,s,130);
  perform t.ok((j->>'restricted')::boolean and j->>'status'='alive','restricted, not eliminated'); perform t.fails(format('select public.buy_item(%L,''cloak'')',m),'OUTSIDE_AREA','restricted player cannot act');
  perform t.ok(exists(select 1 from game.events where match_id=m and kind='player_outside' and user_id=t.id(1)),'host is notified');
  perform t.put(m,s,45,25); perform t.gps(m,s,0); j := t.gps(m,s,0); perform t.ok(not (j->>'restricted')::boolean,'returning lifts the restriction');
  -- visibility
  perform t.put(m,k,45+200/111320.0,25); perform t.put(m,t.surv(m,2),45+25/111320.0,25); perform t.put(m,t.surv(m,3),45+40/111320.0,25); perform t.put(m,s,45,25); perform t.be(s); j := public.match_state(m);
  perform t.ok(jsonb_array_length(j->'teammates')=1,'teammates visible only within 30 m'); perform t.ok(j->>'proximity'='0','no warning when the killer is far');
  perform t.put(m,k,45+20/111320.0,25); j := public.match_state(m); perform t.ok(j->>'proximity'='2','proximity is a coarse level'); perform t.ok(not (j::text like '%'||(select username from game.profiles where id=k)||'%'),'killer identity and position never sent');
  update game.players set phantom_until=clock_timestamp()+interval '9 seconds' where match_id=m and user_id=k; perform t.ok(public.match_state(m)->>'proximity'='0','Phantom hides from the warning');
  -- disconnect
  perform t.skip(m,30,false); update game.players set last_seen=clock_timestamp() where match_id=m and user_id<>s; perform t.be(k); perform public.heartbeat(m); perform t.ok((select disconnected and status='alive' from game.players where match_id=m and user_id=s),'disconnect noticed, player kept');
  perform t.ok((select ends_at<clock_timestamp()+interval '871 seconds' from game.matches where id=m),'timer keeps running');
  perform t.gps(m,s,0); perform t.ok((select not disconnected and role='survivor' from game.players where match_id=m and user_id=s),'reconnect keeps role');
  perform t.skip(m,190,false); update game.players set last_seen=clock_timestamp() where match_id=m and user_id<>s; perform game.advance(m); perform t.ok((select status='abandoned' from game.players where match_id=m and user_id=s),'long absence counts as out');
  -- timer win
  perform t.skip(m,900); perform game.tick(); perform t.ok((select winner='survivor' and phase='ended' from game.matches where id=m),'survivors win when time runs out');
  perform t.ok((select total_xp=200 from game.profiles where id=t.surv(m,2)) and (select total_xp=0 from game.profiles where id=s),'match + survival XP; none for abandoning');
  perform game.finish(m,'killer',clock_timestamp()); perform game.tick(); perform t.ok((select winner='survivor' from game.matches where id=m) and (select total_xp=200 from game.profiles where id=t.surv(m,2)),'results cannot be replayed');
  perform t.ok(not exists(select 1 from game.positions where match_id=m) and not exists(select 1 from game.crumbs where match_id=m),'location data erased');
end $$;
-- Tagging and killer win
do $$ declare m uuid; s uuid; s2 uuid; k uuid; j jsonb; u uuid; x0 int; begin
  delete from game.parties; delete from game.rate; m := t.hunt(5); s := t.surv(m,1); s2 := t.surv(m,2); k := t.killer(m); x0 := (select total_xp from game.profiles where id=k);
  for u in select user_id from game.players where match_id=m and team='survivor' loop perform t.put(m,u,45+80/111320.0,25); end loop;
  perform t.put(m,k,45,25); perform t.be(k); j := public.tag(m); perform t.ok(j->>'reason'='NO_ONE_CLOSE','tag at 80 m refused'); perform t.ok(public.tag(m)->>'reason'='COOLDOWN','tag spam refused');
  perform t.be(s); perform t.fails(format('select public.tag(%L)',m),'WRONG_TEAM','survivors cannot tag'); perform t.be(k);
  update game.players set tag_ready_at=null where match_id=m; perform t.put(m,s,45+3/111320.0,25); update game.positions set fix_at=fix_at-interval '30 seconds' where match_id=m and user_id=s; perform t.ok(public.tag(m)->>'reason'='NO_ONE_CLOSE','stale survivor location refused');
  update game.players set tag_ready_at=null where match_id=m; perform t.put(m,s,45+3/111320.0,25); update game.positions set samples=1 where match_id=m and user_id=s; perform t.ok(public.tag(m)->>'reason'='NO_ONE_CLOSE','a single fix cannot eliminate');
  update game.players set tag_ready_at=null where match_id=m; perform t.put(m,s,45+8/111320.0,25); perform t.ok(public.tag(m)->>'reason'='NO_ONE_CLOSE','8 m without Bluetooth refused');
  update game.players set tag_ready_at=null where match_id=m; insert into game.match_items(match_id,user_id,item_id) values(m,s,'last_chance'); j := public.tag(m,jsonb_build_array(jsonb_build_object('token',(select ble_token from game.players where match_id=m and user_id=s),'rssi',-55)));
  perform t.ok(j->>'reason'='BLOCKED' and (select used_at is not null from game.match_items where match_id=m and user_id=s),'8 m with Bluetooth is valid; Last Chance blocks it');
  update game.players set tag_ready_at=null where match_id=m; perform t.put(m,s,45+3/111320.0,25); j := public.tag(m); perform t.ok((j->>'ok')::boolean,'Last Chance works only once');
  perform t.ok((select total_xp from game.profiles where id=k)=x0+50,'tag pays 50 XP');
  update game.players set tag_ready_at=null where match_id=m; perform t.ok(public.tag(m)->>'reason'='NO_ONE_CLOSE','eliminated player cannot be tagged again');
  perform t.be(s); j := public.match_state(m); perform t.ok(j->>'status'='eliminated' and not (j ? 'team_list') and not (j ? 'objectives') and not (j ? 'events'),'eliminated player learns nothing'); perform t.fails(format('select public.radio_transmit(%L)',m),'NOT_ALIVE','eliminated player has no radio');
  perform t.ok(public.service_radio(m,s) is null and public.service_radio(m,s2)->>'team'='survivor','radio tokens only for the living'); perform t.ok(jsonb_array_length(public.service_radio_out(m))=1,'eliminated player is listed for radio removal');
  for u in select user_id from game.players where match_id=m and team='survivor' and status='alive' loop perform t.put(m,k,45,25); perform t.put(m,u,45,25); update game.players set tag_ready_at=null where match_id=m; perform t.be(k); perform public.tag(m); end loop;
  perform t.ok((select winner='killer' from game.matches where id=m),'killers win when everyone is caught'); perform t.be(k); j := public.match_results(m);
  perform t.ok((j->>'tags')::int=4 and (j->>'xp')::int=4*50+100+100 and j->>'status'='alive','killer results add up'); perform t.ok(j->'achievements' @> '[{"name":"No One Left"},{"name":"Pack Leader"}]','achievements unlocked');
  perform t.fails(format('select public.buy_item(%L,''cloak'')',m),'MATCH_ENDED','nothing works after the end');
end $$;
-- Extraction
do $$ declare m uuid; s uuid; s2 uuid; k uuid; j jsonb; o uuid; mt game.matches; i int := 0; begin
  delete from game.parties; delete from game.rate; m := t.hunt(5); s := t.surv(m,1); s2 := t.surv(m,2); k := t.killer(m);
  for o in select id from game.objectives where match_id=m and team='survivor' order by hard loop i := i+1; exit when i>7; perform t.complete(m,o,s); update game.players set last_seen=clock_timestamp() where match_id=m;
    if i=6 then perform t.ok((select extraction_at is null from game.matches where id=m),'six normal objectives are not enough'); end if; end loop;
  perform t.ok((select extraction_at is null from game.matches where id=m),'one hard objective is not enough');
  select id into o from game.objectives where match_id=m and team='survivor' and done_at is null limit 1; perform t.complete(m,o,s); select * into mt from game.matches where id=m; perform t.ok(mt.extraction_at is not null and game.dist(45,25,mt.ex_lat,mt.ex_lng)<=100,'extraction opens inside the area');
  perform t.be(s2); j := public.match_state(m); perform t.ok((j->'extraction'->>'lat')::float8=mt.ex_lat,'survivors see it'); perform t.be(k); j := public.match_state(m); perform t.ok(not (j ? 'extraction') and (j->'progress'->>'extraction')::boolean and j->'events' @> '[{"kind":"extraction_active"}]','killers are told, without a location');
  perform t.put(m,s,mt.ex_lat,mt.ex_lng); perform t.be(s); perform public.heartbeat(m); perform t.ok((select extract_since is not null from game.players where match_id=m and user_id=s),'holding the zone');
  update game.players set extract_since=clock_timestamp()-interval '14 seconds' where match_id=m and user_id=s; perform t.put(m,s,mt.ex_lat+20/111320.0,mt.ex_lng); perform public.heartbeat(m); perform t.ok((select extract_since is null and status='alive' from game.players where match_id=m and user_id=s),'leaving resets progress');
  perform t.put(m,s,mt.ex_lat,mt.ex_lng); perform public.heartbeat(m); update game.players set extract_since=clock_timestamp()-interval '16 seconds',extract_last=clock_timestamp()-interval '12 seconds' where match_id=m and user_id=s; perform t.put(m,s,mt.ex_lat,mt.ex_lng); perform public.heartbeat(m); perform t.ok((select status='alive' from game.players where match_id=m and user_id=s),'a connection gap is not uninterrupted');
  update game.players set extract_since=clock_timestamp()-interval '15 seconds',extract_last=clock_timestamp()-interval '2 seconds' where match_id=m and user_id=s; perform t.put(m,s,mt.ex_lat,mt.ex_lng); perform public.heartbeat(m); perform t.ok((select status='escaped' from game.players where match_id=m and user_id=s) and (select phase='hunt' from game.matches where id=m),'15 seconds escapes; others play on');
  update game.players set status='eliminated' where match_id=m and team='survivor' and status='alive'; perform game.advance(m); perform t.ok((select winner='survivor' from game.matches where id=m),'an escape wins it for survivors');
  perform t.be(s); j := public.match_results(m); perform t.ok(j->>'status'='escaped' and j->'achievements' @> '[{"name":"Way Out"},{"name":"Never Touched"},{"name":"Busy Hands"},{"name":"Hard Wired"}]','escape achievements'); perform t.ok((j->>'xp')::int=6*50+2*100+100+100,'escape XP adds up'); perform t.ok((public.party_state()->>'match') is null,'party is ready for another match');
end $$;

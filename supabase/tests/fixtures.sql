-- Captures real server answers for the app's screen tests. Run from the repository root; see app/test/screens_test.dart.
select t.users(6);
create table t.out(k text, v jsonb);
do $$ declare m uuid; s uuid; k uuid; o uuid; mt game.matches; begin
  perform setseed(0.42);
  perform t.party(6); perform t.be(1); insert into t.out values('party_state',public.party_state()); perform t.be(2); insert into t.out values('party_guest',public.party_state());
  perform t.be(1); m := public.start_match(); s := t.surv(m,1); k := t.killer(m);
  update game.players set role='engineer' where match_id=m and user_id=s; update game.players set role='survivor' where match_id=m and team='survivor' and user_id<>s; update game.players set role='disrupter' where match_id=m and user_id=k;
  perform t.be(s); insert into t.out values('prep',t.gps(m,s,0)); perform public.add_photo(m,m||'/'||s||'/a.jpg');
  perform t.skip(m,185); update game.profiles set coins=430 where id=s;
  for o in select id from game.objectives where match_id=m and team='survivor' order by hard limit 3 loop perform t.complete(m,o,s); end loop;
  update game.players set last_seen=clock_timestamp() where match_id=m; update game.matches set shop_lat=45+30/111320.0,shop_lng=25-32/78700.0 where id=m; perform t.shop(m,s); perform t.be(s); perform public.buy_item(m,'cloak'); perform public.buy_item(m,'last_chance');
  perform t.put(m,s,45,25); perform t.put(m,k,45+20/111320.0,25); perform t.put(m,t.surv(m,2),45,25+15/78700.0);
  update game.objectives set lat=45,lng=25 where id=(select id from game.objectives where match_id=m and team='survivor' and done_at is null and hard limit 1);
  update game.traces set visible_at=clock_timestamp()-interval '1 second';
  perform t.be(s); insert into t.out values('survivor',public.heartbeat(m)); perform t.be(k); insert into t.out values('killer',public.heartbeat(m));
  for o in select id from game.objectives where match_id=m and team='survivor' and done_at is null order by hard desc limit 4 loop perform t.complete(m,o,s); update game.players set last_seen=clock_timestamp() where match_id=m; end loop;
  select * into mt from game.matches where id=m; perform t.put(m,s,mt.ex_lat,mt.ex_lng); perform t.be(s); insert into t.out values('extraction',public.heartbeat(m));
  update game.players set status='eliminated',out_at=clock_timestamp() where match_id=m and user_id=t.surv(m,2); perform t.be(t.surv(m,2)); insert into t.out values('eliminated',public.match_state(m));
  update game.players set status='escaped',out_at=clock_timestamp() where match_id=m and user_id=s; perform t.skip(m,900); perform game.advance(m);
  perform t.be(s); insert into t.out values('match_results',public.match_results(m)),('my_profile',public.my_profile());
end $$;
\o app/test/fixtures.json
select jsonb_pretty(jsonb_object_agg(k,v)) from t.out;

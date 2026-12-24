-- The shop is a real place. Each match puts it on one random safe spot, and Survivors must stand there to buy.
alter table game.matches add column shop_lat float8, add column shop_lng float8;

insert into game.config(key,value,note) values
('shop_radius','5','Metres from the shop within which Survivors can buy; gps_tolerance_max is allowed on top');

-- One more safe spot is needed, for the shop.
create or replace function game.points_needed() returns int language sql stable as $$
  select (game.cfg('normal_objectives')+game.cfg('hard_objectives')+game.cfg('killer_objectives')+2)::int $$;

-- The spots arrive in random order and objectives take the first ones, so the last is random and free.
-- Taking it off the list keeps the extraction zone and moved objectives away from it.
create function game.place_shop() returns trigger language plpgsql set search_path='' as $$
begin
  new.shop_lat := (new.points->-1->>0)::float8; new.shop_lng := (new.points->-1->>1)::float8;
  new.points := new.points - (jsonb_array_length(new.points)-1);
  return new;
end $$;
create trigger place_shop before insert on game.matches for each row execute function game.place_shop();

create function game.at_shop(m uuid, u uuid) returns boolean language sql stable as $$
  select coalesce((select game.dist(p.lat,p.lng,x.shop_lat,x.shop_lng) <= game.cfg('shop_radius')+least(p.acc*0.5,game.cfg('gps_tolerance_max'))
    from game.matches x, game.fresh_pos(m,u) p where x.id=m),false) $$;

create or replace function public.buy_item(m uuid, item text) returns void language plpgsql security definer set search_path='' as $$
declare p game.players := game.actor(m,'survivor','hunt'); i game.items;
begin
  select * into i from game.items where id=item and enabled; if i.id is null then raise exception 'BAD_ITEM'; end if;
  if not game.at_shop(m,p.user_id) then raise exception 'NOT_AT_SHOP'; end if;
  insert into game.match_items(match_id,user_id,item_id) values(m,p.user_id,i.id) on conflict do nothing;
  if not found then raise exception 'ALREADY_BOUGHT'; end if;
  perform game.give_coins(p.user_id,-i.price,'item:'||i.id,m,'item:'||m||':'||i.id||':'||p.user_id); perform game.pulse(m);
end $$;

-- Survivors who are still playing see where the shop is once the hunt starts. Killers never do.
alter function public.match_state(uuid) rename to match_state_core;
alter function public.match_state_core(uuid) set schema game;
create function public.match_state(m uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare j jsonb := game.match_state_core(m);
begin
  if j->'shop' is not null and j->>'phase'='hunt' then
    j := j||(select jsonb_build_object('shop_at',jsonb_build_object('lat',shop_lat,'lng',shop_lng,'in_range',game.at_shop(m,game.uid()))) from game.matches where id=m);
  end if;
  return j;
end $$;

revoke all on function game.match_state_core(uuid), game.points_needed(), game.place_shop(), game.at_shop(uuid,uuid), public.match_state(uuid), public.buy_item(uuid,text) from public, anon, authenticated;
grant execute on function public.match_state(uuid), public.buy_item(uuid,text) to authenticated;

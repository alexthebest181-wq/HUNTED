-- HUNTED schema. Every gameplay table lives in the private "game" schema, which
-- PostgREST does not expose. Phones can only call the functions in "public".
create schema if not exists game;
revoke all on schema game from public;

create table game.config (key text primary key, value jsonb not null, note text);

create table game.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null check (username ~ '^[A-Za-z0-9_]{3,16}$'),
  avatar_path text,
  total_xp int not null default 0 check (total_xp >= 0),
  coins int not null default 0 check (coins >= 0),
  frame text, title text, badge text,
  safety_accepted_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index profiles_username on game.profiles (lower(username));

create table game.stats (
  user_id uuid primary key references game.profiles(id) on delete cascade,
  matches int not null default 0, survivor_matches int not null default 0,
  survivor_wins int not null default 0, killer_wins int not null default 0,
  objectives int not null default 0, hard_objectives int not null default 0,
  escapes int not null default 0, clean_escapes int not null default 0,
  eliminated int not null default 0, tags int not null default 0,
  survival_seconds bigint not null default 0
);

-- Auditable ledgers. idem_key makes every reward impossible to grant twice.
create table game.coin_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references game.profiles(id) on delete cascade,
  amount int not null check (amount <> 0), balance_after int not null,
  reason text not null, match_id uuid, idem_key text not null unique,
  at timestamptz not null default clock_timestamp()
);
create index on game.coin_ledger (user_id, id desc);
create table game.xp_ledger (
  id bigint generated always as identity primary key,
  user_id uuid not null references game.profiles(id) on delete cascade,
  amount int not null check (amount > 0), reason text not null, match_id uuid,
  idem_key text not null unique, at timestamptz not null default clock_timestamp()
);

create table game.items (
  id text primary key, name text not null, description text not null,
  price int not null check (price >= 0), sort int not null, enabled boolean not null default true
);
create table game.roles (
  id text primary key, team text not null check (team in ('survivor','killer')),
  name text not null, description text not null, ability text, cooldown int not null default 0,
  duration int not null default 0, enabled boolean not null default true
);
create table game.cosmetics (
  id text primary key, kind text not null check (kind in ('frame','title','badge')),
  name text not null, price int, level_required int, color text
);
create table game.user_cosmetics (
  user_id uuid references game.profiles(id) on delete cascade,
  cosmetic_id text references game.cosmetics(id), at timestamptz not null default now(),
  primary key (user_id, cosmetic_id)
);
create table game.achievements (
  id text primary key, name text not null, description text not null,
  metric text not null, threshold int not null, cosmetic_id text references game.cosmetics(id), sort int not null default 0
);
create table game.user_achievements (
  user_id uuid references game.profiles(id) on delete cascade,
  achievement_id text references game.achievements(id), match_id uuid,
  at timestamptz not null default clock_timestamp(), primary key (user_id, achievement_id)
);

create table game.parties (
  id uuid primary key default gen_random_uuid(), code text not null unique,
  host_id uuid not null references game.profiles(id) on delete cascade,
  match_id uuid, lat double precision, lng double precision, radius int not null default 100,
  created_at timestamptz not null default clock_timestamp()
);
create table game.party_members (
  party_id uuid references game.parties(id) on delete cascade,
  user_id uuid not null unique references game.profiles(id) on delete cascade,
  ready boolean not null default false, joined_at timestamptz not null default clock_timestamp(),
  primary key (party_id, user_id)
);
create table game.party_kicks (
  party_id uuid references game.parties(id) on delete cascade,
  user_id uuid references game.profiles(id) on delete cascade,
  seen boolean not null default false, primary key (party_id, user_id)
);
create table game.safe_points (
  id bigint generated always as identity primary key,
  party_id uuid not null references game.parties(id) on delete cascade,
  lat double precision not null, lng double precision not null,
  source text not null, enabled boolean not null default true
);
create index on game.safe_points (party_id);

create table game.matches (
  id uuid primary key default gen_random_uuid(), party_id uuid, host_id uuid not null,
  lat double precision not null, lng double precision not null, radius int not null,
  phase text not null default 'prep' check (phase in ('prep','hunt','ended')),
  started_at timestamptz not null, hunt_at timestamptz not null, ends_at timestamptz not null,
  ended_at timestamptz, winner text check (winner in ('survivor','killer')),
  need_total int not null, need_hard int not null,
  ex_lat double precision, ex_lng double precision, extraction_at timestamptz,
  disrupted_until timestamptz, points jsonb not null
);
create index on game.matches (phase) where phase <> 'ended';
create table game.players (
  match_id uuid references game.matches(id) on delete cascade,
  user_id uuid references game.profiles(id) on delete cascade,
  team text not null check (team in ('survivor','killer')), role text not null,
  status text not null default 'alive' check (status in ('alive','eliminated','escaped','abandoned')),
  out_at timestamptz, role_revealed boolean not null default false,
  outside_since timestamptz, outside_hits int not null default 0, inside_hits int not null default 0,
  restricted boolean not null default false,
  last_seen timestamptz not null, disconnected boolean not null default false,
  extract_since timestamptz, extract_last timestamptz,
  cloak_until timestamptz, phantom_until timestamptz,
  accel boolean not null default false, contract boolean not null default false,
  ability_ready_at timestamptz, sabotage_ready_at timestamptz, tag_ready_at timestamptz,
  ble_token uuid not null default gen_random_uuid(),
  objectives int not null default 0, hard int not null default 0, tags int not null default 0,
  last_chance_used boolean not null default false,
  coins_earned int not null default 0, xp_earned int not null default 0, level_before int not null default 1,
  primary key (match_id, user_id)
);
create index on game.players (user_id);
create table game.positions (
  match_id uuid, user_id uuid, lat double precision not null, lng double precision not null,
  acc real not null, fix_at timestamptz not null, samples int not null default 1,
  rejects int not null default 0, suspicious int not null default 0, crumb_at timestamptz,
  anchor_lat double precision, anchor_lng double precision,
  primary key (match_id, user_id),
  foreign key (match_id, user_id) references game.players(match_id, user_id) on delete cascade
);
create table game.crumbs (
  id bigint generated always as identity primary key,
  match_id uuid not null references game.matches(id) on delete cascade,
  user_id uuid not null, lat double precision not null, lng double precision not null, at timestamptz not null
);
create index on game.crumbs (match_id);
create table game.objectives (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references game.matches(id) on delete cascade,
  team text not null, kind text not null, hard boolean not null default false,
  lat double precision not null, lng double precision not null,
  done_by uuid, done_at timestamptz, reward int not null, xp int not null,
  sabotaged_until timestamptz, sabotage_ready_at timestamptz, shielded_until timestamptz
);
create index on game.objectives (match_id);
create table game.sessions (
  objective_id uuid references game.objectives(id) on delete cascade, user_id uuid,
  match_id uuid not null, puzzle jsonb not null, secret jsonb not null default '{}',
  required real not null, active real not null default 0, last_ok timestamptz,
  solved boolean not null default false, attempts int not null default 0,
  accel boolean not null default false, contract boolean not null default false,
  primary key (objective_id, user_id)
);
create index on game.sessions (match_id, user_id);
create table game.match_items (
  match_id uuid references game.matches(id) on delete cascade, user_id uuid, item_id text references game.items(id),
  bought_at timestamptz not null default clock_timestamp(), used_at timestamptz, data jsonb not null default '{}',
  primary key (match_id, user_id, item_id)
);
-- Rough, historical activity areas shown to Killers. "source" is never sent to a phone.
create table game.traces (
  id bigint generated always as identity primary key,
  match_id uuid not null references game.matches(id) on delete cascade,
  lat double precision not null, lng double precision not null, radius int not null,
  visible_at timestamptz not null, expires_at timestamptz not null, source text not null
);
create index on game.traces (match_id);
create table game.photos (
  id uuid primary key default gen_random_uuid(),
  match_id uuid not null references game.matches(id) on delete cascade, user_id uuid not null,
  path text not null unique, lat double precision not null, lng double precision not null,
  taken_at timestamptz not null default clock_timestamp()
);
create table game.events (
  id bigint generated always as identity primary key,
  match_id uuid not null references game.matches(id) on delete cascade,
  team text, user_id uuid, kind text not null, data jsonb not null default '{}',
  at timestamptz not null default clock_timestamp()
);
create index on game.events (match_id, id);
create table game.rate (
  user_id uuid, action text, window_start timestamptz not null, hits int not null, primary key (user_id, action)
);
create table game.suspicions (
  id bigint generated always as identity primary key, match_id uuid, user_id uuid, kind text not null,
  data jsonb not null default '{}', at timestamptz not null default clock_timestamp()
);

-- Realtime carries only "something changed"; the phone then asks for its own filtered state.
create table public.match_pulse (match_id uuid primary key references game.matches(id) on delete cascade, seq bigint not null default 0);
create table public.party_pulse (party_id uuid primary key references game.parties(id) on delete cascade, seq bigint not null default 0);

do $$ declare t record; begin
  for t in select schemaname s, tablename n from pg_tables where schemaname='game' or (schemaname='public' and tablename in ('match_pulse','party_pulse')) loop
    execute format('alter table %I.%I enable row level security', t.s, t.n);
  end loop;
end $$;

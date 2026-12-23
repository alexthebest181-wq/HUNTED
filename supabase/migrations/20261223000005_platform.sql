-- Supabase-specific pieces: Realtime, Storage and the scheduler.
alter publication supabase_realtime add table public.match_pulse, public.party_pulse;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values
('avatars','avatars',true,2097152,array['image/jpeg']),('match-photos','match-photos',false,3145728,array['image/jpeg']) on conflict do nothing;

create policy avatars_write on storage.objects for insert to authenticated with check (bucket_id='avatars' and split_part(name,'/',1)=auth.uid()::text);
create policy avatars_delete on storage.objects for delete to authenticated using (bucket_id='avatars' and split_part(name,'/',1)=auth.uid()::text);
create policy avatars_list on storage.objects for select to authenticated using (bucket_id='avatars' and split_part(name,'/',1)=auth.uid()::text);
create policy photos_write on storage.objects for insert to authenticated with check (bucket_id='match-photos' and public.photo_access(name,true));
create policy photos_read on storage.objects for select to authenticated using (bucket_id='match-photos' and public.photo_access(name,false));

create extension if not exists pg_cron;
select cron.schedule('hunted-tick','10 seconds','select game.tick()');

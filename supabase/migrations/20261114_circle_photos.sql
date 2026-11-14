begin;

alter table public.circles add column if not exists photo_url text;

insert into storage.buckets (id, name, public)
values ('circle-photos', 'circle-photos', true)
on conflict (id) do update set public = true;

-- Object names are "<circle uuid>.jpg". Only that circle's owner may write.
create or replace function public.owns_circle_photo_object(obj_name text) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when split_part(obj_name, '.', 1) ~*
         '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    then public.is_circle_owner(split_part(obj_name, '.', 1)::uuid)
    else false end $$;

revoke all on function public.owns_circle_photo_object(text) from public, anon;
grant execute on function public.owns_circle_photo_object(text) to authenticated;

drop policy if exists "circle photos select" on storage.objects;
drop policy if exists "circle photos insert" on storage.objects;
drop policy if exists "circle photos update" on storage.objects;
drop policy if exists "circle photos delete" on storage.objects;

-- Uploading with overwrite needs SELECT + INSERT + UPDATE.
create policy "circle photos select" on storage.objects
  for select to authenticated using (bucket_id = 'circle-photos');
create policy "circle photos insert" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'circle-photos' and public.owns_circle_photo_object(name));
create policy "circle photos update" on storage.objects
  for update to authenticated
  using (bucket_id = 'circle-photos' and public.owns_circle_photo_object(name))
  with check (bucket_id = 'circle-photos' and public.owns_circle_photo_object(name));
create policy "circle photos delete" on storage.objects
  for delete to authenticated
  using (bucket_id = 'circle-photos' and public.owns_circle_photo_object(name));

commit;

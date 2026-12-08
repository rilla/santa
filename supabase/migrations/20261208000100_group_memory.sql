-- Each draw can carry its own memory: a photo (with an optional label written
-- over it, camcorder style), a caption, and a link to a video. Until now these
-- were baked into the page for one family.
--
-- The photo is stored as a small data URL (the page resizes it before sending)
-- or as an https URL. Keeping it in the table, behind the organizer token,
-- avoids opening a Storage bucket to anonymous uploads.

-- The page only ever goes through the functions below. Production already had
-- the tables closed to the public roles, but by hand: a database rebuilt from
-- the migrations would inherit Supabase's default grants. Say it explicitly.
revoke all on table public.groups, public.participants from anon, authenticated;

alter table public.groups
  add column photo text not null default '',
  add column photo_label text not null default '',
  add column caption text not null default '',
  add column video_url text not null default '';

-- The photo travels separately (group_photo) so the frequent reads stay light.
create or replace function public._group_json(g public.groups) returns json
  language sql stable
  set search_path to 'public'
as $$
  select json_build_object(
    'title', g.title, 'budget', g.budget, 'day', g.day, 'place', g.place,
    'code', g.code, 'drawn', g.drawn_at is not null,
    'has_photo', g.photo <> '', 'photo_label', g.photo_label,
    'caption', g.caption, 'video_url', g.video_url,
    'people', (select coalesce(json_agg(p.name order by p.created_at), '[]'::json)
               from public.participants p where p.group_id = g.id));
$$;

create or replace function public.group_photo(p_code text) returns text
  language sql stable security definer
  set search_path to 'public'
as $$
  select nullif(photo, '') from public.groups where code = p_code;
$$;

create or replace function public.admin_set_memory(p_admin text, p_photo text, p_photo_label text, p_caption text, p_video_url text)
  returns json
  language plpgsql security definer
  set search_path to 'public'
as $$
declare
  ph text := btrim(coalesce(p_photo, ''));
  v text := btrim(coalesce(p_video_url, ''));
begin
  if ph <> '' and not (ph ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' or ph ~ '^https://\S+$') then
    raise exception 'BAD_PHOTO';
  end if;
  if length(ph) > 700000 then raise exception 'PHOTO_TOO_BIG'; end if;
  if v <> '' and (v !~ '^https://\S+$' or length(v) > 500) then raise exception 'BAD_VIDEO'; end if;
  update public.groups
     set photo = ph, video_url = v,
         photo_label = left(btrim(coalesce(p_photo_label, '')), 40),
         caption = left(btrim(coalesce(p_caption, '')), 80)
   where admin_token = p_admin;
  if not found then raise exception 'NO_GROUP'; end if;
  return public.admin_get(p_admin);
end $$;

revoke all on function public.group_photo(text) from public;
grant execute on function public.group_photo(text) to anon, service_role;
revoke all on function public.admin_set_memory(text, text, text, text, text) from public;
grant execute on function public.admin_set_memory(text, text, text, text, text) to anon, service_role;

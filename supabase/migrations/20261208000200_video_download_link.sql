-- The video is watched on YouTube but downloaded from Drive (the original
-- file is too big to stream from there), so the draw keeps both links.

alter table public.groups add column download_url text not null default '';

create or replace function public._group_json(g public.groups) returns json
  language sql stable
  set search_path to 'public'
as $$
  select json_build_object(
    'title', g.title, 'budget', g.budget, 'day', g.day, 'place', g.place,
    'code', g.code, 'drawn', g.drawn_at is not null,
    'has_photo', g.photo <> '', 'photo_label', g.photo_label,
    'caption', g.caption, 'video_url', g.video_url, 'download_url', g.download_url,
    'people', (select coalesce(json_agg(p.name order by p.created_at), '[]'::json)
               from public.participants p where p.group_id = g.id));
$$;

-- One more argument: replace the function rather than leave two versions
-- side by side, which the API could not tell apart.
drop function public.admin_set_memory(text, text, text, text, text);

create function public.admin_set_memory(p_admin text, p_photo text, p_photo_label text, p_caption text, p_video_url text, p_download_url text)
  returns json
  language plpgsql security definer
  set search_path to 'public'
as $$
declare
  ph text := btrim(coalesce(p_photo, ''));
  v text := btrim(coalesce(p_video_url, ''));
  d text := btrim(coalesce(p_download_url, ''));
begin
  if ph <> '' and not (ph ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$' or ph ~ '^https://\S+$') then
    raise exception 'BAD_PHOTO';
  end if;
  if length(ph) > 700000 then raise exception 'PHOTO_TOO_BIG'; end if;
  if v <> '' and (v !~ '^https://\S+$' or length(v) > 500) then raise exception 'BAD_VIDEO'; end if;
  if d <> '' and (d !~ '^https://\S+$' or length(d) > 500) then raise exception 'BAD_VIDEO'; end if;
  update public.groups
     set photo = ph, video_url = v, download_url = d,
         photo_label = left(btrim(coalesce(p_photo_label, '')), 40),
         caption = left(btrim(coalesce(p_caption, '')), 80)
   where admin_token = p_admin;
  if not found then raise exception 'NO_GROUP'; end if;
  return public.admin_get(p_admin);
end $$;

revoke all on function public.admin_set_memory(text, text, text, text, text, text) from public;
grant execute on function public.admin_set_memory(text, text, text, text, text, text) to anon, service_role;

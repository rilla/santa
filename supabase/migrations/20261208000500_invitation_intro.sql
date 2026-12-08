-- A short invitation line for the card WhatsApp shows when the group link is
-- shared ("¡Este año también hay amigo invisible!..."). Set with the other
-- details of the draw.

alter table public.groups add column intro text not null default '';

create or replace function public._group_json(g public.groups) returns json
  language sql stable
  set search_path to 'public'
as $$
  select json_build_object(
    'title', g.title, 'budget', g.budget, 'day', g.day, 'place', g.place, 'intro', g.intro,
    'code', g.code, 'drawn', g.drawn_at is not null,
    'has_photo', g.photo <> '', 'photo_label', g.photo_label,
    'caption', g.caption, 'video_url', g.video_url, 'download_url', g.download_url,
    'people', (select coalesce(json_agg(p.name order by p.created_at), '[]'::json)
               from public.participants p where p.group_id = g.id),
    'free', (select coalesce(json_agg(p.name order by p.created_at), '[]'::json)
             from public.participants p where p.group_id = g.id and p.claimed_at is null));
$$;

-- One more argument, with a default so a page that does not send it yet keeps working.
drop function public.admin_update(text, text, text, date, text);

create function public.admin_update(p_admin text, p_title text, p_budget text, p_day date, p_place text, p_intro text default null)
  returns json
  language plpgsql security definer
  set search_path to 'public'
as $$
begin
  update public.groups set title = left(btrim(coalesce(p_title, '')), 60), budget = left(btrim(coalesce(p_budget, '')), 30),
    day = p_day, place = left(btrim(coalesce(p_place, '')), 80),
    intro = case when p_intro is null then intro else left(btrim(p_intro), 160) end
  where admin_token = p_admin;
  if not found then raise exception 'NO_GROUP'; end if;
  return public.admin_get(p_admin);
end $$;

revoke all on function public.admin_update(text, text, text, date, text, text) from public;
grant execute on function public.admin_update(text, text, text, date, text, text) to anon, service_role;

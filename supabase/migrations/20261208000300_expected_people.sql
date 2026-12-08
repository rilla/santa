-- The organizer now writes down who takes part, and each person picks their
-- own name from that list instead of typing it (no typos, no duplicates, no
-- strangers). A participant row exists from the moment the organizer adds the
-- name; claimed_at says whether that person has picked it yet.
--
-- Everyone on the list is in the draw, picked or not: someone who is slow to
-- open the link should not hold up the family. But after the draw a free name
-- would be an open envelope for anyone holding the group link, so picking
-- closes then: latecomers get their personal link from the organizer.

alter table public.participants add column claimed_at timestamptz;
-- The list keeps the order the organizer typed. Names added together share one
-- transaction, and now() is the same for all of them; the clock is not.
alter table public.participants alter column created_at set default clock_timestamp();
update public.participants set claimed_at = created_at;  -- whoever joined before had picked themselves

-- people: every name on the list (as before). free: the names nobody has picked yet.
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
               from public.participants p where p.group_id = g.id),
    'free', (select coalesce(json_agg(p.name order by p.created_at), '[]'::json)
             from public.participants p where p.group_id = g.id and p.claimed_at is null));
$$;

create or replace function public.admin_get(p_admin text) returns json
  language plpgsql security definer
  set search_path to 'public'
as $$
declare g public.groups;
begin
  select * into g from public.groups where admin_token = p_admin;
  if not found then return null; end if;
  return json_build_object('group', public._group_json(g),
    'people', (select coalesce(json_agg(json_build_object('id', p.id, 'name', p.name, 'token', p.token,
                 'has_hints', p.hints <> '', 'claimed', p.claimed_at is not null) order by p.created_at), '[]'::json)
               from public.participants p where p.group_id = g.id));
end $$;

-- Add names to the list. Changing who takes part after the draw undoes it,
-- the same as removing someone already did.
create function public.admin_add(p_admin text, p_names text[]) returns json
  language plpgsql security definer
  set search_path to 'public', 'extensions'
as $$
declare g public.groups; raw text; n text;
begin
  select * into g from public.groups where admin_token = p_admin for update;
  if not found then raise exception 'NO_GROUP'; end if;
  foreach raw in array coalesce(p_names, '{}') loop
    n := btrim(regexp_replace(coalesce(raw, ''), '\s+', ' ', 'g'));
    continue when n = '';
    if length(n) > 40 then raise exception 'BAD_NAME'; end if;
    if (select count(*) from public.participants where group_id = g.id) >= 60 then raise exception 'FULL'; end if;
    begin
      insert into public.participants (group_id, token, name) values (g.id, encode(gen_random_bytes(16), 'hex'), n);
    exception when unique_violation then raise exception 'NAME_TAKEN';
    end;
  end loop;
  if g.drawn_at is not null then return public.admin_undo(p_admin); end if;
  return public.admin_get(p_admin);
end $$;

-- Someone picked a name that is not theirs: free it again. The link they got
-- stops working, so the wrong person cannot keep reading that envelope.
create function public.admin_release(p_admin text, p_id uuid) returns json
  language plpgsql security definer
  set search_path to 'public', 'extensions'
as $$
declare g public.groups;
begin
  select * into g from public.groups where admin_token = p_admin;
  if not found then raise exception 'NO_GROUP'; end if;
  update public.participants
     set claimed_at = null, hints = '', token = encode(gen_random_bytes(16), 'hex')
   where id = p_id and group_id = g.id;
  return public.admin_get(p_admin);
end $$;

-- Picking your name replaces typing it. Only before the draw (see above).
create function public.claim(p_code text, p_name text, p_hints text) returns json
  language plpgsql security definer
  set search_path to 'public'
as $$
declare g public.groups; p public.participants;
begin
  select * into g from public.groups where code = p_code;
  if not found then raise exception 'NO_GROUP'; end if;
  if g.drawn_at is not null then raise exception 'ALREADY_DRAWN'; end if;
  select * into p from public.participants where group_id = g.id and name = p_name for update;
  if not found then raise exception 'NOT_ON_LIST'; end if;
  if p.claimed_at is not null then raise exception 'ALREADY_CLAIMED'; end if;
  update public.participants set claimed_at = now(), hints = left(btrim(coalesce(p_hints, '')), 500) where id = p.id;
  return json_build_object('token', p.token);
end $$;

-- A personal link the organizer sent by hand counts as having picked the name.
create or replace function public.me(p_token text) returns json
  language plpgsql security definer
  set search_path to 'public'
as $$
declare p public.participants; g public.groups; r public.participants;
begin
  update public.participants set claimed_at = coalesce(claimed_at, now()) where token = p_token returning * into p;
  if not found then return null; end if;
  select * into g from public.groups where id = p.group_id;
  if p.gives_to is not null then select * into r from public.participants where id = p.gives_to; end if;
  return json_build_object('name', p.name, 'hints', p.hints, 'group', public._group_json(g),
    'receiver', case when g.drawn_at is not null and r.id is not null
                     then json_build_object('name', r.name, 'hints', r.hints) end);
end $$;

-- Typing your own name is gone.
drop function public.join_group(text, text, text);

revoke all on function public.admin_add(text, text[]) from public;
grant execute on function public.admin_add(text, text[]) to anon, service_role;
revoke all on function public.admin_release(text, uuid) from public;
grant execute on function public.admin_release(text, uuid) to anon, service_role;
revoke all on function public.claim(text, text, text) from public;
grant execute on function public.claim(text, text, text) to anon, service_role;

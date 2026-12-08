-- Two holes in picking a name:
-- * Picking at the very moment of the draw could slip in after it (the draw
--   check read the group without waiting for the draw to commit), leaving a
--   name that anyone with the group link could open. Now picking waits for
--   any draw in progress and then sees it.
-- * Picking handed back the token the organizer may already have sent that
--   person with "Su enlace": two people would hold the same envelope. Now
--   picking issues a fresh token; the earlier link stops working, which shows.

create or replace function public.claim(p_code text, p_name text, p_hints text) returns json
  language plpgsql security definer
  set search_path to 'public', 'extensions'
as $$
declare g public.groups; p public.participants; t text := encode(gen_random_bytes(16), 'hex');
begin
  select * into g from public.groups where code = p_code for share;
  if not found then raise exception 'NO_GROUP'; end if;
  if g.drawn_at is not null then raise exception 'ALREADY_DRAWN'; end if;
  select * into p from public.participants where group_id = g.id and name = p_name for update;
  if not found then raise exception 'NOT_ON_LIST'; end if;
  if p.claimed_at is not null then raise exception 'ALREADY_CLAIMED'; end if;
  update public.participants
     set claimed_at = now(), token = t, hints = left(btrim(coalesce(p_hints, '')), 500)
   where id = p.id;
  return json_build_object('token', t);
end $$;

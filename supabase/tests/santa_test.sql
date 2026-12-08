-- Run with: supabase test db
-- Everything runs as the anon role, the same one the page uses.
begin;
create extension if not exists pgtap with schema extensions;
select plan(32);

-- Helpers kept in a temp table: the tokens each step hands back
create temp table t (k text primary key, v text);
grant all on t to anon;
set local role anon;

-- The tables themselves are closed to the public key
select throws_ok($$ select * from public.groups $$, '42501', null, 'anon cannot read groups');
select throws_ok($$ select * from public.participants $$, '42501', null, 'anon cannot read participants');

-- Creating and joining
with c as (select (public.create_group('Navidad', '30 €', '2026-12-24', 'Casa de la abuela'))::jsonb j)
insert into t select 'g', j ->> 'code' from c union all select 'a', j ->> 'admin' from c;

select is((public.group_public((select v from t where k = 'g')))::jsonb ->> 'title', 'Navidad', 'group_public shows the title');
select is(public.group_public('nope')::jsonb, null, 'unknown code gives null');

insert into t select 'p' || n, (public.join_group((select v from t where k = 'g'), n, 'pistas de ' || n))::jsonb ->> 'token'
  from unnest(array['Marta', 'Pepe', 'Abuela']) n;
select is(json_array_length((public.group_public((select v from t where k = 'g')))->'people'), 3, 'three people joined');
select throws_ok($$ select public.join_group((select v from t where k = 'g'), 'marta', '') $$, 'P0001', 'NAME_TAKEN', 'names are unique, ignoring case');
select throws_ok($$ select public.join_group((select v from t where k = 'g'), '   ', '') $$, 'P0001', 'BAD_NAME', 'blank names are refused');
select throws_ok($$ select public.join_group('nope', 'Luis', '') $$, 'P0001', 'NO_GROUP', 'joining an unknown draw fails');

-- Personal page before the draw
select is((public.me((select v from t where k = 'pMarta')))::jsonb ->> 'name', 'Marta', 'me knows who you are');
select is((public.me((select v from t where k = 'pMarta')))::jsonb -> 'receiver', 'null'::jsonb, 'no receiver before the draw');
select lives_ok($$ select public.set_my_hints((select v from t where k = 'pMarta'), 'libros') $$, 'hints can be changed');
select throws_ok($$ select public.set_my_hints('nope', 'x') $$, 'P0001', 'NO_PERSON', 'hints need a valid token');

-- Organizer
select is(public.admin_get('nope')::jsonb, null, 'a wrong organizer token gives nothing');
select throws_ok($$ select public.admin_draw('nope') $$, 'P0001', 'NO_GROUP', 'a wrong organizer token cannot draw');
select is((public.admin_draw((select v from t where k = 'a')))::jsonb #>> '{group,drawn}', 'true', 'the organizer can draw');

-- After the draw: everyone gives to someone else, and everyone receives exactly once
create temp table pairs as
  select (select v from t where k = 'p' || n) tok, n giver,
         (public.me((select v from t where k = 'p' || n)))::jsonb #>> '{receiver,name}' receiver
    from unnest(array['Marta', 'Pepe', 'Abuela']) n;
select is((select count(*) from pairs where receiver is null)::int, 0, 'everyone has someone');
select is((select count(*) from pairs where receiver = giver)::int, 0, 'nobody gets themselves');
select is((select count(distinct receiver) from pairs)::int, 3, 'nobody is given twice');
select throws_ok($$ select public.join_group((select v from t where k = 'g'), 'Luis', '') $$, 'P0001', 'ALREADY_DRAWN', 'no joining after the draw');

select is((public.admin_undo((select v from t where k = 'a')))::jsonb #>> '{group,drawn}', 'false', 'the draw can be undone');
select is((public.me((select v from t where k = 'pMarta')))::jsonb -> 'receiver', 'null'::jsonb, 'undoing clears the envelopes');

-- The memory: photo, label, caption and video
select is((public.group_public((select v from t where k = 'g')))::jsonb ->> 'has_photo', 'false', 'no photo by default');
select is(public.group_photo((select v from t where k = 'g')), null, 'group_photo is null without a photo');
select lives_ok($$ select public.admin_set_memory((select v from t where k = 'a'), 'data:image/jpeg;base64,AAAA', 'Primera Estrofa', 'Una Canción de Navidad · 1993', 'https://youtu.be/x', 'https://drive.google.com/uc?export=download&id=x') $$, 'the organizer sets the memory');
select is((public.group_public((select v from t where k = 'g')))::jsonb ->> 'video_url', 'https://youtu.be/x', 'the link to watch is public');
select is((public.group_public((select v from t where k = 'g')))::jsonb ->> 'download_url', 'https://drive.google.com/uc?export=download&id=x', 'the link to download is kept apart');
select is((public.group_public((select v from t where k = 'g')))::jsonb ->> 'caption', 'Una Canción de Navidad · 1993', 'the caption is public');
select is(public.group_photo((select v from t where k = 'g')), 'data:image/jpeg;base64,AAAA', 'the photo comes back');
select throws_ok($$ select public.admin_set_memory((select v from t where k = 'a'), 'javascript:alert(1)', '', '', '', '') $$, 'P0001', 'BAD_PHOTO', 'only images or https photos');
select throws_ok($$ select public.admin_set_memory((select v from t where k = 'a'), '', '', '', 'http://insecure', '') $$, 'P0001', 'BAD_VIDEO', 'only https videos');
select throws_ok($$ select public.admin_set_memory((select v from t where k = 'a'), '', '', '', '', 'ftp://x') $$, 'P0001', 'BAD_VIDEO', 'only https downloads');
select throws_ok($$ select public.admin_set_memory('nope', '', '', '', '', '') $$, 'P0001', 'NO_GROUP', 'only the organizer sets the memory');

select * from finish();
rollback;

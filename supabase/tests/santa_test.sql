-- Run with: supabase test db
-- Everything runs as the anon role, the same one the page uses.
begin;
create extension if not exists pgtap with schema extensions;
select plan(44);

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

-- The organizer writes the list; people pick their own name from it
select is((public.admin_add((select v from t where k = 'a'), array['Marta', ' Pepe ', 'Abuela', '']))::jsonb -> 'people' -> 1 ->> 'name', 'Pepe', 'names are added, trimmed, blanks skipped');
select is((public.group_public((select v from t where k = 'g')))::jsonb -> 'free', '["Marta", "Pepe", "Abuela"]'::jsonb, 'the list keeps the typed order, and nobody has picked yet');
select throws_ok($$ select public.admin_add((select v from t where k = 'a'), array['marta']) $$, 'P0001', 'NAME_TAKEN', 'names are unique, ignoring case');
select throws_ok($$ select public.admin_add((select v from t where k = 'a'), array[repeat('x', 41)]) $$, 'P0001', 'BAD_NAME', 'names are short');
select throws_ok($$ select public.admin_add('nope', array['Luis']) $$, 'P0001', 'NO_GROUP', 'only the organizer adds names');

insert into t select 'sentMarta', x ->> 'token' from json_array_elements((public.admin_get((select v from t where k = 'a')))->'people') x where x ->> 'name' = 'Marta';
insert into t select 'pMarta', (public.claim((select v from t where k = 'g'), 'Marta', 'libros'))::jsonb ->> 'token';
select is(public.me((select v from t where k = 'sentMarta'))::jsonb, null, 'picking a name gives a new link: one the organizer sent earlier stops working');
select is((public.group_public((select v from t where k = 'g')))::jsonb -> 'free', '["Pepe", "Abuela"]'::jsonb, 'a picked name leaves the free list');
select throws_ok($$ select public.claim((select v from t where k = 'g'), 'Marta', '') $$, 'P0001', 'ALREADY_CLAIMED', 'a name can only be picked once');
select throws_ok($$ select public.claim((select v from t where k = 'g'), 'Luis', '') $$, 'P0001', 'NOT_ON_LIST', 'only names on the list');
select throws_ok($$ select public.claim('nope', 'Pepe', '') $$, 'P0001', 'NO_GROUP', 'picking in an unknown draw fails');

-- Personal page before the draw
select is((public.me((select v from t where k = 'pMarta')))::jsonb ->> 'hints', 'libros', 'me knows who you are and your hints');
select is((public.me((select v from t where k = 'pMarta')))::jsonb -> 'receiver', 'null'::jsonb, 'no receiver before the draw');
select lives_ok($$ select public.set_my_hints((select v from t where k = 'pMarta'), 'libros y chocolate') $$, 'hints can be changed');
select throws_ok($$ select public.set_my_hints('nope', 'x') $$, 'P0001', 'NO_PERSON', 'hints need a valid token');

-- Organizer
select is(public.admin_get('nope')::jsonb, null, 'a wrong organizer token gives nothing');
select throws_ok($$ select public.admin_draw('nope') $$, 'P0001', 'NO_GROUP', 'a wrong organizer token cannot draw');
select is((public.admin_draw((select v from t where k = 'a')))::jsonb #>> '{group,drawn}', 'true', 'the organizer can draw with names still unpicked');

-- After the draw a free name is not an open envelope: picking is closed,
-- latecomers get the personal link the organizer sends them
select throws_ok($$ select public.claim((select v from t where k = 'g'), 'Pepe', '') $$, 'P0001', 'ALREADY_DRAWN', 'no picking names after the draw');
insert into t select 'p' || (x ->> 'name'), x ->> 'token'
  from json_array_elements((public.admin_get((select v from t where k = 'a')))->'people') x where x ->> 'name' in ('Pepe', 'Abuela');
create temp table pairs as
  select n giver, (public.me((select v from t where k = 'p' || n)))::jsonb #>> '{receiver,name}' receiver
    from unnest(array['Marta', 'Pepe', 'Abuela']) n;
select is((public.group_public((select v from t where k = 'g')))::jsonb -> 'free', '[]'::jsonb, 'opening the link the organizer sent counts as picking the name');
select is((select count(*) from pairs where receiver is null)::int, 0, 'everyone has someone, also those who had not picked');
select is((select count(*) from pairs where receiver = giver)::int, 0, 'nobody gets themselves');
select is((select count(distinct receiver) from pairs)::int, 3, 'nobody is given twice');

-- A wrong pick is released: the name is free again and the old link stops working
select is((public.admin_release((select v from t where k = 'a'), (select (x ->> 'id')::uuid from json_array_elements((public.admin_get((select v from t where k = 'a')))->'people') x where x ->> 'name' = 'Pepe')))::jsonb #>> '{group,free}', '["Pepe"]', 'release frees the name');
select is(public.me((select v from t where k = 'pPepe'))::jsonb, null, 'the released link no longer opens the envelope');

select is((public.admin_add((select v from t where k = 'a'), array['Luis']))::jsonb #>> '{group,drawn}', 'false', 'adding someone after the draw undoes it');
select is((public.me((select v from t where k = 'pMarta')))::jsonb -> 'receiver', 'null'::jsonb, 'undoing clears the envelopes');

-- The invitation line for the WhatsApp card
select is((public.admin_update((select v from t where k = 'a'), 'Navidad', '30 €', '2026-12-24', 'Casa de la abuela', '¡Este año también hay amigo invisible!'))::jsonb #>> '{group,intro}', '¡Este año también hay amigo invisible!', 'the organizer sets the invitation line');
select is((public.admin_update((select v from t where k = 'a'), 'Navidad', '30 €', '2026-12-24', 'Casa de la abuela'))::jsonb #>> '{group,intro}', '¡Este año también hay amigo invisible!', 'leaving it out keeps it');
select is((public.group_public((select v from t where k = 'g')))::jsonb ->> 'intro', '¡Este año también hay amigo invisible!', 'the invitation line is public');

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




SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;


CREATE SCHEMA IF NOT EXISTS "public";


ALTER SCHEMA "public" OWNER TO "pg_database_owner";


COMMENT ON SCHEMA "public" IS 'standard public schema';


SET default_tablespace = '';

SET default_table_access_method = "heap";


CREATE TABLE IF NOT EXISTS "public"."groups" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "code" "text" NOT NULL,
    "admin_token" "text" NOT NULL,
    "title" "text" DEFAULT ''::"text" NOT NULL,
    "budget" "text" DEFAULT ''::"text" NOT NULL,
    "day" "date",
    "place" "text" DEFAULT ''::"text" NOT NULL,
    "drawn_at" timestamp with time zone,
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."groups" OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."_group_json"("g" "public"."groups") RETURNS json
    LANGUAGE "sql" STABLE
    SET "search_path" TO 'public'
    AS $$
  select json_build_object(
    'title', g.title, 'budget', g.budget, 'day', g.day, 'place', g.place,
    'code', g.code, 'drawn', g.drawn_at is not null,
    'people', (select coalesce(json_agg(p.name order by p.created_at), '[]'::json)
               from public.participants p where p.group_id = g.id));
$$;


ALTER FUNCTION "public"."_group_json"("g" "public"."groups") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."admin_draw"("p_admin" "text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare g public.groups; ids uuid[]; n int;
begin
  select * into g from public.groups where admin_token = p_admin for update;
  if not found then raise exception 'NO_GROUP'; end if;
  select array_agg(id order by random()) into ids from public.participants where group_id = g.id;
  n := coalesce(array_length(ids, 1), 0);
  if n < 3 then raise exception 'TOO_FEW'; end if;
  update public.participants set gives_to = null where group_id = g.id;
  for i in 1..n loop
    update public.participants set gives_to = ids[(i % n) + 1] where id = ids[i];
  end loop;
  update public.groups set drawn_at = now() where id = g.id;
  return public.admin_get(p_admin);
end $$;


ALTER FUNCTION "public"."admin_draw"("p_admin" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."admin_get"("p_admin" "text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare g public.groups;
begin
  select * into g from public.groups where admin_token = p_admin;
  if not found then return null; end if;
  return json_build_object('group', public._group_json(g),
    'people', (select coalesce(json_agg(json_build_object('id', p.id, 'name', p.name, 'token', p.token,
                 'has_hints', p.hints <> '') order by p.created_at), '[]'::json)
               from public.participants p where p.group_id = g.id));
end $$;


ALTER FUNCTION "public"."admin_get"("p_admin" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."admin_remove"("p_admin" "text", "p_id" "uuid") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare g public.groups;
begin
  select * into g from public.groups where admin_token = p_admin;
  if not found then raise exception 'NO_GROUP'; end if;
  delete from public.participants where id = p_id and group_id = g.id;
  if g.drawn_at is not null then return public.admin_undo(p_admin); end if;
  return public.admin_get(p_admin);
end $$;


ALTER FUNCTION "public"."admin_remove"("p_admin" "text", "p_id" "uuid") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."admin_undo"("p_admin" "text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare g public.groups;
begin
  select * into g from public.groups where admin_token = p_admin;
  if not found then raise exception 'NO_GROUP'; end if;
  update public.participants set gives_to = null where group_id = g.id;
  update public.groups set drawn_at = null where id = g.id;
  return public.admin_get(p_admin);
end $$;


ALTER FUNCTION "public"."admin_undo"("p_admin" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."admin_update"("p_admin" "text", "p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  update public.groups set title = left(btrim(coalesce(p_title, '')), 60), budget = left(btrim(coalesce(p_budget, '')), 30),
    day = p_day, place = left(btrim(coalesce(p_place, '')), 80)
  where admin_token = p_admin;
  if not found then raise exception 'NO_GROUP'; end if;
  return public.admin_get(p_admin);
end $$;


ALTER FUNCTION "public"."admin_update"("p_admin" "text", "p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."create_group"("p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'extensions'
    AS $$
declare g public.groups;
begin
  insert into public.groups (code, admin_token, title, budget, day, place)
  values (encode(gen_random_bytes(6), 'hex'), encode(gen_random_bytes(16), 'hex'),
          left(btrim(coalesce(p_title, '')), 60), left(btrim(coalesce(p_budget, '')), 30), p_day, left(btrim(coalesce(p_place, '')), 80))
  returning * into g;
  return json_build_object('code', g.code, 'admin', g.admin_token);
end $$;


ALTER FUNCTION "public"."create_group"("p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."group_public"("p_code" "text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare g public.groups;
begin
  select * into g from public.groups where code = p_code;
  if not found then return null; end if;
  return public._group_json(g);
end $$;


ALTER FUNCTION "public"."group_public"("p_code" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."join_group"("p_code" "text", "p_name" "text", "p_hints" "text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public', 'extensions'
    AS $$
declare g public.groups; t text; n text := btrim(regexp_replace(coalesce(p_name, ''), '\s+', ' ', 'g'));
begin
  select * into g from public.groups where code = p_code;
  if not found then raise exception 'NO_GROUP'; end if;
  if g.drawn_at is not null then raise exception 'ALREADY_DRAWN'; end if;
  if length(n) < 1 or length(n) > 40 then raise exception 'BAD_NAME'; end if;
  if (select count(*) from public.participants where group_id = g.id) >= 60 then raise exception 'FULL'; end if;
  t := encode(gen_random_bytes(16), 'hex');
  begin
    insert into public.participants (group_id, token, name, hints)
    values (g.id, t, n, left(btrim(coalesce(p_hints, '')), 500));
  exception when unique_violation then raise exception 'NAME_TAKEN';
  end;
  return json_build_object('token', t);
end $$;


ALTER FUNCTION "public"."join_group"("p_code" "text", "p_name" "text", "p_hints" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."me"("p_token" "text") RETURNS json
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
declare p public.participants; g public.groups; r public.participants;
begin
  select * into p from public.participants where token = p_token;
  if not found then return null; end if;
  select * into g from public.groups where id = p.group_id;
  if p.gives_to is not null then select * into r from public.participants where id = p.gives_to; end if;
  return json_build_object('name', p.name, 'hints', p.hints, 'group', public._group_json(g),
    'receiver', case when g.drawn_at is not null and r.id is not null
                     then json_build_object('name', r.name, 'hints', r.hints) end);
end $$;


ALTER FUNCTION "public"."me"("p_token" "text") OWNER TO "postgres";


CREATE OR REPLACE FUNCTION "public"."set_my_hints"("p_token" "text", "p_hints" "text") RETURNS "void"
    LANGUAGE "plpgsql" SECURITY DEFINER
    SET "search_path" TO 'public'
    AS $$
begin
  update public.participants set hints = left(btrim(coalesce(p_hints, '')), 500) where token = p_token;
  if not found then raise exception 'NO_PERSON'; end if;
end $$;


ALTER FUNCTION "public"."set_my_hints"("p_token" "text", "p_hints" "text") OWNER TO "postgres";


CREATE TABLE IF NOT EXISTS "public"."participants" (
    "id" "uuid" DEFAULT "gen_random_uuid"() NOT NULL,
    "group_id" "uuid" NOT NULL,
    "token" "text" NOT NULL,
    "name" "text" NOT NULL,
    "hints" "text" DEFAULT ''::"text" NOT NULL,
    "gives_to" "uuid",
    "created_at" timestamp with time zone DEFAULT "now"() NOT NULL
);


ALTER TABLE "public"."participants" OWNER TO "postgres";


ALTER TABLE ONLY "public"."groups"
    ADD CONSTRAINT "groups_admin_token_key" UNIQUE ("admin_token");



ALTER TABLE ONLY "public"."groups"
    ADD CONSTRAINT "groups_code_key" UNIQUE ("code");



ALTER TABLE ONLY "public"."groups"
    ADD CONSTRAINT "groups_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."participants"
    ADD CONSTRAINT "participants_pkey" PRIMARY KEY ("id");



ALTER TABLE ONLY "public"."participants"
    ADD CONSTRAINT "participants_token_key" UNIQUE ("token");



CREATE UNIQUE INDEX "participants_name_uq" ON "public"."participants" USING "btree" ("group_id", "lower"("name"));



ALTER TABLE ONLY "public"."participants"
    ADD CONSTRAINT "participants_gives_to_fkey" FOREIGN KEY ("gives_to") REFERENCES "public"."participants"("id") ON DELETE SET NULL;



ALTER TABLE ONLY "public"."participants"
    ADD CONSTRAINT "participants_group_id_fkey" FOREIGN KEY ("group_id") REFERENCES "public"."groups"("id") ON DELETE CASCADE;



ALTER TABLE "public"."groups" ENABLE ROW LEVEL SECURITY;


ALTER TABLE "public"."participants" ENABLE ROW LEVEL SECURITY;


GRANT USAGE ON SCHEMA "public" TO "postgres";
GRANT USAGE ON SCHEMA "public" TO "anon";
GRANT USAGE ON SCHEMA "public" TO "authenticated";
GRANT USAGE ON SCHEMA "public" TO "service_role";



GRANT ALL ON TABLE "public"."groups" TO "service_role";



REVOKE ALL ON FUNCTION "public"."_group_json"("g" "public"."groups") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."_group_json"("g" "public"."groups") TO "service_role";



REVOKE ALL ON FUNCTION "public"."admin_draw"("p_admin" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."admin_draw"("p_admin" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."admin_draw"("p_admin" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."admin_get"("p_admin" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."admin_get"("p_admin" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."admin_get"("p_admin" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."admin_remove"("p_admin" "text", "p_id" "uuid") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."admin_remove"("p_admin" "text", "p_id" "uuid") TO "anon";
GRANT ALL ON FUNCTION "public"."admin_remove"("p_admin" "text", "p_id" "uuid") TO "service_role";



REVOKE ALL ON FUNCTION "public"."admin_undo"("p_admin" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."admin_undo"("p_admin" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."admin_undo"("p_admin" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."admin_update"("p_admin" "text", "p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."admin_update"("p_admin" "text", "p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."admin_update"("p_admin" "text", "p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."create_group"("p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."create_group"("p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."create_group"("p_title" "text", "p_budget" "text", "p_day" "date", "p_place" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."group_public"("p_code" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."group_public"("p_code" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."group_public"("p_code" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."join_group"("p_code" "text", "p_name" "text", "p_hints" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."join_group"("p_code" "text", "p_name" "text", "p_hints" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."join_group"("p_code" "text", "p_name" "text", "p_hints" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."me"("p_token" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."me"("p_token" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."me"("p_token" "text") TO "service_role";



REVOKE ALL ON FUNCTION "public"."set_my_hints"("p_token" "text", "p_hints" "text") FROM PUBLIC;
GRANT ALL ON FUNCTION "public"."set_my_hints"("p_token" "text", "p_hints" "text") TO "anon";
GRANT ALL ON FUNCTION "public"."set_my_hints"("p_token" "text", "p_hints" "text") TO "service_role";



GRANT ALL ON TABLE "public"."participants" TO "service_role";



ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON SEQUENCES TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON FUNCTIONS TO "service_role";






ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "postgres";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "anon";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "authenticated";
ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT ALL ON TABLES TO "service_role";








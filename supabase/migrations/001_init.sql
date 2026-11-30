-- Memoire V1 : schéma, fonctions d'accès, règles RLS
-- Rôles : etudiant, enseignant, admin

create extension if not exists pgcrypto;

-- ---------- Profils ----------
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text default '',
  role text not null default 'etudiant' check (role in ('etudiant','enseignant','admin')),
  active boolean not null default false,
  ai_budget_usd numeric(10,4) not null default 1.00,
  created_at timestamptz not null default now()
);

-- ---------- Invitations (adresses hors EDM, enseignants) ----------
create table public.invitations (
  email text primary key,
  role text not null default 'etudiant' check (role in ('etudiant','enseignant','admin')),
  invited_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  used_at timestamptz
);

-- ---------- Suivi : un étudiant peut avoir plusieurs enseignants ----------
create table public.supervisions (
  student_id uuid not null references public.profiles(id) on delete cascade,
  teacher_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (student_id, teacher_id),
  check (student_id <> teacher_id)
);

-- ---------- Mémoire : un par étudiant et par année universitaire ----------
create table public.memoires (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.profiles(id) on delete cascade,
  year int not null,                       -- année de rentrée (2026 = 2026-2027)
  title text not null default '',
  problematique text not null default '',
  workspace jsonb not null default '{}'::jsonb,   -- concepts, requêtes, auteurs, axes, réglages
  plan_draft text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_id, year)
);

-- ---------- Versions de la problématique ----------
create table public.problem_versions (
  id uuid primary key default gen_random_uuid(),
  memoire_id uuid not null references public.memoires(id) on delete cascade,
  title text not null default '',
  problematique text not null default '',
  note text default '',
  created_at timestamptz not null default now()
);

-- ---------- Références du corpus ----------
create table public.refs (
  id uuid primary key default gen_random_uuid(),
  memoire_id uuid not null references public.memoires(id) on delete cascade,
  key text not null,                       -- DOI ou titre normalisé
  doi text default '',
  title text not null,
  authors text[] not null default '{}',
  year int,
  venue text default '',
  abstract text default '',
  url text default '',
  sources text[] not null default '{}',
  via text default '',
  cited int,
  pre_score numeric default 0,
  ai_verdict text check (ai_verdict in ('lire','survoler','ecarter')),
  ai_score int,
  ai_resume text default '',
  ai_apport text default '',
  ai_axe text default '',
  ai_model text default '',
  ai_auto boolean not null default false,  -- classement sans IA
  student_status text not null default 'a_trier' check (student_status in ('a_trier','a_lire','lu','retenu','ecarte')),
  student_note text default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (memoire_id, key)
);

-- ---------- Historique des recherches ----------
create table public.searches (
  id uuid primary key default gen_random_uuid(),
  memoire_id uuid not null references public.memoires(id) on delete cascade,
  queries jsonb not null default '{}'::jsonb,
  counts jsonb not null default '{}'::jsonb,
  total int not null default 0,
  relevant int not null default 0,
  created_at timestamptz not null default now()
);

-- ---------- Commentaires (enseignants, étudiant) ----------
create table public.comments (
  id uuid primary key default gen_random_uuid(),
  memoire_id uuid not null references public.memoires(id) on delete cascade,
  author_id uuid not null references public.profiles(id) on delete cascade,
  target_type text not null default 'memoire' check (target_type in ('memoire','version','ref','plan')),
  target_id uuid,
  body text not null check (length(body) between 1 and 5000),
  resolved boolean not null default false,
  created_at timestamptz not null default now()
);

-- ---------- Jalons (validation par un enseignant) ----------
create table public.milestones (
  memoire_id uuid not null references public.memoires(id) on delete cascade,
  kind text not null check (kind in ('problematique','corpus','plan')),
  validated_by uuid references public.profiles(id) on delete set null,
  validated_at timestamptz not null default now(),
  note text default '',
  primary key (memoire_id, kind)
);

-- ---------- Consommation IA (écrite uniquement par la fonction serveur) ----------
create table public.ai_usage (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  memoire_id uuid references public.memoires(id) on delete set null,
  task text not null,
  model text not null,
  input_tokens int not null default 0,
  output_tokens int not null default 0,
  cost_usd numeric(12,6) not null default 0,
  created_at timestamptz not null default now()
);

-- ---------- Journal d'activité ----------
create table public.activity (
  id bigint generated always as identity primary key,
  memoire_id uuid not null references public.memoires(id) on delete cascade,
  actor_id uuid references public.profiles(id) on delete set null,
  kind text not null,
  detail jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index on public.refs (memoire_id);
create index on public.problem_versions (memoire_id, created_at desc);
create index on public.comments (memoire_id, created_at desc);
create index on public.ai_usage (user_id, created_at);
create index on public.activity (memoire_id, created_at desc);
create index on public.supervisions (teacher_id);
create index on public.memoires (student_id);

-- ---------- Fonctions d'accès (security definer, chemin fixé) ----------
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'admin' and active);
$$;

create or replace function public.is_active() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and active);
$$;

create or replace function public.teaches(student uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from supervisions s join profiles p on p.id = s.teacher_id
    where s.student_id = student and s.teacher_id = auth.uid() and p.active);
$$;

create or replace function public.owns_memoire(mid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from memoires m join profiles p on p.id = m.student_id
                 where m.id = mid and m.student_id = auth.uid() and p.active);
$$;

create or replace function public.can_read_memoire(mid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_admin() or public.owns_memoire(mid)
      or exists (select 1 from memoires m where m.id = mid and public.teaches(m.student_id));
$$;

create or replace function public.can_supervise_memoire(mid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_admin()
      or exists (select 1 from memoires m where m.id = mid and public.teaches(m.student_id));
$$;

-- ---------- Création automatique du profil ----------
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare inv record; edm boolean;
begin
  edm := lower(new.email) like '%@ecole-edm.fr';
  select * into inv from invitations where lower(email) = lower(new.email);
  insert into profiles (id, email, full_name, role, active)
  values (new.id, lower(new.email),
          coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', ''),
          coalesce(inv.role, 'etudiant'),
          edm or inv.email is not null);
  if inv.email is not null then
    update invitations set used_at = now() where email = inv.email;
  end if;
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
for each row execute function public.handle_new_user();

-- Un utilisateur ne peut pas changer lui-même son rôle, son activation ou son budget
create or replace function public.protect_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() and auth.uid() is not null then
    new.role := old.role; new.active := old.active;
    new.ai_budget_usd := old.ai_budget_usd; new.email := old.email;
  end if;
  return new;
end $$;
create trigger profiles_protect before update on public.profiles
for each row execute function public.protect_profile();

create or replace function public.touch_updated() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;
create trigger memoires_touch before update on public.memoires for each row execute function public.touch_updated();
create trigger refs_touch before update on public.refs for each row execute function public.touch_updated();

-- ---------- RLS ----------
alter table public.profiles enable row level security;
alter table public.invitations enable row level security;
alter table public.supervisions enable row level security;
alter table public.memoires enable row level security;
alter table public.problem_versions enable row level security;
alter table public.refs enable row level security;
alter table public.searches enable row level security;
alter table public.comments enable row level security;
alter table public.milestones enable row level security;
alter table public.ai_usage enable row level security;
alter table public.activity enable row level security;

-- profils : soi-même, ses étudiants, ses enseignants, admin
create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or public.is_admin() or public.teaches(id)
  or exists (select 1 from supervisions s where s.student_id = auth.uid() and s.teacher_id = profiles.id));
create policy profiles_update_self on public.profiles for update to authenticated
  using (id = auth.uid() or public.is_admin()) with check (id = auth.uid() or public.is_admin());
create policy profiles_admin_delete on public.profiles for delete to authenticated using (public.is_admin());

create policy invitations_admin on public.invitations for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy supervisions_select on public.supervisions for select to authenticated
  using (public.is_admin() or student_id = auth.uid() or teacher_id = auth.uid());
create policy supervisions_admin on public.supervisions for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create policy memoires_select on public.memoires for select to authenticated using (public.can_read_memoire(id));
create policy memoires_insert on public.memoires for insert to authenticated
  with check ((student_id = auth.uid() and public.is_active()) or public.is_admin());
create policy memoires_update on public.memoires for update to authenticated
  using (public.owns_memoire(id) or public.is_admin()) with check (public.owns_memoire(id) or public.is_admin());
create policy memoires_delete on public.memoires for delete to authenticated using (public.is_admin());

-- tables rattachées au mémoire : l'étudiant écrit, l'enseignant lit, l'admin fait tout
create policy pv_select on public.problem_versions for select to authenticated using (public.can_read_memoire(memoire_id));
create policy pv_write on public.problem_versions for insert to authenticated with check (public.owns_memoire(memoire_id) or public.is_admin());
create policy pv_delete on public.problem_versions for delete to authenticated using (public.is_admin());

create policy refs_select on public.refs for select to authenticated using (public.can_read_memoire(memoire_id));
create policy refs_insert on public.refs for insert to authenticated with check (public.owns_memoire(memoire_id) or public.is_admin());
create policy refs_update on public.refs for update to authenticated
  using (public.owns_memoire(memoire_id) or public.is_admin()) with check (public.owns_memoire(memoire_id) or public.is_admin());
create policy refs_delete on public.refs for delete to authenticated using (public.owns_memoire(memoire_id) or public.is_admin());

create policy searches_select on public.searches for select to authenticated using (public.can_read_memoire(memoire_id));
create policy searches_insert on public.searches for insert to authenticated with check (public.owns_memoire(memoire_id) or public.is_admin());

create policy comments_select on public.comments for select to authenticated using (public.can_read_memoire(memoire_id));
create policy comments_insert on public.comments for insert to authenticated
  with check (author_id = auth.uid() and public.can_read_memoire(memoire_id));
create policy comments_update on public.comments for update to authenticated
  using (author_id = auth.uid() or public.can_read_memoire(memoire_id))
  with check (public.can_read_memoire(memoire_id));
create policy comments_delete on public.comments for delete to authenticated using (author_id = auth.uid() or public.is_admin());

create policy milestones_select on public.milestones for select to authenticated using (public.can_read_memoire(memoire_id));
create policy milestones_write on public.milestones for all to authenticated
  using (public.can_supervise_memoire(memoire_id)) with check (public.can_supervise_memoire(memoire_id));

create policy ai_usage_select on public.ai_usage for select to authenticated
  using (user_id = auth.uid() or public.is_admin() or public.teaches(user_id));

create policy activity_select on public.activity for select to authenticated using (public.can_read_memoire(memoire_id));
create policy activity_insert on public.activity for insert to authenticated
  with check (actor_id = auth.uid() and public.can_read_memoire(memoire_id));

-- ---------- Vue de synthèse pour le tableau de bord (respecte les RLS de l'appelant) ----------
create or replace view public.memoire_overview with (security_invoker = true) as
select m.id, m.student_id, m.year, m.title, m.problematique, m.updated_at,
       p.full_name, p.email,
       (select count(*) from problem_versions v where v.memoire_id = m.id) as versions,
       (select max(created_at) from problem_versions v where v.memoire_id = m.id) as last_version_at,
       (select count(*) from refs r where r.memoire_id = m.id) as refs_total,
       (select count(*) from refs r where r.memoire_id = m.id and r.ai_verdict is not null and not r.ai_auto) as refs_evaluated,
       (select count(*) from refs r where r.memoire_id = m.id and r.ai_verdict = 'lire' and not r.ai_auto) as refs_to_read,
       (select count(*) from refs r where r.memoire_id = m.id and r.student_status = 'lu') as refs_read,
       (select count(*) from refs r where r.memoire_id = m.id and r.student_status = 'retenu') as refs_kept,
       (length(m.plan_draft) > 0) as has_plan,
       (select max(created_at) from activity a where a.memoire_id = m.id) as last_activity,
       (select count(*) from comments c where c.memoire_id = m.id and not c.resolved) as open_comments,
       (select coalesce(array_agg(kind), '{}') from milestones ms where ms.memoire_id = m.id) as milestones
from memoires m join profiles p on p.id = m.student_id;

grant select on public.memoire_overview to authenticated;

revoke execute on function public.handle_new_user() from public, anon, authenticated;
revoke execute on function public.protect_profile() from public, anon, authenticated;
insert into public.invitations (email, role) values ('manuel.experience@gmail.com', 'admin');

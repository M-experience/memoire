-- Inscription par lien : accès d'essai, validation ou rejet par l'administrateur
alter table public.profiles add column if not exists trial_until timestamptz;
alter table public.profiles add column if not exists signup_code text;
alter table public.profiles add column if not exists signup_status text check (signup_status in ('essai','valide','rejete'));
alter table public.profiles add column if not exists signup_at timestamptz;

create table if not exists public.signup_links (
  code text primary key,
  label text not null default '',
  created_at timestamptz not null default now(),
  expires_at timestamptz,
  max_uses int,
  uses int not null default 0,
  revoked boolean not null default false,
  trial_days int not null default 7,
  trial_budget numeric(10,4) not null default 0.5
);
alter table public.signup_links enable row level security;
create policy sl_admin on public.signup_links for all using (public.is_admin()) with check (public.is_admin());

create table if not exists public.signup_events (
  id bigserial primary key,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  code text,
  created_at timestamptz not null default now(),
  notified_at timestamptz
);
alter table public.signup_events enable row level security;
create policy se_admin on public.signup_events for select using (public.is_admin());

-- Un compte d'essai n'est actif que jusqu'à la fin de l'essai
create or replace function public.is_active() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and active and (trial_until is null or trial_until > now()));
$$;

-- Le lien est-il utilisable ? (consultable avant connexion)
create or replace function public.signup_link_ok(p_code text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from signup_links where code = p_code and not revoked
    and (expires_at is null or expires_at > now()) and (max_uses is null or uses < max_uses));
$$;
grant execute on function public.signup_link_ok(text) to anon, authenticated;

-- Utilise le lien pour le compte connecté : ouvre l'accès d'essai
create or replace function public.claim_signup(p_code text) returns text
language plpgsql security definer set search_path = public as $$
declare pr profiles; l signup_links; c text;
begin
  select * into pr from profiles where id = auth.uid();
  if pr.id is null then return 'sans_profil'; end if;
  if pr.signup_status = 'rejete' then return 'rejete'; end if;
  if pr.active and (pr.trial_until is null or pr.trial_until > now()) then return 'deja'; end if;
  if pr.signup_code is not null then return 'expire'; end if;
  c := coalesce(nullif(p_code, ''), (select raw_user_meta_data->>'signup_code' from auth.users where id = auth.uid()));
  select * into l from signup_links where code = c for update;
  if l.code is null or l.revoked or (l.expires_at is not null and l.expires_at <= now()) or (l.max_uses is not null and l.uses >= l.max_uses) then
    return 'lien_invalide';
  end if;
  update signup_links set uses = uses + 1 where code = l.code;
  update profiles set active = true, role = 'etudiant', trial_until = now() + make_interval(days => l.trial_days),
    ai_budget_usd = l.trial_budget, signup_code = l.code, signup_status = 'essai', signup_at = now()
    where id = pr.id;
  insert into signup_events(profile_id, code) values (pr.id, l.code);
  return 'ok';
end $$;
revoke execute on function public.claim_signup(text) from public, anon;
grant execute on function public.claim_signup(text) to authenticated;

-- 015 : protect_profile protège aussi les champs d'essai ; claim_signup lève la protection le temps de sa mise à jour
-- (voir la définition appliquée : current_setting('memoire.claim') = '1' pendant claim_signup)

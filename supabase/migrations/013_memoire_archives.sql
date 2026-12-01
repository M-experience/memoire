-- Espaces mis de côté : instantané complet (problématique, espace de travail, plan, corpus)
create table if not exists public.memoire_archives (
  id uuid primary key default gen_random_uuid(),
  memoire_id uuid not null references public.memoires(id) on delete cascade,
  label text not null default '',
  title text not null default '',
  problematique text not null default '',
  workspace jsonb not null default '{}'::jsonb,
  plan_draft text not null default '',
  refs jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists memoire_archives_mid on public.memoire_archives(memoire_id, created_at desc);
alter table public.memoire_archives enable row level security;
create policy ma_read on public.memoire_archives for select using (public.can_read_memoire(memoire_id));
create policy ma_ins on public.memoire_archives for insert with check (public.owns_memoire(memoire_id));
create policy ma_del on public.memoire_archives for delete using (public.owns_memoire(memoire_id));

create table if not exists public.app_settings (key text primary key, value jsonb not null, updated_at timestamptz not null default now());
alter table public.app_settings enable row level security;
create policy app_settings_read on public.app_settings for select to authenticated using (true);
create policy app_settings_admin on public.app_settings for all to authenticated using (public.is_admin()) with check (public.is_admin());
insert into public.app_settings (key, value) values ('fiches_axes_etudiants', 'false'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('reformulation_etudiants','true'::jsonb),('reformulation_justif_obligatoire','false'::jsonb),('reglages_claude_etudiants','false'::jsonb) on conflict (key) do nothing;

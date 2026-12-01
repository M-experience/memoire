-- Réglages propres à chaque enseignant : modules fermés pour ses étudiants
-- (ne peut que restreindre ce que l'administrateur a ouvert).
create table if not exists public.teacher_settings (
  teacher_id uuid primary key references public.profiles(id) on delete cascade,
  closed text[] not null default '{}',
  updated_at timestamptz not null default now()
);
alter table public.teacher_settings enable row level security;
create policy ts_read on public.teacher_settings for select using (teacher_id = auth.uid() or public.is_admin());
create policy ts_ins on public.teacher_settings for insert with check (teacher_id = auth.uid() and public.is_active());
create policy ts_upd on public.teacher_settings for update using (teacher_id = auth.uid()) with check (teacher_id = auth.uid());

-- Modules fermés pour l'étudiant connecté : union des fermetures de ses enseignants.
create or replace function public.my_closed_modules() returns text[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(distinct m), '{}')
  from public.supervisions s join public.teacher_settings t on t.teacher_id = s.teacher_id, unnest(t.closed) m
  where s.student_id = auth.uid();
$$;
grant execute on function public.my_closed_modules() to authenticated;

-- Grille d'évaluation du mémoire : une grille par correcteur et par mémoire, invisible pour l'étudiant
create table if not exists public.grades (
  memoire_id uuid not null references public.memoires(id) on delete cascade,
  teacher_id uuid not null references public.profiles(id) on delete cascade,
  variant text not null default 'enquete' check (variant in ('enquete','design')),
  levels jsonb not null default '{}'::jsonb,
  comments jsonb not null default '{}'::jsonb,
  general text not null default '',
  note numeric,
  oral numeric,
  updated_at timestamptz not null default now(),
  primary key (memoire_id, teacher_id)
);
alter table public.grades enable row level security;
create policy grades_read on public.grades for select using (
  public.is_admin() or public.teaches((select m.student_id from public.memoires m where m.id = memoire_id)));
create policy grades_write on public.grades for insert with check (
  teacher_id = auth.uid() and (public.is_admin() or public.teaches((select m.student_id from public.memoires m where m.id = memoire_id))));
create policy grades_update on public.grades for update using (teacher_id = auth.uid()) with check (teacher_id = auth.uid());
create policy grades_delete on public.grades for delete using (teacher_id = auth.uid() or public.is_admin());

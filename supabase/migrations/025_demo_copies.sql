-- Copies de démonstration anonymisées d'un mémoire, distribuées aux enseignants comme « essais »
create table if not exists public.demo_grants (
  teacher_email text not null,
  memoire_id uuid not null references public.memoires(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (teacher_email, memoire_id)
);
alter table public.demo_grants enable row level security;
create policy demo_grants_admin on public.demo_grants for all using (public.is_admin()) with check (public.is_admin());

-- copie complète d'un mémoire (références, versions de la problématique) vers un propriétaire, en essai
create or replace function public.clone_memoire(src uuid, new_owner uuid, sbx_key text, sbx_name text)
returns uuid language plpgsql security definer set search_path = public as $$
declare nid uuid; m record;
begin
  select * into m from memoires where id = src;
  if not found then raise exception 'mémoire introuvable'; end if;
  if exists (select 1 from memoires where student_id = new_owner and sandbox_for = sbx_key) then
    select id into nid from memoires where student_id = new_owner and sandbox_for = sbx_key limit 1; return nid; end if;
  insert into memoires (student_id, year, title, problematique, workspace, plan_draft, sandbox_for, archived)
  values (new_owner, m.year, m.title, m.problematique,
          (coalesce(m.workspace,'{}'::jsonb) - 'newIds' - 'mailto') || jsonb_build_object('sandboxName', sbx_name),
          m.plan_draft, sbx_key, false)
  returning id into nid;
  insert into refs (memoire_id, key, doi, title, authors, year, venue, abstract, url, sources, via, cited, pre_score,
                    ai_verdict, ai_score, ai_resume, ai_apport, ai_axe, ai_model, ai_auto, student_status, student_note, axis_ids)
  select nid, key, doi, title, authors, year, venue, abstract, url, sources, via, cited, pre_score,
         ai_verdict, ai_score, ai_resume, ai_apport, ai_axe, ai_model, ai_auto, student_status, student_note, axis_ids
  from refs where memoire_id = src;
  insert into problem_versions (memoire_id, title, problematique, note, created_at)
  select nid, title, problematique, note, created_at from problem_versions where memoire_id = src and archive_id is null;
  return nid;
end $$;
revoke all on function public.clone_memoire(uuid, uuid, text, text) from public, anon, authenticated;

-- à la création (ou mise à jour) du profil d'un enseignant invité : copie des démonstrations prévues pour lui
create or replace function public.deliver_demos() returns trigger
language plpgsql security definer set search_path = public as $$
declare g record; src record;
begin
  for g in select * from demo_grants where lower(teacher_email) = lower(new.email) loop
    select sandbox_for, workspace->>'sandboxName' as nm into src from memoires where id = g.memoire_id;
    perform clone_memoire(g.memoire_id, new.id, src.sandbox_for, src.nm);
    delete from demo_grants where teacher_email = g.teacher_email and memoire_id = g.memoire_id;
  end loop;
  return new;
end $$;
drop trigger if exists trg_deliver_demos on public.profiles;
create trigger trg_deliver_demos after insert or update of email on public.profiles
  for each row execute function public.deliver_demos();

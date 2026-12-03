-- Enseignants qui suivent un étudiant (visible par l'admin, ses enseignants et l'étudiant lui-même)
create or replace function public.student_teachers(p_student uuid) returns table(full_name text, email text)
language sql stable security definer set search_path = public as $$
  select t.full_name, t.email from supervisions s join profiles t on t.id = s.teacher_id
  where s.student_id = p_student and (public.is_admin() or public.teaches(p_student) or p_student = auth.uid())
  order by t.full_name;
$$;
revoke execute on function public.student_teachers(uuid) from public, anon;
grant execute on function public.student_teachers(uuid) to authenticated;

-- 022 : la fonction inclut aussi les attributions en attente (enseignant pas encore connecté),
-- avec le nom tiré du profil ou du tableau de suivi.

-- Suppression d'un espace mis de côté par son propriétaire, avec ses échanges et ses versions
create or replace function public.archive_delete(p_mid uuid, p_archive uuid) returns text
language plpgsql security definer set search_path = public as $$
begin
  if not public.owns_memoire(p_mid) then raise exception 'Mémoire non autorisé'; end if;
  if not exists (select 1 from memoire_archives where id = p_archive and memoire_id = p_mid) then raise exception 'Espace inconnu'; end if;
  delete from comments where memoire_id = p_mid and archive_id = p_archive;
  delete from problem_versions where memoire_id = p_mid and archive_id = p_archive;
  delete from memoire_archives where id = p_archive;
  return 'ok';
end $$;
revoke execute on function public.archive_delete(uuid, uuid) from public, anon;
grant execute on function public.archive_delete(uuid, uuid) to authenticated;

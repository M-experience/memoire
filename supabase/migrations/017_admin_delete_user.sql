-- Suppression d'un compte par l'administrateur : supprime l'utilisateur d'authentification ;
-- le profil et ses données suivent par cascade (mémoire, références, commentaires, consommation).
create or replace function public.admin_delete_user(p_id uuid) returns text
language plpgsql security definer set search_path = public, auth as $$
begin
  if not public.is_admin() then raise exception 'Réservé à l''administrateur'; end if;
  if p_id = auth.uid() then raise exception 'Vous ne pouvez pas supprimer votre propre compte'; end if;
  delete from auth.users where id = p_id;
  if not found then delete from public.profiles where id = p_id; end if;
  return 'ok';
end $$;
revoke execute on function public.admin_delete_user(uuid) from public, anon;
grant execute on function public.admin_delete_user(uuid) to authenticated;

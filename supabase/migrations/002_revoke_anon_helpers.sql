revoke execute on function public.is_admin(), public.is_active(), public.teaches(uuid), public.owns_memoire(uuid), public.can_read_memoire(uuid), public.can_supervise_memoire(uuid) from public, anon;
grant execute on function public.is_admin(), public.is_active(), public.teaches(uuid), public.owns_memoire(uuid), public.can_read_memoire(uuid), public.can_supervise_memoire(uuid) to authenticated;

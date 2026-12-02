-- L'étudiant lit toujours son propre mémoire : sans cette condition directe, l'insertion
-- du premier mémoire (insert ... returning) échoue, car can_read_memoire relit la table
-- et ne voit pas encore la ligne en cours d'insertion.
drop policy if exists memoires_select on public.memoires;
create policy memoires_select on public.memoires for select using (student_id = auth.uid() or public.can_read_memoire(id));

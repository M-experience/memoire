-- Promotions : niveau (M2) et parcours (CIME, TN) des étudiants, repris du Portail EDM (inscriptions 2026-2027)
alter table public.roster add column if not exists niveau text default 'M2';
alter table public.roster add column if not exists parcours text;
-- roster_info() renvoie aussi niveau et parcours (définition appliquée le 3 décembre 2026)

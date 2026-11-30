alter table public.refs add column if not exists axis_ids text[] not null default '{}';

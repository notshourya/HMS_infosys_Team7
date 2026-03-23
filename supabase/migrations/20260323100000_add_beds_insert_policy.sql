-- Allow admins to create new bed rows (used by Admin > Staff Management > Add Ward).

alter table if exists public.beds enable row level security;

drop policy if exists beds_insert_admin on public.beds;
create policy beds_insert_admin
on public.beds
for insert
to authenticated
with check (public.is_admin());

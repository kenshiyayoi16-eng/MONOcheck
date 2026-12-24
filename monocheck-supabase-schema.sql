-- MONOcheck cloud storage schema
-- Supabase Dashboard > SQL Editor で、このファイル全体を実行してください。
-- 既存の別プロジェクトや旧MONOcheckのテーブルは変更しません。

create table if not exists public.monocheck_data (
  user_id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null default '{"items":[],"containers":[],"locations":[],"plans":[],"checks":{}}'::jsonb,
  revision bigint not null default 1,
  updated_at timestamptz not null default now()
);

alter table public.monocheck_data enable row level security;

drop policy if exists "Users can read own MONOcheck data" on public.monocheck_data;
create policy "Users can read own MONOcheck data"
  on public.monocheck_data for select
  to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Users can insert own MONOcheck data" on public.monocheck_data;
create policy "Users can insert own MONOcheck data"
  on public.monocheck_data for insert
  to authenticated
  with check (auth.uid() = user_id);

drop policy if exists "Users can update own MONOcheck data" on public.monocheck_data;
create policy "Users can update own MONOcheck data"
  on public.monocheck_data for update
  to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create or replace function public.save_monocheck_data(
  p_data jsonb,
  p_expected_revision bigint
)
returns table(revision bigint, updated_at timestamptz)
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  if p_expected_revision = 0 then
    return query
      insert into public.monocheck_data as m (user_id, data, revision, updated_at)
      values (v_user_id, p_data, 1, now())
      on conflict (user_id) do nothing
      returning m.revision, m.updated_at;
  else
    return query
      update public.monocheck_data as m
         set data = p_data,
             revision = m.revision + 1,
             updated_at = now()
       where m.user_id = v_user_id
         and m.revision = p_expected_revision
      returning m.revision, m.updated_at;
  end if;
end;
$$;

revoke all on function public.save_monocheck_data(jsonb, bigint) from public;
grant execute on function public.save_monocheck_data(jsonb, bigint) to authenticated;

-- Realtimeで別端末の更新通知を受け取るため、テーブルをpublicationへ追加します。
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'monocheck_data'
  ) then
    alter publication supabase_realtime add table public.monocheck_data;
  end if;
end $$;

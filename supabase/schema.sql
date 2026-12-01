-- 러닝 주기화 플래너: 회원 기록 저장 + 관리자 열람
-- Supabase 대시보드 → SQL Editor 에 전체를 붙여넣고 Run 하세요. 여러 번 실행해도 안전합니다.

-- 1) 관리자 목록
create table if not exists public.admins (
  user_id uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);

-- 2) 회원별 앱 데이터 (프로필·설정·일일 기록 전체를 JSON 하나로 저장)
create table if not exists public.app_state (
  user_id uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  email text,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

-- 3) 관리자 여부 확인 함수 (RLS 안에서 admins 표를 안전하게 조회)
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from public.admins where user_id = auth.uid());
$$;

-- 4) 행 단위 보안: 회원은 자기 데이터만, 관리자는 모든 회원 데이터를 "읽기"만 가능
alter table public.app_state enable row level security;
alter table public.admins enable row level security;

drop policy if exists "app_state_select" on public.app_state;
drop policy if exists "app_state_insert" on public.app_state;
drop policy if exists "app_state_update" on public.app_state;
drop policy if exists "app_state_delete" on public.app_state;
drop policy if exists "admins_select_self" on public.admins;

create policy "app_state_select" on public.app_state
  for select to authenticated
  using (auth.uid() = user_id or public.is_admin());

create policy "app_state_insert" on public.app_state
  for insert to authenticated
  with check (auth.uid() = user_id);

create policy "app_state_update" on public.app_state
  for update to authenticated
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "app_state_delete" on public.app_state
  for delete to authenticated
  using (auth.uid() = user_id);

create policy "admins_select_self" on public.admins
  for select to authenticated
  using (auth.uid() = user_id);

grant select, insert, update, delete on public.app_state to authenticated;
grant select on public.admins to authenticated;
grant execute on function public.is_admin() to authenticated;

-- 5) 관리자 지정: 관리자로 쓸 이메일로 앱에서 먼저 회원가입한 뒤,
--    아래 줄의 이메일을 바꿔서 따로 실행하세요.
-- insert into public.admins (user_id)
--   select id from auth.users where email = 'admin@example.com'
--   on conflict do nothing;

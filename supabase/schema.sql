-- 러닝 주기화 플래너: 회원 기록 저장 + 관리자 열람·승인·코멘트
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

-- 2-1) 회원 승인 상태 (가입하면 자동으로 'pending', 관리자가 승인해야 이용 가능)
create table if not exists public.members (
  user_id uuid primary key references auth.users (id) on delete cascade,
  email text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  decided_by uuid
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

-- 3-1) 승인 여부 / 내 상태 (관리자는 항상 승인된 것으로 본다)
create or replace function public.is_approved()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.is_admin()
      or exists (select 1 from public.members where user_id = auth.uid() and status = 'approved');
$$;

create or replace function public.my_status()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select case when public.is_admin() then 'approved'
              else coalesce((select status from public.members where user_id = auth.uid()), 'pending') end;
$$;

-- 3-2) 관리자만 회원 상태를 바꿀 수 있는 함수
create or replace function public.set_member_status(target uuid, new_status text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception '관리자만 회원 상태를 바꿀 수 있습니다';
  end if;
  if new_status not in ('pending', 'approved', 'rejected') then
    raise exception '잘못된 상태 값: %', new_status;
  end if;
  update public.members
     set status = new_status, decided_at = now(), decided_by = auth.uid()
   where user_id = target;
end;
$$;

-- 3-3) 가입하면 members 에 자동으로 '승인 대기' 행을 만든다
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.members (user_id, email) values (new.id, new.email)
  on conflict (user_id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- 3-4) 이미 가입한 계정 정리: 관리자는 승인, 나머지는 승인 대기
insert into public.members (user_id, email, status, decided_at)
  select u.id, u.email,
         case when a.user_id is not null then 'approved' else 'pending' end,
         case when a.user_id is not null then now() end
    from auth.users u
    left join public.admins a on a.user_id = u.id
  on conflict (user_id) do nothing;

-- 4) 행 단위 보안: 회원은 자기 데이터만, 관리자는 모든 회원 데이터를 "읽기"만 가능
alter table public.app_state enable row level security;
alter table public.admins enable row level security;
alter table public.members enable row level security;

drop policy if exists "app_state_select" on public.app_state;
drop policy if exists "app_state_insert" on public.app_state;
drop policy if exists "app_state_update" on public.app_state;
drop policy if exists "app_state_delete" on public.app_state;
drop policy if exists "admins_select_self" on public.admins;
drop policy if exists "members_select" on public.members;

create policy "app_state_select" on public.app_state
  for select to authenticated
  using ((auth.uid() = user_id and public.is_approved()) or public.is_admin());

create policy "app_state_insert" on public.app_state
  for insert to authenticated
  with check (auth.uid() = user_id and public.is_approved());

create policy "app_state_update" on public.app_state
  for update to authenticated
  using (auth.uid() = user_id and public.is_approved())
  with check (auth.uid() = user_id and public.is_approved());

create policy "app_state_delete" on public.app_state
  for delete to authenticated
  using (auth.uid() = user_id);

create policy "admins_select_self" on public.admins
  for select to authenticated
  using (auth.uid() = user_id);

grant select, insert, update, delete on public.app_state to authenticated;
create policy "members_select" on public.members
  for select to authenticated
  using (auth.uid() = user_id or public.is_admin());

grant select on public.admins to authenticated;
grant select on public.members to authenticated;
grant execute on function public.is_admin() to authenticated;
grant execute on function public.is_approved() to authenticated;
grant execute on function public.my_status() to authenticated;
revoke execute on function public.set_member_status(uuid, text) from public, anon;
grant execute on function public.set_member_status(uuid, text) to authenticated;

-- 4-1) 관리자 코멘트: 관리자가 회원(프로필)에게 남기고, 회원은 자기 것만 읽는다
create table if not exists public.comments (
  id bigint generated always as identity primary key,
  member_id uuid not null references auth.users (id) on delete cascade,
  profile_id text,
  body text not null check (char_length(body) between 1 and 2000),
  author_id uuid default auth.uid() references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index if not exists comments_member_idx on public.comments (member_id, created_at desc);
alter table public.comments enable row level security;

drop policy if exists "comments_select" on public.comments;
drop policy if exists "comments_insert" on public.comments;
drop policy if exists "comments_delete" on public.comments;

create policy "comments_select" on public.comments
  for select to authenticated
  using (public.is_admin() or (member_id = auth.uid() and public.is_approved()));

create policy "comments_insert" on public.comments
  for insert to authenticated
  with check (public.is_admin() and author_id = auth.uid());

create policy "comments_delete" on public.comments
  for delete to authenticated
  using (public.is_admin());

-- 회원은 코멘트 내용을 바꿀 수 없고, 이 함수로 "읽음" 표시만 한다
create or replace function public.mark_comments_read()
returns void
language sql
security definer
set search_path = public
as $$
  update public.comments set read_at = now()
   where member_id = auth.uid() and read_at is null;
$$;

grant select, insert, delete on public.comments to authenticated;
revoke execute on function public.mark_comments_read() from public, anon;
grant execute on function public.mark_comments_read() to authenticated;

-- 5) 관리자 지정: 관리자로 쓸 이메일로 앱에서 먼저 회원가입한 뒤,
--    아래 두 줄의 이메일을 바꿔서 따로 실행하세요.
-- insert into public.admins (user_id)
--   select id from auth.users where email = 'admin@example.com'
--   on conflict do nothing;
-- update public.members set status = 'approved', decided_at = now()
--   where email = 'admin@example.com';

-- ════════════════════════════════════════════════════════════════════
-- 119hyd-Map2 v3.17 DB 보강 — Supabase SQL Editor에서 한 번 실행
--   ① hydmap_merge_extra : 소화전 추가정보(extra)를 서버에서 '바꿀 키만' 합치는 함수
--      (여러 사람이 동시에 폐전 표시·로드뷰 확인·위치 수정을 해도 서로 지우지 않음)
--   ② hydmap_items 보호 트리거 : 관리자가 아니면
--      · 좌표·주소·위치수정일(lat, lng, address, loc_fixed_at)만 바꿀 수 있고
--      · extra는 ①의 함수로만, 그것도 '_loc_ok'(로드뷰 확인)·'지번주소' 키만 바꿀 수 있음
--        (폐전 표시 _closed_* 와 엑셀에서 온 칸은 관리자만)
--   ③ 관리자만 할 수 있는 삭제·추가를 DB에서 한 번 더 막음 (RESTRICTIVE 정책 — 기존 정책과 AND로 걸림)
--
-- 순서: 앱 v3.17.1 이상을 먼저 배포하고, 현장에서 쓰는 기기들이 새로고침한 뒤 실행하세요.
--       (옛 앱은 위치 수정 때 extra를 직접 저장하므로 ② 이후에는 그 저장이 거절됩니다)
-- 되돌리기: 맨 아래 '되돌리기' 부분을 실행
-- 전제: v2.0.0의 hydmap_admin_rls.sql(hydmap_admins 표 · hydmap_is_admin() 함수 · RLS)이 이미 적용돼 있음
-- ════════════════════════════════════════════════════════════════════

-- ① extra 서버 합치기 ---------------------------------------------------
create or replace function public.hydmap_merge_extra(
  p_item_id text,
  p_set     jsonb  default '{}'::jsonb,
  p_unset   text[] default '{}'::text[]
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin boolean := coalesce(public.hydmap_is_admin(), false);
  v_key   text;
  v_extra jsonb;
  v_found boolean;
begin
  if p_set is null or jsonb_typeof(p_set) <> 'object' then p_set := '{}'::jsonb; end if;
  p_unset := coalesce(p_unset, '{}'::text[]);

  -- 관리자가 아니면 로드뷰 확인(_loc_ok)과 지번주소만
  if not v_admin then
    for v_key in select jsonb_object_keys(p_set) union select unnest(p_unset) loop
      if v_key not in ('_loc_ok', '지번주소') then
        raise exception 'hydmap_merge_extra: "%" 항목은 관리자만 바꿀 수 있습니다', v_key
          using errcode = '42501';
      end if;
    end loop;
  end if;

  perform set_config('hydmap.merge', 'on', true);   -- ②의 트리거에 '함수를 거친 변경'임을 알림 (이 거래 안에서만)
  update public.hydmap_items
     set extra = nullif((coalesce(extra, '{}'::jsonb) - p_unset) || p_set, '{}'::jsonb)
   where id::text = p_item_id
  returning extra into v_extra;
  v_found := found;                                  -- perform이 found를 바꾸므로 먼저 받아 둠
  perform set_config('hydmap.merge', 'off', true);

  if not v_found then
    raise exception 'hydmap_merge_extra: 소화전 %을(를) 찾을 수 없습니다', p_item_id using errcode = 'P0002';
  end if;
  return coalesce(v_extra, '{}'::jsonb);
end;
$$;

revoke all on function public.hydmap_merge_extra(text, jsonb, text[]) from public;
grant execute on function public.hydmap_merge_extra(text, jsonb, text[]) to anon, authenticated;

-- ② hydmap_items 보호 트리거 ------------------------------------------------
create or replace function public.hydmap_items_guard()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_allowed text[] := array['lat', 'lng', 'address', 'loc_fixed_at', 'extra', 'updated_at'];
begin
  if coalesce(public.hydmap_is_admin(), false) then
    return new;                                   -- 관리자는 제한 없음
  end if;
  -- 허용 칸 밖의 변경 (이름·조·계획 번호 등) 금지
  if (to_jsonb(new) - v_allowed) is distinct from (to_jsonb(old) - v_allowed) then
    raise exception '소화전의 좌표·주소 외 항목은 관리자만 바꿀 수 있습니다' using errcode = '42501';
  end if;
  -- extra는 hydmap_merge_extra를 거친 변경만
  if new.extra is distinct from old.extra
     and coalesce(current_setting('hydmap.merge', true), '') <> 'on' then
    raise exception '추가정보(extra)는 hydmap_merge_extra 함수로만 바꿀 수 있습니다 (앱을 새로고침하세요)' using errcode = '42501';
  end if;
  return new;
end;
$$;

drop trigger if exists hydmap_items_guard on public.hydmap_items;
create trigger hydmap_items_guard
  before update on public.hydmap_items
  for each row execute function public.hydmap_items_guard();

-- ③ 관리자만 하는 일 (RESTRICTIVE: 기존 허용 정책이 있어도 이 조건을 '추가로' 만족해야 함) -------
--    일반 사용자에게 필요한 것은 그대로: 완료(hydmap_done)·메모(hydmap_memo)·사진(hydmap_photos) 추가·삭제,
--    점검 입력(hydmap_records) 추가·수정, 이력(hydmap_history) 추가, 위치 원장(hydmap_locations)
drop policy if exists v317_items_insert_admin  on public.hydmap_items;
drop policy if exists v317_items_delete_admin  on public.hydmap_items;
drop policy if exists v317_records_delete_admin on public.hydmap_records;
drop policy if exists v317_projects_insert_admin on public.hydmap_projects;
drop policy if exists v317_projects_update_admin on public.hydmap_projects;
drop policy if exists v317_projects_delete_admin on public.hydmap_projects;

create policy v317_items_insert_admin   on public.hydmap_items    as restrictive for insert with check (public.hydmap_is_admin());
create policy v317_items_delete_admin   on public.hydmap_items    as restrictive for delete using (public.hydmap_is_admin());
create policy v317_records_delete_admin on public.hydmap_records  as restrictive for delete using (public.hydmap_is_admin());
create policy v317_projects_insert_admin on public.hydmap_projects as restrictive for insert with check (public.hydmap_is_admin());
create policy v317_projects_update_admin on public.hydmap_projects as restrictive for update using (public.hydmap_is_admin()) with check (public.hydmap_is_admin());
create policy v317_projects_delete_admin on public.hydmap_projects as restrictive for delete using (public.hydmap_is_admin());

-- ── 확인 ────────────────────────────────────────────────────────────────
-- 1) 함수·트리거가 생겼는지
select proname from pg_proc where proname in ('hydmap_merge_extra', 'hydmap_items_guard', 'hydmap_is_admin');
select tgname from pg_trigger where tgrelid = 'public.hydmap_items'::regclass and not tgisinternal;
-- 2) 표별 정책 목록 (permissive = 허용, restrictive = 추가 조건)
select tablename, policyname, permissive, cmd, roles
  from pg_policies where schemaname = 'public' and tablename like 'hydmap_%'
 order by tablename, cmd, policyname;
-- 3) 일반 사용자(anon)의 표 권한 — 2)와 함께 보내 주시면 남은 위험을 다시 점검해 드립니다
select table_name, privilege_type from information_schema.role_table_grants
 where grantee = 'anon' and table_schema = 'public' and table_name like 'hydmap_%'
 order by table_name, privilege_type;

-- ── 되돌리기 (문제가 생기면 이 부분만 실행) ───────────────────────────────
-- drop trigger if exists hydmap_items_guard on public.hydmap_items;
-- drop function if exists public.hydmap_items_guard();
-- drop function if exists public.hydmap_merge_extra(text, jsonb, text[]);
-- drop policy if exists v317_items_insert_admin  on public.hydmap_items;
-- drop policy if exists v317_items_delete_admin  on public.hydmap_items;
-- drop policy if exists v317_records_delete_admin on public.hydmap_records;
-- drop policy if exists v317_projects_insert_admin on public.hydmap_projects;
-- drop policy if exists v317_projects_update_admin on public.hydmap_projects;
-- drop policy if exists v317_projects_delete_admin on public.hydmap_projects;

-- ════════════════════════════════════════════════════════════════════
-- 119hyd-Map2 v3.18.0 DB 보강 — Supabase SQL Editor에서 한 번 실행
--   hydmap_merge_extra 함수가 일반 사용자에게 허용하는 추가정보 키에 '상세위치'를 더함
--   (정보카드 ✏️ 상세위치 고치기 — 엑셀의 '상세위치\n(00인근)'처럼 칸 이름이 '상세위치'로 시작하면 모두)
--   그 밖은 v3.17과 같음: 일반 사용자는 _loc_ok(로드뷰 확인) · 지번주소 · 상세위치만, 관리자는 제한 없음
-- 전제: sql/hydmap_v317.sql 실행 완료
-- 되돌리기: sql/hydmap_v317.sql의 ① 부분만 다시 실행
-- ════════════════════════════════════════════════════════════════════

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
      if v_key not in ('_loc_ok', '지번주소')
         and regexp_replace(v_key, '\s', '', 'g') not like '상세위치%' then   -- v3.18: 상세위치(엑셀 칸 이름 그대로 포함)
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

-- 확인: 함수 본문에 '상세위치'가 들어 있으면 적용된 것
select position('상세위치' in prosrc) > 0 as "상세위치 허용" from pg_proc where proname = 'hydmap_merge_extra';

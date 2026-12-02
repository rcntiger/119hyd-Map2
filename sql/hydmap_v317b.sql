-- ════════════════════════════════════════════════════════════════════
-- 119hyd-Map2 v3.17.2 DB 보강 ① — Supabase SQL Editor에서 이 파일 전체를 한 번 실행
--   ① 변경 이력(hydmap_history) 수정 정책: 관리자만 (데이터 재설정 때 이력을 새 소화전으로 옮기는 데 필요)
--      — 예전엔 수정 정책이 없어 재설정 때 이력 옮기기가 '0건'으로 조용히 넘어가, 새 소화전 카드의 📜 이력이 비었음
--   ③ 앱에서 쓰지 않는 표 권한 회수: TRUNCATE · TRIGGER · REFERENCES (일반·로그인 사용자)
--   ② 미리보기: 소화전이 없어져 떨어져 나간 이력이 몇 건이고, 그중 몇 건을 다시 연결할 수 있는지 (맨 아래 결과)
-- 실제 다시 연결은 결과를 보고 나서 hydmap_v317b_relink.sql을 실행
-- 전제: hydmap_v317.sql 실행 완료 (hydmap_is_admin() 함수)
-- ════════════════════════════════════════════════════════════════════

-- ① 이력 수정은 관리자만 (일반 사용자는 지금처럼 추가·조회만, 삭제는 누구도 불가)
drop policy if exists p_hist_admin_upd on public.hydmap_history;
create policy p_hist_admin_upd on public.hydmap_history
  for update to authenticated
  using (public.hydmap_is_admin())
  with check (public.hydmap_is_admin());

-- ③ 쓰지 않는 권한 회수 (hydmap_ 로 시작하는 모든 표)
do $$
declare t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public' and tablename like 'hydmap\_%' loop
    execute format('revoke truncate, trigger, references on public.%I from anon, authenticated', t);
  end loop;
end $$;

-- ② 미리보기 (아무것도 바꾸지 않음) — 이 결과를 보고 hydmap_v317b_relink.sql 실행 여부를 정하세요
--    연결 기준: 같은 계획에서 ⓐ 소화전 이름이 똑같은 것이 딱 1개 → 그것  ⓑ 없으면 끝 번호(금천-001595 = 금천-1595)가 같은 것이 딱 1개 → 그것
--    후보가 없거나(계획·소화전이 지워짐) 2개 이상이면 건드리지 않음
with orphan as (
  select h.id, h.inspection_id, h.item_name,
         nullif((regexp_match(coalesce(h.item_name, ''), '(\d+)\s*$'))[1], '')::bigint as num
    from public.hydmap_history h
   where not exists (select 1 from public.hydmap_items i where i.id = h.item_id)
), cand as (
  select o.id,
         (select array_agg(i.id) from public.hydmap_items i
           where i.inspection_id = o.inspection_id and i.name = o.item_name) as exact,
         (select array_agg(i.id) from public.hydmap_items i
           where i.inspection_id = o.inspection_id and o.num is not null
             and nullif((regexp_match(i.name, '(\d+)\s*$'))[1], '')::bigint = o.num) as bynum
    from orphan o
)
select count(*)                                                                   as "떨어진 이력",
       count(*) filter (where cardinality(exact) = 1)                               as "이름으로 연결",
       count(*) filter (where exact is null and cardinality(bynum) = 1)             as "번호로 연결",
       count(*) filter (where exact is null and bynum is null)                      as "후보 없음(건너뜀)",
       count(*) filter (where cardinality(exact) > 1
                           or (exact is null and cardinality(bynum) > 1))           as "후보 여러 개(건너뜀)"
  from cand;

-- ════════════════════════════════════════════════════════════════════
-- 119hyd-Map2 v3.17.2 DB 보강 ② — 떨어진 변경 이력을 새 소화전에 다시 연결
--   hydmap_v317b.sql의 미리보기 결과를 확인한 뒤 실행 (SQL Editor 관리자 권한으로 실행)
--   기준은 미리보기와 같음: 같은 계획에서 이름이 같은 것 1개, 없으면 끝 번호가 같은 것 1개
--   결과: 실제로 연결한 건수 (다시 실행해도 이미 연결된 것은 건드리지 않음)
-- 되돌리기: 연결 전 소화전 번호를 hydmap_history_relink_backup 표에 남겨 둠 (맨 아래 참고)
-- ════════════════════════════════════════════════════════════════════
create table if not exists public.hydmap_history_relink_backup(
  history_id bigint, old_item_id bigint, new_item_id bigint, linked_at timestamptz default now()
);
alter table public.hydmap_history_relink_backup enable row level security;   -- 정책 없음 = 앱에서는 접근 불가
revoke all on public.hydmap_history_relink_backup from anon, authenticated;

with orphan as (
  select h.id, h.item_id as old_item_id, h.inspection_id, h.item_name,
         nullif((regexp_match(coalesce(h.item_name, ''), '(\d+)\s*$'))[1], '')::bigint as num
    from public.hydmap_history h
   where not exists (select 1 from public.hydmap_items i where i.id = h.item_id)
), cand as (
  select o.id, o.old_item_id,
         (select array_agg(i.id) from public.hydmap_items i
           where i.inspection_id = o.inspection_id and i.name = o.item_name) as exact,
         (select array_agg(i.id) from public.hydmap_items i
           where i.inspection_id = o.inspection_id and o.num is not null
             and nullif((regexp_match(i.name, '(\d+)\s*$'))[1], '')::bigint = o.num) as bynum
    from orphan o
), pick as (
  select id, old_item_id,
         case when cardinality(exact) = 1 then exact[1]
              when exact is null and cardinality(bynum) = 1 then bynum[1] end as new_item_id
    from cand
), saved as (
  insert into public.hydmap_history_relink_backup(history_id, old_item_id, new_item_id)
  select id, old_item_id, new_item_id from pick where new_item_id is not null
  returning history_id, new_item_id
), done as (
  update public.hydmap_history h set item_id = s.new_item_id
    from saved s where h.id = s.history_id
  returning h.id
)
select count(*) as "다시 연결한 이력" from done;

-- ── 되돌리기 (필요할 때만) ──
-- update public.hydmap_history h set item_id = b.old_item_id
--   from public.hydmap_history_relink_backup b where h.id = b.history_id;

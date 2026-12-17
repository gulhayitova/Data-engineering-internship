-- task07b.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

with recursive walk as (
    -- start at every merchant and walk UP through parent_merchant_id
    select merchant_id as start_id,
           parent_merchant_id as cur,
           array[merchant_id] as path
    from nb.merchants
  union all
    select w.start_id,
           m.parent_merchant_id,
           w.path || w.cur
    from walk w
    join nb.merchants m on m.merchant_id = w.cur
    where w.cur <> all (w.path)
)
select w.start_id as merchant_id,
       case
           when w.cur = w.start_id then 'CYCLE'
           when w.cur = any (w.path) then 'DESCENDANT_OF_CYCLE'
           else 'ORPHAN_PARENT'
       end as reason
from walk w
where w.cur is not null
  and (w.cur = any (w.path)
       or not exists (select 1 from nb.merchants x where x.merchant_id = w.cur))
order by w.start_id;
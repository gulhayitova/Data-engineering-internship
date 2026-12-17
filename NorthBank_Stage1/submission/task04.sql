-- task04.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

CREATE SCHEMA IF NOT EXISTS work;
SET search_path = work, nb, public;

with months as (
    select m::date                                          as month_start,
           ((m + interval '1 month')::date - 1)             as month_end,
           (m at time zone 'Asia/Tashkent')                 as start_ts,
           ((m + interval '1 month') at time zone 'Asia/Tashkent') as end_ts
    from generate_series('2025-01-01'::timestamp,
                         '2025-06-01'::timestamp,
                         interval '1 month') as m
),
deltas as (
    -- net signed movement per account per Tashkent month
    select account_id,
           date_trunc('month', business_date)::date as ms,
           sum(signed_amount)                       as d
    from work.clean_tx
    group by 1, 2
),
grid as (
    select a.account_id,
           mo.month_end,
           a.opening_balance + coalesce(sum(dl.d), 0) as computed_balance,
           (a.opened_at < mo.end_ts
            and (a.closed_at is null or a.closed_at >= mo.start_ts)) as expected
    from nb.accounts a
    cross join months mo
    left join deltas dl
           on dl.account_id = a.account_id
          and dl.ms <= mo.month_start
    group by a.account_id, mo.month_end, a.opening_balance,
             a.opened_at, a.closed_at, mo.end_ts, mo.start_ts
),
joined as (
    select coalesce(g.account_id, s.account_id) as account_id,
           coalesce(g.month_end,  s.month_end)  as month_end,
           g.computed_balance,
           s.closing_balance                    as snapshot_balance,
           g.expected,
           (s.account_id is not null)           as has_snapshot
    from grid g
    full outer join nb.balance_snapshots s
           on s.account_id = g.account_id
          and s.month_end  = g.month_end
)
select account_id,
       month_end,
       computed_balance,
       snapshot_balance,
       snapshot_balance - computed_balance as delta,
       case
           when has_snapshot and coalesce(expected, false) = false then 'UNEXPECTED_SNAPSHOT'
           when expected and not has_snapshot                       then 'MISSING_SNAPSHOT'
           else 'MISMATCH'
       end as issue
from joined
where (has_snapshot and coalesce(expected, false) = false)
   or (expected and not has_snapshot)
   or (expected and has_snapshot and snapshot_balance <> computed_balance)
order by account_id, month_end;
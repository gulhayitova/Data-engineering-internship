-- task09.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

CREATE SCHEMA IF NOT EXISTS work;
SET search_path = work, nb, public;

with attempts as (
    -- one row per attempt: the earliest row of each idempotency key
    -- (a NULL key makes the row its own attempt)
    select distinct on (idempotency_key,
                        case when idempotency_key is null then txn_id end)
           account_id,
           created_at AS t,
           txn_id
    from nb.transactions
    where txn_type = 'purchase'
    order by idempotency_key,
             case when idempotency_key is null then txn_id end,
             created_at, txn_id
),
counted as (
    -- attempts in the closed window [t - 10 min, t] on the same account, counting itself
    select account_id, t, txn_id,
           count(*) over (
               partition by account_id
               order by t
               range between interval '10 minutes' preceding and current row
           ) as window_count
    from attempts
),
triggers as (
    select account_id, t, txn_id, window_count,
           t - lag(t) over (partition by account_id order by t, txn_id) as gap
    from counted
    where window_count >= 5
),
numbered as (
    -- start a new incident when the gap to the previous trigger exceeds 10 minutes
    select *,
           sum(case when gap is null or gap > interval '10 minutes'
                    then 1 else 0 end)
               over (partition by account_id order by t, txn_id) AS incident_no
    from triggers
)
select account_id,
       min(t)             as incident_start,
       max(t)             as incident_end,
       count(*)           as trigger_count,
       max(window_count)  as max_window_count
from numbered
group by account_id, incident_no
order by account_id, incident_start;
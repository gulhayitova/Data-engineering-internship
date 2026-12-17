-- task10.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

CREATE SCHEMA IF NOT EXISTS work;
SET search_path = work, nb, public;


with days as (
    -- one row per customer per active day (purchase or transfer_out on any account)
    select distinct a.customer_id, c.business_date as d
    from work.clean_transactions c
    join nb.accounts a on a.account_id = c.account_id
    where c.txn_type in ('purchase', 'transfer_out')
),
grp as (
    -- consecutive days get the same "island" key g
    select customer_id, d,
           d - (row_number() over (partition by customer_id order by d))::int as g
    from days
),
streaks as (
    select customer_id,
           min(d)   as streak_start,
           max(d)   as streak_end,
           count(*) as streak_length
    from grp
    group by customer_id, g
),
best as (
    -- each customer's longest streak; ties go to the earliest
    select distinct on (customer_id)
           customer_id, streak_start, streak_end, streak_length
    from streaks
    order by customer_id, streak_length desc, streak_start
)
select customer_id, streak_start, streak_end, streak_length
from best
order by streak_length desc, customer_id
limit 100;
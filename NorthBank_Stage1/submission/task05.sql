-- task05.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

CREATE SCHEMA IF NOT EXISTS work;
SET search_path = work, nb, public;

with purch as (
    -- one row per customer per Tashkent month in which they made a canonical purchase
    select a.customer_id,
           date_trunc('month', c.business_date::timestamp)::date as m
    from work.clean_tx c
    join nb.accounts a on a.account_id = c.account_id
    where c.txn_type = 'purchase'
    group by 1, 2
),
cohort as (
    -- each customer's cohort = month of their first purchase
    select customer_id, min(m) as cohort_month
    from purch
    group by customer_id
),
sizes as (
    select cohort_month, count(*) as cohort_size
    from cohort
    group by cohort_month
),
grid as (
    -- every cohort x offset 0..5 that doesn't go past June 2025
    select s.cohort_month,
           s.cohort_size,
           o as month_offset,
           (s.cohort_month + make_interval(months => o))::date as target_month
    from sizes s
    cross join generate_series(0, 5) as o
    where (s.cohort_month + make_interval(months => o))::date <= date '2025-06-01'
),
active as (
    -- how many customers of each cohort were active in each month
    select c.cohort_month, p.m as active_month, count(*) as n
    from cohort c
    join purch p on p.customer_id = c.customer_id
    group by c.cohort_month, p.m
)
select g.cohort_month,
       g.cohort_size,
       g.month_offset,
       coalesce(a.n, 0)                                          as active_customers,
       round(100.0 * coalesce(a.n, 0) / g.cohort_size, 2)        as retention_pct
from grid g
left join active a
       on a.cohort_month  = g.cohort_month
      and a.active_month  = g.target_month
order by g.cohort_month, g.month_offset;
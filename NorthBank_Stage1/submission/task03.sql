-- task03.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

CREATE SCHEMA IF NOT EXISTS work;
SET search_path = work, nb, public;

with run as materialized (
    select c.account_id, c.txn_id, c.posted_at,
           a.opening_balance
             + SUM(c.signed_amount) OVER w AS bal,
           a.overdraft_limit,
           row_number() over w as rn
    from work.clean_tx c
    join nb.accounts a on a.account_id = c.account_id
    window w as (partition by c.account_id order by c.posted_at, c.txn_id)
),
flagged as (
    select *, (bal < -overdraft_limit) as breached
    from run
),
first_breach as (
    select distinct on (account_id)
           account_id, txn_id, posted_at, bal, rn
    from flagged
    where breached
    order by account_id, rn
)
select fb.account_id,
       fb.txn_id        as first_breach_txn_id,
       fb.posted_at     as first_breach_at,
       fb.bal           as balance_at_breach,
       min(f.posted_at) as recovered_at
from first_breach fb
left join flagged f
       on f.account_id = fb.account_id
      and f.rn > fb.rn
      and not f.breached
group by fb.account_id, fb.txn_id, fb.posted_at, fb.bal
order by fb.account_id;
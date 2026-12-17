-- task01.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

-- task01 must also create the view work.clean_transactions (see TASKS.md, T1).
CREATE SCHEMA IF NOT EXISTS work;
SET search_path = work, nb, public;

drop view if exists work.clean_transactions;
drop view if exists work.posted_ranked;

create view work.posted_ranked as
select t.*,
       row_number() over w as rn,
       first_value(t.amount) over w as canon_amount
from nb.transactions t
where t.status = 'posted'
window w as (
    partition by t.idempotency_key,
                 case when t.idempotency_key is null then t.txn_id end
    order by t.created_at, t.txn_id
);

create view work.clean_transactions as
select r.txn_id, r.account_id, r.merchant_id, r.txn_type, r.amount,
       r.created_at, r.posted_at, r.idempotency_key,
       r.transfer_group_id, r.reversal_of_txn_id, r.source_system,
       case when r.txn_type in ('purchase', 'transfer_out', 'fee')
            then -r.amount else r.amount end as signed_amount,
       (r.posted_at at time zone 'Asia/Tashkent')::date as business_date
from work.posted_ranked r
where r.rn = 1
  and (r.txn_type <> 'reversal'
       or exists (select 1 from nb.transactions o
                  where o.txn_id = r.reversal_of_txn_id));

with pr as materialized (
    select txn_id, account_id, txn_type, amount, created_at, posted_at,
           reversal_of_txn_id, rn, canon_amount
    from work.posted_ranked
),
canon as (
    select c.*, o.txn_id as orig_id, o.amount as orig_amount
    from pr c
    left join nb.transactions o
           on c.txn_type = 'reversal'
          and o.txn_id = c.reversal_of_txn_id
    where c.rn = 1
),
clean as (
    select *
    from canon
    where txn_type <> 'reversal' or orig_id is not null
)
select 'DUPLICATE_RETRY'::text as issue, count(*) as row_count
from pr
where rn > 1 and amount = canon_amount

union all
select 'IDEMPOTENCY_CONFLICT', count(*)
from pr
WHERE rn > 1 AND amount <> canon_amount

union all
select 'ORPHAN_REVERSAL', count(*)
from canon
where txn_type = 'reversal' and orig_id is null

union all
select 'POSTED_BEFORE_CREATED', count(*)
from clean
where posted_at < created_at

union all
select 'POSTED_AFTER_ACCOUNT_CLOSED', count(*)
from clean c
join nb.accounts a on a.account_id = c.account_id
where c.posted_at > a.closed_at

union all
select 'REVERSAL_AMOUNT_MISMATCH', count(*)
from clean
where txn_type = 'reversal' and amount <> orig_amount

order by issue;
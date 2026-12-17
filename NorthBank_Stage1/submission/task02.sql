-- task02.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

CREATE SCHEMA IF NOT EXISTS work;
SET search_path = work, nb, public;

SET work_mem = '256MB';

-- Helper: canonical ledger + account currency.
-- Refresh: REFRESH MATERIALIZED VIEW work.clean_tx;  (rebuilt on every run of task01.sql)
drop materialized view if exists work.clean_tx;

create materialized view work.clean_tx as
select c.*, a.currency
from work.clean_transactions c
join nb.accounts a ON a.account_id = c.account_id;

analyze work.clean_tx;

with fx_dedup as (
	select distinct on (rate_date, currency, source)
		rate_date, currency, source, rate_to_usd
	from nb.fx_rates
	order by rate_date, currency, source, loaded_at desc
),
tx AS (
    SELECT business_date, txn_type, amount, currency
    FROM work.clean_tx
),
pairs as (
	select distinct business_date, currency
	from tx
),
fx_for_pairs as (
	select p.business_date, p.currency,
		case when p.currency = 'USD' then 1::numeric
			else f.rate_to_usd end as rate
	from pairs p
	left join lateral (
		select fd.rate_to_usd
		from fx_dedup fd
		where fd.currency = p.currency
			and fd.rate_date <= p.business_date
		order by (fd.rate_date = p.business_date) desc,
			(fd.source = 'ECB') desc,
			fd.rate_date desc
		limit 1
	) f on true
)
select t.business_date,
	t.txn_type,
	count(*) as txn_count,
	round(sum(t.amount * f.rate), 2) as volume_usd
from tx t
join fx_for_pairs f 
	on f.business_date = t.business_date
	and f.currency = t.currency
group by t.business_date, t.txn_type
order by t.business_date, t.txn_type

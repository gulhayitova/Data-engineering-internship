-- task06.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

CREATE SCHEMA IF NOT EXISTS work;
SET search_path = work, nb, public;

with fx_dedup as (
    select distinct on (rate_date, currency, source)
           rate_date, currency, source, rate_to_usd
    from nb.fx_rates
    order by rate_date, currency, source, loaded_at desc
),
tx as (
    -- R12: canonical posted purchase / refund / reversal rows with a merchant
    select c.merchant_id,
           c.business_date,
           date_trunc('month', c.business_date::timestamp)::date as month,
           c.txn_type,
           c.amount,
           c.currency
    from work.clean_tx c
    where c.merchant_id is not null
      and c.txn_type in ('purchase', 'refund', 'reversal')
),
pairs as (
    select distinct business_date, currency from tx
),
fx_for_pair as (
    -- R9 rate lookup, once per (date, currency)
    select p.business_date, p.currency,
           case when p.currency = 'USD' then 1::numeric
                else f.rate_to_usd end as rate
    from pairs p
    left join lateral (
        select r.rate_to_usd
        from fx_dedup r
        where r.currency = p.currency
          and r.rate_date <= p.business_date
        order by (r.rate_date = p.business_date) desc,
                 (r.source = 'ECB') desc,
                 r.rate_date desc
        limit 1
    ) f on true
),
net as (
    select m.country,
           t.month,
           t.merchant_id,
           sum(case when t.txn_type = 'purchase' then  t.amount * f.rate
                    else                              -t.amount * f.rate end) as net_raw
    from tx t
    join fx_for_pair f
      on f.business_date = t.business_date
     and f.currency      = t.currency
    join nb.merchants m on m.merchant_id = t.merchant_id
    group by m.country, t.month, t.merchant_id
),
ranked as (
    select country, month, merchant_id,
           round(net_raw, 2) as net_volume_usd,
           dense_rank() over (partition by country, month
                              order by round(net_raw, 2) desc) as merchant_rank,
           net_raw / nullif(sum(net_raw) over (partition by country, month), 0) as share_raw
    from net
)
select country,
       month,
       merchant_id,
       merchant_rank,
       net_volume_usd,
       round(share_raw, 4) as country_share
from ranked
where merchant_rank <= 3
order by country, month, merchant_rank, merchant_id;
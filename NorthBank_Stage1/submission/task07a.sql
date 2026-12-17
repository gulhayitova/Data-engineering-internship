-- task07a.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

with recursive fx_dedup as (
    select distinct on (rate_date, currency, source)
           rate_date, currency, source, rate_to_usd
    from nb.fx_rates
    order by rate_date, currency, source, loaded_at desc
),
tx as (
    select merchant_id, business_date, txn_type, amount, currency
    from work.clean_tx
    where merchant_id is not null
      and txn_type in ('purchase', 'refund', 'reversal')
),
pairs as (
    select distinct business_date, currency from tx
),
fx_for_pair as (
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
own as (
    -- own net volume per merchant for the whole period (unrounded)
    select t.merchant_id,
           sum(case when t.txn_type = 'purchase' then  t.amount * f.rate
                    else                              -t.amount * f.rate end) as own_raw
    from tx t
    join fx_for_pair f
      on f.business_date = t.business_date and f.currency = t.currency
    group by t.merchant_id
),
reach as (
    -- every merchant reachable from a root, walking DOWN the tree
    select merchant_id, merchant_id as root_merchant_id, 0 as depth
    from nb.merchants
    where parent_merchant_id is null
  union all
    select m.merchant_id, r.root_merchant_id, r.depth + 1
    from reach r
    join nb.merchants m on m.parent_merchant_id = r.merchant_id
),
anc as (
    -- (ancestor, descendant) pairs, including each node with itself
    select merchant_id as ancestor, merchant_id as node
    from reach
  union all
    select a.ancestor, m.merchant_id
    from anc a
    join nb.merchants m on m.parent_merchant_id = a.node
),
subtree as (
    select a.ancestor as merchant_id,
           sum(coalesce(o.own_raw, 0)) as subtree_raw
    from anc a
    left join own o on o.merchant_id = a.node
    group by a.ancestor
)
select r.merchant_id,
       r.root_merchant_id,
       r.depth,
       round(coalesce(o.own_raw, 0), 2) as own_net_usd,
       round(s.subtree_raw, 2)          as subtree_net_usd
from reach r
left join own o     on o.merchant_id = r.merchant_id
join subtree s      on s.merchant_id = r.merchant_id
order by r.merchant_id;
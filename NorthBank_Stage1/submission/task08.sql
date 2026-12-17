-- task08.sql — see TASKS.md for the exact expected columns and order.
-- Create helper objects only in schema `work`. The LAST statement that returns rows is graded.

create schema if not exists work;
set search_path = work, nb, public;

-- Helper table: completed transfers (R11). Rebuilt every time this file runs.
drop table if exists work.xfer;

create table work.xfer as
select o.transfer_group_id,
       o.account_id::bigint as from_acc,
       i.account_id::bigint as to_acc,
       o.amount             as amount,
       o.posted_at          as out_at,
       i.posted_at          as in_at
from work.clean_tx o
join work.clean_tx i
  on i.transfer_group_id = o.transfer_group_id
 and i.txn_type = 'transfer_in'
where o.txn_type = 'transfer_out'
  and o.transfer_group_id is not null;

create index if not exists xfer_from_idx on work.xfer (from_acc, out_at);
analyze work.xfer;

with recursive chains as (
    -- Hop 1: transfer out of the alert account within 72 h of the alert
    select al.alert_id,
           array[al.account_id::bigint, x.to_acc] as path,
           1                                      as hops,
           x.out_at                               as first_out_at,
           x.in_at                                as last_in_at,
           x.amount                               as last_amount
    from nb.aml_alerts al
    join work.xfer x
      on x.from_acc = al.account_id
     and x.out_at >= al.alert_ts
     and x.out_at <= al.alert_ts + interval '72 hours'
    where x.to_acc <> al.account_id

    union all

    -- Hop n+1: leave the receiving account within 24 h, keeping 50-100% of the amount
    select c.alert_id,
           c.path || x.to_acc,
           c.hops + 1,
           c.first_out_at,
           x.in_at,
           x.amount
    from chains c
    join work.xfer x
      on x.from_acc = c.path[array_length(c.path, 1)]
     and x.out_at >  c.last_in_at
     and x.out_at <= c.last_in_at + interval '24 hours'
     and x.amount >= 0.5 * c.last_amount
     and x.amount <= c.last_amount
    where c.hops < 5
      and x.to_acc <> all (c.path)
)
select c.alert_id,
       c.path,
       c.hops,
       c.first_out_at,
       c.last_in_at,
       c.last_amount as final_amount
from chains c
where c.hops >= 2
  and not exists (
        select 1
        from chains d
        where d.alert_id = c.alert_id
          and d.hops > c.hops
          and d.path[1 : c.hops + 1] = c.path
      )
order by c.alert_id, c.path;
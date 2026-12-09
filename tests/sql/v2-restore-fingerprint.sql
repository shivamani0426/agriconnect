-- Stable row fingerprints for the synthetic backup and its restored copy.
select format(
 'select %L,count(*),md5(coalesce(string_agg(to_jsonb(row_data)::text,'''' order by to_jsonb(row_data)::text collate "C"),'''')) from %I.%I row_data',
 schemaname||'.'||tablename,schemaname,tablename)
from pg_tables
where schemaname in ('auth','private','public','storage')
order by schemaname,tablename
\gexec

select format('select %L,last_value,is_called from %I.%I',
 schemaname||'.'||sequencename,schemaname,sequencename)
from pg_sequences
where schemaname in ('auth','private','public','storage')
order by schemaname,sequencename
\gexec

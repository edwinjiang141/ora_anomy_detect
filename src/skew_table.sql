set feedback off
select 'drop table dmuser.'||table_name|| ' purge;' from dba_tables where table_name like 'ODMR$%'  and owner='DMUSER';

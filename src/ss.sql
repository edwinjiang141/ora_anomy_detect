set echo off
set feedback off
set linesize 1000
set pagesize 0
set sqlprompt ¡®¡¯
set trimspool on
spool /oracle/dm_script/result.sql
@/oracle/dm_script/skew_table.sql
spool off

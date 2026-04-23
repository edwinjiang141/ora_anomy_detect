create or replace procedure ORA_AWR_CPU_DATA(dbid_ number,inst_id_ number) AUTHID CURRENT_USER as
     SQLERRM_ varchar2(4000);
BEGIN
	for cur in (select *
					from (
							  with db_cpu as (
							  select instance_number,dbid,snap_id,lag_value/1e6 as lag_value,snap_end_time
							  from(
							  select sp.INSTANCE_NUMBER,sp.dbid,
							sp.snap_id, to_char(begin_interval_time,'yyyy-mm-dd hh24:mi:ss') as snap_begin_time,to_char(end_interval_time,  'yyyy-mm-dd hh24:mi:ss') as snap_end_time, 
							(cast(end_interval_time as date)-cast(begin_interval_time as date))*24*60 as interval_min,
							value - lag(value) over (partition by sp.instance_number,stat_name order by sp.snap_id) as lag_value,
							sy.stat_name
							from dba_hist_snapshot sp, dba_hist_sys_time_model sy
							where sp.snap_id=sy.snap_id
							  and sp.instance_number=sy.instance_number
							  and sy.stat_name='DB CPU'
							  )),
							  sql_stat as(
							  select rownum as rn,v.* from (
							  select snap_id,instance_number,ELAPSED_TIME_DELTA/1e6 ELAPSED_TIME_DELTA,dbid,sql_id,plan_hash_value
							  from dba_hist_sqlstat
					   order by ELAPSED_TIME_DELTA desc)v)
					   select  a.snap_id,a.instance_number,nvl(round(ELAPSED_TIME_DELTA/lag_value,1),0) as ration,lag_value,ELAPSED_TIME_DELTA,b.dbid,b.sql_id,b.plan_hash_value,a.snap_end_time
							  --,ROW_NUMBER() OVER (PARTITION BY b.dbid,b.instance_number ORDER BY CPU_TIME_DELTA DESC) AS RC
					   from db_cpu a,sql_stat b
					   where a.snap_id=b.snap_id
					   and   a.instance_number = b.instance_number
					   and   a.dbid=b.dbid
                       and   a.dbid=dbid_
					   and   a.instance_number=inst_id_
					   order by ration desc
					  )a where ration > 0.3 and ration <1) loop
		BEGIN
			insert into topsql_cpu_result_his(GATH_TIME,DB_NAME,dbid,INST_ID,sql_id,plan_hash_value,CPU_DELTA_DATA,ration,type,source) values(to_date(cur.snap_end_time,'yyyy-mm-dd hh24:mi:ss'),'',dbid_,inst_id_,cur.sql_id,cur.plan_hash_value,cur.lag_value,cur.ration,'T','AWR');
		    for eve in (select event,WAIT_CLASS,count(*) as cnt from DBA_HIST_ACTIVE_SESS_HISTORY  where sql_id=cur.sql_id and snap_id=cur.snap_id group by event,wait_class) loop
			 insert into outlier_sql_event(GATH_TIME,DB_NAME,dbid,INST_ID,SESSION_ID,SQL_ID,event,WAIT_CLASS,count,type) values(to_date(cur.snap_end_time,'yyyy-mm-dd hh24:mi:ss'),'',dbid_,inst_id_,null,cur.sql_id,eve.event,eve.WAIT_CLASS,eve.cnt,'AWR');
			end loop;
		Exception
			when others then
			    SQLERRM_ := SQLERRM||':'||SQLCODE||':'||dbid_||':'||inst_id_||':'||cur.sql_id||':'||cur.plan_hash_value||':'||cur.snap_end_time;
				insert into message_log (log_date,module,msg) values(sysdate,'ORA_AWR_CPU_DATA',SQLERRM_);
		END;
	end loop;
END;
/
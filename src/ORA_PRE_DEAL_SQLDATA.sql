create or replace PROCEDURE ORA_PRE_DEAL_SQLDATA (gath_time_ timestamp,db_name_ varchar2,dbid_ number,inst_id_ number,op_time_ timestamp) AUTHID CURRENT_USER as
    v_sql CLOB;
    v_max_gath_time timestamp;
    v_max_pre_gath_time timestamp;
    v_cpu number;
    v_execs number;
    v_elap number;
    v_buffer number;
    v_disk number;
    v_rows number;
    v_pre_cpu number :=0;
    v_pre_execs number :=0;
    v_pre_elap number :=0;
    v_pre_buffer number :=0;
    v_pre_disk number :=0;
    v_pre_rows number :=0;
    execs_ number :=1;
    v_interval_day number :=0;
    v_hist_gath_time timestamp;
    skewness_ number :=0;
    std_      number :=0;
    avg_      number :=0;
    esm_low_ number :=0;
    esm_high_ number :=0;
    SQLERRM_ varchar2(4000);
    awr_status_ varchar2(5);
    PROCEDURE execSQL(p_sql CLOB) IS
        curid         INTEGER;
        ignoreid      INTEGER;    
      BEGIN
        curid := DBMS_SQL.OPEN_CURSOR;
        DBMS_SQL.PARSE(curid, p_sql, DBMS_SQL.NATIVE);
        ignoreid := DBMS_SQL.EXECUTE(curid);
        DBMS_SQL.CLOSE_CURSOR(curid);
      EXCEPTION WHEN OTHERS THEN
        IF DBMS_SQL.IS_OPEN(curid) THEN
          DBMS_SQL.CLOSE_CURSOR(curid);
        END IF;
        RAISE;
      END;
begin
    execute immediate 'alter session set nls_date_format=''yyyy-mm-dd hh24:mi''';
    select max(gath_time) into v_max_gath_time from top_sql_data; 
    insert into opslog(gath_time,dbid,inst_id,step,func,optime) values (gath_time_,dbid_,inst_id_,1,'ORA_PRE_DEAL_SQLDATA  Begin',op_time_);
    for sql_cur in (select distinct sql_id,plan_hash_value from top_sql_data where dbid=dbid_ and inst_id=inst_id_) loop
        for cur in (select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,PARSING_SCHEMA_NAME,cpus_delta,
            case when execs_delta < 1 then 1
                 else execs_delta end execs_delta,
                elap_s_delta,buffers_delta,disk_reads_delta,row_proc_delta,nvl(inter_val,1) inter_val from (
                select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,PARSING_SCHEMA_NAME,
                    cpu_s-lag(cpu_s) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time) cpus_delta,
                    execs-lag(execs) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time) execs_delta,
                    gath_time-lag(gath_time) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time) gath_delta,
                    case when ((24*60*extract(day from (gath_time-lag(gath_time) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time))) + 60 * extract(hour from (gath_time-lag(gath_time) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time)))+ extract(minute from (gath_time-lag(gath_time) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time))))/20) < 1 then 1
                         else ((24*60*extract(day from (gath_time-lag(gath_time) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time))) + 60 * extract(hour from (gath_time-lag(gath_time) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time)))+ extract(minute from (gath_time-lag(gath_time) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time))))/20) end inter_val,
                    elap_s-lag(elap_s) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time) elap_s_delta,
                    buffers-lag(buffers) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time) buffers_delta,
                    disk_reads-lag(disk_reads) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time) disk_reads_delta,
                    ROWS_PROCESSED-lag(ROWS_PROCESSED) over (partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time) row_proc_delta,
                    row_number() over(partition by dbid,inst_id,sql_id,plan_hash_value order by gath_time desc) as rn
                    from top_sql_data  where dbid=dbid_ and inst_id=inst_id_ and sql_id=sql_cur.sql_id and plan_hash_value=sql_cur.plan_hash_value)
                    where rn =1 and cpus_delta>=0 and execs_delta>=0 and elap_s_delta>=0 and buffers_delta >=0 and disk_reads_delta>=0) loop
            begin
                v_pre_cpu :=0;
                v_pre_execs :=0;
                v_pre_elap :=0;
                v_pre_buffer :=0;
                v_pre_disk :=0;
                v_pre_rows :=0;
                execs_ := 1;
                
               
                if (cur.cpus_delta is null) and (cur.gath_time = v_max_gath_time) then
                    select EXECS into v_execs from top_sql_data where gath_time=cur.gath_time and dbid=cur.dbid and inst_id=cur.inst_id and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;

                    if (v_execs =1 or v_execs=0) then
                        v_sql := 'insert into top_sql_delta_data (GATH_TIME,DB_NAME,DBID,INST_ID,SQL_ID,plan_hash_value,PARSING_SCHEMA_NAME,cpus_delta,execs_delta,elap_s_delta,buffers_delta,disk_reads_delta,inter_val) 
                        select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,PARSING_SCHEMA_NAME,cpu_s,execs,elap_s,buffers,disk_reads,1 from top_sql_data 
                        where dbid='''||dbid_||''' and inst_id='||inst_id_||' and gath_time='''||cur.gath_time||''' and sql_id='''||cur.sql_id||''' and plan_hash_value='||cur.plan_hash_value;
                        execSQL(v_sql); 
                     else
                        select max(gath_time) into v_max_pre_gath_time from top_sql_delta_data where dbid=cur.dbid and inst_id=cur.inst_id and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;
                        select nvl(cpus_delta,0),nvl(execs_delta,0),nvl(elap_s_delta,0),nvl(buffers_delta,0),nvl(disk_reads_delta,0),nvl(row_proc_delta,0) into 
                        v_pre_cpu,v_pre_execs,v_pre_elap,v_pre_buffer,v_pre_disk,v_pre_rows from top_sql_delta_data where gath_time=v_max_pre_gath_time
                        and dbid=cur.dbid and inst_id=cur.inst_id and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;
                        
                        select max(gath_time) into v_max_gath_time from top_sql_data where dbid=cur.dbid and inst_id=cur.inst_id and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;
                        select nvl(cpu_s,0),nvl(execs,0),nvl(elap_s,0),nvl(buffers,0),nvl(disk_reads,0),nvl(ROWS_PROCESSED,0) into 
                        v_cpu,v_execs,v_elap,v_buffer,v_disk,v_rows from top_sql_data
                        where gath_time = v_max_gath_time and dbid=cur.dbid and inst_id=cur.inst_id and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;
                        
                        if (v_execs-v_pre_execs) =0 then
                            execs_:=1;
                        else
                            execs_ := v_execs-v_pre_execs;
                        end if;
    
                        insert into top_sql_delta_data(GATH_TIME,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,PARSING_SCHEMA_NAME,cpus_delta,execs_delta,elap_s_delta,buffers_delta,disk_reads_delta,row_proc_delta,inter_val) 
                        values(cur.gath_time,cur.db_name,cur.dbid,cur.inst_id,cur.sql_id,cur.plan_hash_value,cur.PARSING_SCHEMA_NAME,(v_cpu-v_pre_cpu),v_execs-v_pre_execs,(v_elap-v_pre_elap),(v_buffer-v_pre_buffer),(v_disk-v_pre_disk),(v_rows-v_pre_rows),cur.inter_val);
                    end if;

                elsif (cur.cpus_delta is not null) then

                       if (cur.execs_delta > 1) then
                            insert into top_sql_delta_data(GATH_TIME,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,PARSING_SCHEMA_NAME,cpus_delta,execs_delta,elap_s_delta,buffers_delta,disk_reads_delta,row_proc_delta,inter_val) 
                            values (cur.gath_time,cur.db_name,cur.dbid,cur.inst_id,cur.sql_id,cur.plan_hash_value,cur.PARSING_SCHEMA_NAME,cur.cpus_delta,cur.execs_delta,cur.elap_s_delta,cur.buffers_delta,cur.disk_reads_delta,cur.row_proc_delta,cur.inter_val);  

                       elsif (cur.execs_delta = 0 and (cur.cpus_delta <> 0 or  cur.elap_s_delta <> 0 or cur.buffers_delta <> 0 or cur.disk_reads_delta <> 0)) then
                            select max(gath_time) into v_max_pre_gath_time from top_sql_delta_data where dbid=cur.dbid and inst_id=cur.inst_id and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;
                            --dbms_output.put_line('sql id:'||cur.sql_id||'gath_time:'||cur.gath_time||',buffers:'||cur.buffers_delta);
                            update top_sql_delta_data
                            set gath_time=cur.gath_time,
                                cpus_delta = nvl(cpus_delta,0)+cur.cpus_delta,
                                elap_s_delta = nvl(elap_s_delta,0)+cur.elap_s_delta,
                                buffers_delta = nvl(buffers_delta,0)+cur.buffers_delta,
                                disk_reads_delta = nvl(disk_reads_delta,0)+cur.disk_reads_delta,
                                row_proc_delta = nvl(row_proc_delta,0)+cur.row_proc_delta
                            where gath_time=v_max_pre_gath_time and dbid=cur.dbid and inst_id=cur.inst_id and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;
                            commit;

                       elsif (cur.cpus_delta=0 and (cur.execs_delta=0 or cur.execs_delta<>0) and cur.elap_s_delta=0 and cur.buffers_delta=0 and cur.disk_reads_delta=0) then
                            select max(gath_time) into v_max_gath_time from top_sql_data where dbid=cur.dbid and inst_id=cur.inst_id and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;
                            delete from top_sql_data where gath_time =v_max_gath_time and dbid=cur.dbid and inst_id=cur.inst_id and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;

                       else
                            insert into top_sql_delta_data(GATH_TIME,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,PARSING_SCHEMA_NAME,cpus_delta,execs_delta,elap_s_delta,buffers_delta,disk_reads_delta,row_proc_delta,inter_val) 
                            values (cur.gath_time,cur.db_name,cur.dbid,cur.inst_id,cur.sql_id,cur.plan_hash_value,cur.PARSING_SCHEMA_NAME,cur.cpus_delta,cur.execs_delta,cur.elap_s_delta,cur.buffers_delta,cur.disk_reads_delta,cur.row_proc_delta,cur.inter_val);  
                       end if;
                end if;
            exception
            when NO_DATA_FOUND then
                null;
            when others then
                if SQLCODE = '-1' then 
                    null;
                else
                    SQLERRM_ := 'STEP1 SQLID:'||cur.sql_id||':'||'gath time:'||gath_time_||':'||SQLERRM||':'||SQLCODE;
                    insert into message_log (log_date,module,msg) values(sysdate,'ORA_PRE_DEAL_SQLDATA',SQLERRM_);
                end if;
            end;
          end loop;  
        end loop;
        
        for cur_delta in (select distinct sql_id,plan_hash_value from top_sql_delta_data where dbid=dbid_ and inst_id=inst_id_) loop
            begin
                  begin 
                      select nvl(round(max(gath_time+8)-min(gath_time+8),1),0) into v_interval_day from top_sql_delta_data
                      where dbid=dbid_ and inst_id=inst_id_ and sql_id=cur_delta.sql_id and plan_hash_value=cur_delta.plan_hash_value;
                  exception
                    when NO_DATA_FOUND then
                        null;
                    when others then
                        SQLERRM_ := 'STEP2 SQLID:'||cur_delta.sql_id||':'||'gath time:'||gath_time_||':'||SQLERRM||':'||SQLCODE;
                        insert into message_log (log_date,module,msg) values(sysdate,'ORA_PRE_DEAL_SQLDATA',SQLERRM_);
                    end;
                  
                  begin
                    select max(END_INTERVAL_TIME) into v_hist_gath_time from dba_hist_snapshot where dbid=dbid_ and instance_number=inst_id_ ;
                  exception
                    when NO_DATA_FOUND then
                        null;
                    when others then
                        SQLERRM_ := 'STEP3 SQLID:'||cur_delta.sql_id||':'||'gath time:'||gath_time_||':'||SQLERRM||':'||SQLCODE;
                        insert into message_log (log_date,module,msg) values(sysdate,'ORA_PRE_DEAL_SQLDATA',SQLERRM_);
                    end;
                    
                  begin
                    select distinct status into awr_status_ from top_sql_awr_status where dbid=dbid_ and inst_id=inst_id_ and sql_id=cur_delta.sql_id and plan_hash_value=cur_delta.plan_hash_value;
                  exception
                    when NO_DATA_FOUND then
                        awr_status_ :='NO';
                    when others then
                        if SQLCODE = '-1' then 
                            null;
                        else
                            SQLERRM_ := 'STEP4 SQLID:'||cur_delta.sql_id||':'||'gath time:'||gath_time_||':'||SQLERRM||':'||SQLCODE;
                            insert into message_log (log_date,module,msg) values(sysdate,'ORA_PRE_DEAL_SQLDATA',SQLERRM_);
                        end if;
                    end;
                  
                  if v_interval_day < 8 and awr_status_ = 'NO' then
                  
                      begin
                       delete from top_sql_delta_data_awr where dbid=dbid_ and inst_id=inst_id_ and SQL_ID=cur_delta.sql_id and plan_hash_value=cur_delta.plan_hash_value;
                      exception
                        when NO_DATA_FOUND then
                            null;
                        when others then
                            SQLERRM_ := 'STEP5 SQLID:'||cur_delta.sql_id||':'||'gath time:'||gath_time_||':'||SQLERRM||':'||SQLCODE;
                            insert into message_log (log_date,module,msg) values(sysdate,'ORA_PRE_DEAL_SQLDATA',SQLERRM_);
                        end;
                    
                       for cur_delta_his in (select gath_time,dbid,instance_number,PARSING_SCHEMA_NAME,sql_id,plan_hash_value,inter_val,
                                        CPU_TIME_DELTA/inter_val cpus_delta,
                                        decode(round(EXECUTIONS_DELTA/inter_val),0,1,round(EXECUTIONS_DELTA/inter_val)) execs_delta,
                                        ELAPSED_TIME_DELTA/inter_val elap_s_delta,
                                        BUFFER_GETS_DELTA/inter_val buffers_delta,
                                        DISK_READS_DELTA/inter_val disk_reads_delta,
                                        ROWS_PROCESSED_DELTA/inter_val row_proc_delta
                                        from(
                                        select  b.END_INTERVAL_TIME gath_time,a.dbid,a.instance_number,a.PARSING_SCHEMA_NAME,a.sql_id,a.plan_hash_value,
                                            case when ((24*60*extract(day from (END_INTERVAL_TIME-lag(END_INTERVAL_TIME) over (partition by a.dbid,a.instance_number,a.sql_id,a.plan_hash_value order by END_INTERVAL_TIME)))+60 * extract(hour from (b.END_INTERVAL_TIME-lag(b.END_INTERVAL_TIME) over (partition by a.dbid,a.instance_number,a.sql_id,a.plan_hash_value order by b.END_INTERVAL_TIME)))+ extract(minute from (b.END_INTERVAL_TIME-lag(b.END_INTERVAL_TIME) over (partition by a.dbid,a.instance_number,a.sql_id,a.plan_hash_value order by b.END_INTERVAL_TIME))))/5) <1 then 1
                                                 else ((24*60*extract(day from (END_INTERVAL_TIME-lag(END_INTERVAL_TIME) over (partition by a.dbid,a.instance_number,a.sql_id,a.plan_hash_value order by END_INTERVAL_TIME)))+60 * extract(hour from (b.END_INTERVAL_TIME-lag(b.END_INTERVAL_TIME) over (partition by a.dbid,a.instance_number,a.sql_id,a.plan_hash_value order by b.END_INTERVAL_TIME)))+ extract(minute from (b.END_INTERVAL_TIME-lag(b.END_INTERVAL_TIME) over (partition by a.dbid,a.instance_number,a.sql_id,a.plan_hash_value order by b.END_INTERVAL_TIME))))/5) end inter_val,
                                            round(a.CPU_TIME_DELTA/1e6) CPU_TIME_DELTA,
                                            a.EXECUTIONS_DELTA EXECUTIONS_DELTA,
                                            round(a.ELAPSED_TIME_DELTA/1e6) ELAPSED_TIME_DELTA,
                                            a.BUFFER_GETS_DELTA BUFFER_GETS_DELTA,
                                            a.DISK_READS_DELTA DISK_READS_DELTA,
                                            a.ROWS_PROCESSED_DELTA ROWS_PROCESSED_DELTA
                                            from dba_hist_sqlstat a ,dba_hist_snapshot b
                                            where a.dbid=dbid_
                                            and   a.instance_number=inst_id_
                                            and   a.sql_id = cur_delta.sql_id
                                            and   a.plan_hash_value = cur_delta.plan_hash_value
                                            and   a.PARSING_SCHEMA_NAME not in ('SYS','SYSTEM','DBSNMP','DMUSER','MDSYS','ODMRSYS')
                                            and   b.END_INTERVAL_TIME >= to_date(to_char(v_hist_gath_time,'yyyy-mm-dd')) - 4
                                            and   a.snap_id=b.snap_id
                                            and   a.instance_number=b.instance_number
                                            and   a.dbid=b.dbid)) loop
                        
                        insert into top_sql_delta_data(GATH_TIME,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,PARSING_SCHEMA_NAME,cpus_delta,execs_delta,elap_s_delta,buffers_delta,disk_reads_delta,row_proc_delta,inter_val) 
                        values (cur_delta_his.gath_time,db_name_,cur_delta_his.dbid,cur_delta_his.instance_number,cur_delta_his.sql_id,cur_delta_his.plan_hash_value,cur_delta_his.PARSING_SCHEMA_NAME,cur_delta_his.cpus_delta,cur_delta_his.execs_delta,cur_delta_his.elap_s_delta,cur_delta_his.buffers_delta,cur_delta_his.disk_reads_delta,cur_delta_his.row_proc_delta,cur_delta_his.inter_val);
                        
                        insert into top_sql_delta_data_awr(GATH_TIME,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,PARSING_SCHEMA_NAME,cpus_delta,execs_delta,elap_s_delta,buffers_delta,disk_reads_delta,row_proc_delta,inter_val) 
                        values (cur_delta_his.gath_time,db_name_,cur_delta_his.dbid,cur_delta_his.instance_number,cur_delta_his.sql_id,cur_delta_his.plan_hash_value,cur_delta_his.PARSING_SCHEMA_NAME,cur_delta_his.cpus_delta,cur_delta_his.execs_delta,cur_delta_his.elap_s_delta,cur_delta_his.buffers_delta,cur_delta_his.disk_reads_delta,cur_delta_his.row_proc_delta,cur_delta_his.inter_val);  
                       
                       commit;
                       end loop;
                   
--                       ORA_TOPSQL_SKEW_BUFFER_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',skewness_,std_,avg_);
--                       ORA_TOPSQL_ESM_BUFFER_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',esm_low_,esm_high_);
                       
                       ORA_TOPSQL_SKEW_BUFFER_PER_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',skewness_,std_,avg_);
                       ORA_TOPSQL_ESM_BUFFER_PER_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',esm_low_,esm_high_);
                       
                       ORA_TOPSQL_SKEW_CPU_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',skewness_,std_,avg_);
                       ORA_TOPSQL_ESM_CPU_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',esm_low_,esm_high_);
                       
--                       ORA_TOPSQL_SKEW_DISK_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',skewness_,std_,avg_);
--                       ORA_TOPSQL_ESM_DISK_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',esm_low_,esm_high_);
                       
                       ORA_TOPSQL_SKEW_DISK_PER_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',skewness_,std_,avg_);
                       ORA_TOPSQL_ESM_DISK_PER_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',esm_low_,esm_high_);
                       
                       ORA_TOPSQL_SKEW_ELAP_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',skewness_,std_,avg_);
                       ORA_TOPSQL_ESM_ELAP_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',esm_low_,esm_high_);
                       
                       ORA_TOPSQL_SKEW_EXECS_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',skewness_,std_,avg_);
                       ORA_TOPSQL_ESM_EXECS_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'AWR',esm_low_,esm_high_);
                       
                       insert into top_sql_awr_status values(db_name_,dbid_,inst_id_,cur_delta.sql_id,cur_delta.plan_hash_value,'YES');
                       commit;
                  end if;
                  
               exception
                when NO_DATA_FOUND then
                    null;
                when others then
                    if SQLCODE = '-1' then
                        null;
                    else
                        SQLERRM_ := 'STEP6 SQLID:'||cur_delta.sql_id||':'||'gath time:'||gath_time_||':'||SQLERRM||':'||SQLCODE;
                        insert into message_log (log_date,module,msg) values(sysdate,'ORA_PRE_DEAL_SQLDATA',SQLERRM_);
                    end if;    
                end;
            end loop;
            insert into opslog(gath_time,dbid,inst_id,step,func,optime) values (gath_time_,dbid_,inst_id_,1,'ORA_PRE_DEAL_SQLDATA END',sysdate);
            insert into top_sql_delta_data_hist
             select * from top_sql_delta_data where (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE) 
             not in (select gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE from top_sql_delta_data_hist);
end;
/
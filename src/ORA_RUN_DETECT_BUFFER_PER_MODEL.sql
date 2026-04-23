create or replace procedure ORA_RUN_DETECT_BUFFER_PER_MODEL(db_name_ varchar2,dbid_ number,inst_id_ number,gath_time_ timestamp,op_time_ timestamp) AUTHID CURRENT_USER as
     outlier_buffer number :=0;
     min_buffer number :=0;
     skewness_ number :=0;
     std_      number :=0;
     avg_      number  :=0;
     esm_low_ number :=0;
     esm_high_ number :=0;
     esm_low_new_ number :=0;
     esm_high_new_ number :=0;
     skew_value_ number :=0;
     std_value_  number :=0;
     avg_value_  number :=0;
     value_delta_ number :=0;
     buffers_delta_ number :=0;
     delta_time_ timestamp;
     SQLERRM_   varchar2(4000);
     model_name_ varchar2(128);
     v_sql CLOB;
     ratio_ number := 0.1;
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
BEGIN
    insert into opslog(gath_time,dbid,inst_id,step,func,optime) values (gath_time_,dbid_,inst_id_,2,'ORA_RUN_DETECT_BUFFER_PER_MODEL begin',op_time_);  
    
    begin
     DELETE FROM TOPSQL_BUFFER_PER_RESULT WHERE DBID=dbid_ and inst_id=inst_id_;
    Exception
            WHEN NO_DATA_FOUND THEN
               null;
            WHEN OTHERS THEN
               null; 
            end;
    
    begin
     select distinct value into ratio_ from asset_config where dbid=dbid_  and inst_id=inst_id_  and param_name='top_sql_alarm_rate';
    Exception
            WHEN NO_DATA_FOUND THEN
               null;
            WHEN OTHERS THEN
               null; 
            end;
            
         
    for cur in (select distinct sql_id,plan_hash_value from top_sql_delta_data where dbid=dbid_ and inst_id=inst_id_ and sql_id not in (select distinct sql_id from sql_ignore where dbid=dbid_ and inst_id=inst_id_)) loop
      begin
        model_name_ := 'ORA_RUN_DETECT_BUFFER_PER_MODEL'||dbid_||inst_id_||cur.sql_id||cur.plan_hash_value;
        DELETE FROM top_sql_data_temp;
        insert into top_sql_data_temp(gath_time,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,delta_data)
        select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,buffers_delta/decode(execs_delta,0,1,execs_delta) from top_sql_delta_data where dbid=dbid_ and inst_id=inst_id_ and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value;
        
        begin 
            select skew_value,std_value,avg_value into skew_value_,std_value_,avg_value_ from (select skew_value,std_value,avg_value from topsql_skew_data where dbid=dbid_ and inst_id = inst_id_ and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value and type='BUFFER_PEREXE' order by gath_time desc) where rownum<2;
        exception
            when NO_DATA_FOUND then
                skew_value_ :=0;
                std_value_ :=0;
                avg_value_ :=0;
            end;
        
        begin
        ORA_TOPSQL_SKEW_BUFFER_PER_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur.sql_id,cur.plan_hash_value,'MEM',skewness_,std_,avg_);
        exception
            when NO_DATA_FOUND then
                skewness_:=0;
            end;
        
        --insert into message_log (log_date,module,msg) values(sysdate,'ZJ_RUN_DETECT_BUFFER_MODEL','sql_id '||cur.sql_id||' std:'||std_||' skewness:'||skewness_);
        begin 
            select high_esm into esm_high_  from (select high_esm from topsql_esm_data where dbid=dbid_ and inst_id = inst_id_ and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value and type='BUFFER_PEREXE' order by gath_time desc) where rownum<2;
            --ZJ_TOPSQL_ESM_BUFFER_MODEL(db_name_,inst_id_,cur.sql_id,esm_low_,esm_high_);
        exception
            when NO_DATA_FOUND then
                esm_high_:= null;
            end;
        
        ORA_TOPSQL_ESM_BUFFER_PER_MODEL(gath_time_,db_name_,dbid_,inst_id_,cur.sql_id,cur.plan_hash_value,'MEM',esm_low_new_,esm_high_new_);
        --insert into message_log (log_date,module,msg) values(sysdate,'ZJ_RUN_DETECT_BUFFER_MODEL','sql_id '||cur.sql_id||' std:'||std_||' skew_value_:'||skew_value_);
        
        if abs(round(skewness_,1)) > abs(round(skew_value_,1)) and abs(skewness_) >= 0.5 then
            --insert into message_log (log_date,module,msg) values(sysdate,'ZJ_RUN_DETECT_BUFFER_MODEL','skewvalue:'||skew_value_||' skewness:'||skewness_);
            begin
                DBMS_DATA_MINING.DROP_MODEL(model_name_);
                Exception
                    WHEN OTHERS THEN
                       null; 
                end;
            DBMS_DATA_MINING.CREATE_MODEL(
              model_name          => model_name_,
              mining_function     => dbms_data_mining.classification,
              data_table_name     => 'top_sql_data_temp',
              case_id_column_name => 'GATH_TIME',
              target_column_name  => NULL,
              settings_table_name => 'svmo_topsql_settings');
            dbms_output.put_line('1');
            v_sql:= 'select delta_data,gath_time from (select delta_data,gath_time from (select delta_data,to_date(to_char(gath_time,''yyyy-mm-dd hh24:mi:ss''),''yyyy-mm-dd hh24:mi:ss'') gath_time FROM dmuser.top_sql_data_temp where PREDICTION('||model_name_||'  USING *)= 0 order by delta_data desc) where rownum=1)';
            --select delta_data into outlier_buffer from (select delta_data from (select delta_data FROM dmuser.top_sql_data_temp where PREDICTION(model_name_ USING *)= 0 order by delta_data desc) where rownum=1);
            EXECUTE IMMEDIATE v_sql into outlier_buffer,delta_time_;
            --dbms_output.put_line(v_sql);
            select min(delta_data) into min_buffer from top_sql_data_temp;

            while (outlier_buffer=min_buffer) loop
                --delete from top_sql_delta_data where db_name=db_name_ and inst_id=inst_id_ and sql_id=sql_id_ and buffers_delta=min_buffer;
                delete from top_sql_data_temp where delta_data=min_buffer;
                DBMS_DATA_MINING.DROP_MODEL(model_name_);
                DBMS_DATA_MINING.CREATE_MODEL(
                  model_name          => model_name_,
                  mining_function     => dbms_data_mining.classification,
                  data_table_name     => 'top_sql_data_temp',
                  case_id_column_name => 'GATH_TIME',
                  target_column_name  => NULL,
                  settings_table_name => 'svmo_topsql_settings');
                v_sql:= 'select delta_data,gath_time from (select delta_data,gath_time from (select delta_data,to_date(to_char(gath_time,''yyyy-mm-dd hh24:mi:ss''),''yyyy-mm-dd hh24:mi:ss'') gath_time FROM dmuser.top_sql_data_temp where PREDICTION('||model_name_||'  USING *)= 0 order by delta_data desc) where rownum=1)';
                --select delta_data into outlier_buffer from (select delta_data from (select delta_data FROM dmuser.top_sql_data_temp where PREDICTION(model_name_ USING *)= 0 order by delta_data desc) where rownum=1);
                EXECUTE IMMEDIATE v_sql into outlier_buffer,delta_time_;
                select min(delta_data) into min_buffer from top_sql_data_temp;
            end loop;
            
     

            --insert into message_log (log_date,module,msg) values(sysdate,'ZJ_RUN_DETECT_BUFFER_MODEL','outlier_buffer'||outlier_buffer);
            --insert into message_log (log_date,module,msg) values(sysdate,'ORA_RUN_DETECT_BUFFER_PER_MODEL','gath_time'||to_char(gath_time_,'yyyy-mm-dd hh24:mi:ss')||'delta_time'||to_char(delta_time_,'yyyy-mm-dd hh24:mi:ss')||'sql_id'||cur.sql_id||'plan_hash_value'||to_char(cur.plan_hash_value));
            if delta_time_ = gath_time_ then
                begin 
                    select nvl(decode(value_delta,0,null,value_delta),null) into value_delta_ from total_sql_stats_view where name='BUFFER' and dbid=dbid_ and inst_id=inst_id_;
                exception
                    when NO_DATA_FOUND then
                        value_delta_ := null;
                    end;
                
                 begin 
                    select nvl(buffers_delta,0) into buffers_delta_ from (select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,buffers_delta from top_sql_delta_data where dbid=dbid_ and inst_id=inst_id_ and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value and to_date(to_char(gath_time,'yyyy-mm-dd hh24:mi:ss'),'yyyy-mm-dd hh24:mi:ss')=delta_time_ and buffers_delta <>0 order by gath_time desc) where rownum<2;
                    exception
                        when NO_DATA_FOUND then
                            buffers_delta_ := 0;
                        end;
                if  (outlier_buffer > esm_high_*10 or abs(outlier_buffer-avg_value_) >= 3*std_value_) and nvl(round(buffers_delta_/value_delta_,1),0) > ratio_ then
                    v_sql:='insert into topsql_buffer_per_result
                        select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,delta_data,prob,pred,type
                        from (
                        SELECT 
                        gath_time,
                        db_name,
                        dbid,
                        inst_id,
                        sql_id,
                        plan_hash_value,
                        delta_data,
                       PREDICTION_PROBABILITY('||model_name_||' USING *) PROB,
                        PREDICTION('||model_name_||' USING *) PRED, "S" FROM dmuser.top_sql_data_temp where PREDICTION('||model_name_||' USING *)= 0 order by delta_data desc) where rownum<2';
                    execSQL(v_sql); 
                    
                    insert into outlier_reason(gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,type,outlier_value,esm_high,skew_new,skew_old,std_value,avg_value,total_stat_value)
                    values(gath_time_,db_name_,dbid_,inst_id_,cur.sql_id,cur.plan_hash_value,'BUFFER_PEREXE',outlier_buffer,esm_high_,skewness_,skew_value_,std_value_,avg_value_,value_delta_);
                    
                    insert into topsql_buffer_per_result_his
                    select * from topsql_buffer_per_result where (gath_time,dbid,inst_id,sql_id,plan_hash_value) not in(select gath_time,dbid,inst_id,sql_id,plan_hash_value from topsql_buffer_per_result_his);
                end if;
            end if;
        elsif abs(round(skewness_,1)) > abs(round(skew_value_,1)) and abs(skewness_) < 0.5 then
            begin
                DBMS_DATA_MINING.DROP_MODEL(model_name_);
                Exception
                    WHEN OTHERS THEN
                       null; 
                end;
            DBMS_DATA_MINING.CREATE_MODEL(
              model_name          => model_name_,
              mining_function     => dbms_data_mining.classification,
              data_table_name     => 'top_sql_data_temp',
              case_id_column_name => 'GATH_TIME',
              target_column_name  => NULL,
              settings_table_name => 'svmo_topsql_settings');
              
            v_sql:= 'select delta_data,gath_time from (select delta_data,gath_time from (select delta_data,to_date(to_char(gath_time,''yyyy-mm-dd hh24:mi:ss''),''yyyy-mm-dd hh24:mi:ss'') gath_time FROM dmuser.top_sql_data_temp where PREDICTION('||model_name_||'  USING *)= 0 order by delta_data desc) where rownum=1)';
                --select delta_data into outlier_buffer from (select delta_data from (select delta_data FROM dmuser.top_sql_data_temp where PREDICTION(dmuser.SVMO_TOPSQL_DETECT_BUFFER USING *)= 0 order by delta_data desc) where rownum=1);
            EXECUTE IMMEDIATE v_sql into outlier_buffer,delta_time_;
            select min(delta_data) into min_buffer from top_sql_data_temp;

            while (outlier_buffer=min_buffer) loop
                --delete from top_sql_delta_data where db_name=db_name_ and inst_id=inst_id_ and sql_id=sql_id_ and buffers_delta=min_buffer;
                delete from top_sql_data_temp where delta_data=min_buffer;
                DBMS_DATA_MINING.DROP_MODEL(model_name_);
                DBMS_DATA_MINING.CREATE_MODEL(
                  model_name          => model_name_,
                  mining_function     => dbms_data_mining.classification,
                  data_table_name     => 'top_sql_data_temp',
                  case_id_column_name => 'GATH_TIME',
                  target_column_name  => NULL,
                  settings_table_name => 'svmo_topsql_settings');
                  
                v_sql:= 'select delta_data,gath_time from (select delta_data,gath_time from (select delta_data,to_date(to_char(gath_time,''yyyy-mm-dd hh24:mi:ss''),''yyyy-mm-dd hh24:mi:ss'') gath_time FROM dmuser.top_sql_data_temp where PREDICTION('||model_name_||'  USING *)= 0 order by delta_data desc) where rownum=1)';
                --select delta_data into outlier_buffer from (select delta_data from (select delta_data FROM dmuser.top_sql_data_temp where PREDICTION(dmuser.SVMO_TOPSQL_DETECT_BUFFER USING *)= 0 order by delta_data desc) where rownum=1);
                EXECUTE IMMEDIATE v_sql into outlier_buffer,delta_time_;
                select min(delta_data) into min_buffer from top_sql_data_temp;
            end loop;
            
    
--            dbms_output.put_line(delta_time_);
--            dbms_output.put_line(gath_time_);
            --insert into message_log (log_date,module,msg) values(sysdate,'ORA_RUN_DETECT_BUFFER_PER_MODEL','gath_time'||to_char(gath_time_,'yyyy-mm-dd hh24:mi:ss')||'delta_time'||to_char(delta_time_,'yyyy-mm-dd hh24:mi:ss')||'sql_id'||cur.sql_id||'plan_hash_value'||to_char(cur.plan_hash_value));
            if delta_time_ = gath_time_ then
                begin 
                    select nvl(decode(value_delta,0,null,value_delta),null) into value_delta_ from total_sql_stats_view where name='BUFFER' and dbid=dbid_ and inst_id=inst_id_;
                exception
                    when NO_DATA_FOUND then
                        value_delta_ := null;
                    end;
                
                begin 
                    select nvl(buffers_delta,0) into buffers_delta_ from (select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,buffers_delta from top_sql_delta_data where dbid=dbid_ and inst_id=inst_id_ and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value and to_date(to_char(gath_time,'yyyy-mm-dd hh24:mi:ss'),'yyyy-mm-dd hh24:mi:ss')=delta_time_ and buffers_delta <>0 order by gath_time desc) where rownum<2;
                    exception
                        when NO_DATA_FOUND then
                            buffers_delta_ := 0;
                        end;
                
                if  (nvl(std_value_,0) != 0 and abs(outlier_buffer-avg_value_) >= 3*std_value_ and outlier_buffer > esm_high_*10) and nvl(round(buffers_delta_/value_delta_,1),0) > ratio_ then
                    v_sql := 'insert into topsql_buffer_per_result
                        select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,delta_data,prob,pred,type
                        from (
                        SELECT 
                        gath_time,
                        db_name,
                        dbid,
                        inst_id,
                        sql_id,
                        plan_hash_value,
                        delta_data,
                        PREDICTION_PROBABILITY('||model_name_||' USING *) PROB,
                        PREDICTION('||model_name_||' USING *) PRED ,"S" FROM dmuser.top_sql_data_temp where PREDICTION('||model_name_||' USING *)= 0 order by delta_data desc) where rownum<2';
                        
                    execSQL(v_sql); 
                    
                    insert into outlier_reason(gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,type,outlier_value,esm_high,skew_new,skew_old,std_value,avg_value,total_stat_value)
                    values(gath_time_,db_name_,dbid_,inst_id_,cur.sql_id,cur.plan_hash_value,'BUFFER_PEREXE',outlier_buffer,esm_high_,skewness_,skew_value_,std_value_,avg_value_,value_delta_);
                    
                    insert into topsql_buffer_per_result_his
                        select * from topsql_buffer_per_result where (gath_time,dbid,inst_id,sql_id,plan_hash_value) not in(select gath_time,dbid,inst_id,sql_id,plan_hash_value from topsql_buffer_per_result_his);
                elsif (nvl(std_value_,0) = 0 and outlier_buffer > esm_high_*10) and nvl(round(buffers_delta_/value_delta_,1),0) > ratio_ then
                    v_sql := 'insert into topsql_buffer_per_result
                        select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,delta_data,prob,pred,type
                        from (
                        SELECT 
                        gath_time,
                        db_name,
                        dbid,
                        inst_id,
                        sql_id,
                        plan_hash_value,
                        delta_data,
                        PREDICTION_PROBABILITY('||model_name_||' USING *) PROB,
                        PREDICTION('||model_name_||' USING *) PRED , "S" FROM dmuser.top_sql_data_temp where PREDICTION('||model_name_||' USING *)= 0 order by delta_data desc) where rownum<2';
                        
                    execSQL(v_sql);  
                    
                    insert into outlier_reason(gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,type,outlier_value,esm_high,skew_new,skew_old,std_value,avg_value,total_stat_value)
                    values(gath_time_,db_name_,dbid_,inst_id_,cur.sql_id,cur.plan_hash_value,'BUFFER_PEREXE',outlier_buffer,esm_high_,skewness_,skew_value_,std_value_,avg_value_,value_delta_);
                    
                    insert into topsql_buffer_per_result_his
                        select * from topsql_buffer_per_result where (gath_time,dbid,inst_id,sql_id,plan_hash_value) not in(select gath_time,dbid,inst_id,sql_id,plan_hash_value from topsql_buffer_per_result_his);
                end if;
            end if;
        else
           begin 
            select nvl(decode(value_delta,0,null,value_delta),null) into value_delta_ from total_sql_stats_view where name='BUFFER' and dbid=dbid_ and inst_id=inst_id_;
           exception
                when NO_DATA_FOUND then
                    value_delta_ := null;
                end;

           begin 
                select to_date(to_char(gath_time,'yyyy-mm-dd hh24:mi'),'yyyy-mm-dd hh24:mi'),nvl(buffers_delta,0) into delta_time_,buffers_delta_ from (select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,buffers_delta from top_sql_delta_data where dbid=dbid_ and inst_id=inst_id_ and sql_id=cur.sql_id and plan_hash_value=cur.plan_hash_value and buffers_delta<>0 order by gath_time desc) where rownum<2;
           exception
                when NO_DATA_FOUND then
                    buffers_delta_ := 0;
                end;
            
            if delta_time_ = gath_time_ then
                if nvl(round(buffers_delta_/value_delta_,1),0) > ratio_ then
                    insert into topsql_buffer_per_result values(delta_time_,db_name_,dbid_,inst_id_,cur.sql_id,cur.plan_hash_value,buffers_delta_,0,0,'T');
                    insert into topsql_buffer_per_result_his
                    select * from topsql_buffer_per_result where (gath_time,dbid,inst_id,sql_id,plan_hash_value) not in (select gath_time,dbid,inst_id,sql_id,plan_hash_value from topsql_buffer_per_result_his);
                    commit;
                end if;
            end if;
            
        end if;    
        
    begin
        DBMS_DATA_MINING.DROP_MODEL(model_name_);
        Exception
            WHEN OTHERS THEN
               null; 
    end;    
    exception
        when NO_DATA_FOUND then
            --SQLERRM_ := SQLERRM||':'||SQLCODE;
            --insert into message_log (log_date,module,msg) values(sysdate,'ZJ_RUN_DETECT_BUFFER_MODEL',SQLERRM_);
            null;
        when others then
           SQLERRM_ := SQLERRM||':'||SQLCODE;
           insert into message_log (log_date,module,msg) values(sysdate,'ORA_RUN_DETECT_BUFFER_PER_MODEL',SQLERRM_);
        end;       
    end loop;
    insert into opslog(gath_time,dbid,inst_id,step,func,optime) values (gath_time_,dbid_,inst_id_,2,'ORA_RUN_DETECT_BUFFER_PER_MODEL END',sysdate);  
END;
/
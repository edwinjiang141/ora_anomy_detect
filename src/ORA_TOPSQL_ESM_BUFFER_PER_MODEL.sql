create or replace procedure ORA_TOPSQL_ESM_BUFFER_PER_MODEL(gath_time_ timestamp,db_name_ varchar2,dbid_ number,inst_id_ number,sql_id_ varchar2,plan_hash_value_ number,type_ varchar2,low_ out number,high_ out number)  AUTHID CURRENT_USER as
        future_time_ date; 
        model_name_ varchar2(128);
        v_data_view_name          VARCHAR2(130);
        v_sql             CLOB;
        cur SYS_REFCURSOR;
        SQLERRM_ varchar2(4000);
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
        EXECUTE IMMEDIATE 'alter session set nls_date_format=''yyyy-mm-dd hh24:mi''';
        begin
            model_name_ :='ESM_TOPSQL_BUFFER_PER_DATA_'||dbid_||inst_id_||sql_id_||'_'||plan_hash_value_;
            v_data_view_name := 'TOP_SQL_DATA_ESM_PER_BUFFER_'||dbid_||'_'||inst_id_||'_'||sql_id_||'_'||plan_hash_value_;
--            begin
--            delete from TOP_SQL_DATA_ESM_BUFFER where db_name=db_name_ and inst_id=inst_id_ and sql_id=sql_id_;
--            Exception
--                WHEN OTHERS THEN
--                   null; 
--                end;
                
            begin
            DBMS_DATA_MINING.DROP_MODEL(model_name_);
            Exception
                WHEN NO_DATA_FOUND THEN
                   null; 
                 WHEN OTHERS THEN
                   null; 
                end;
        
--            insert into TOP_SQL_DATA_ESM_BUFFER(gath_time,DB_NAME,INST_ID,SQL_ID,delta_data)
--            select to_date(gath_time,'YYYY-MM-DD HH24:MI'),DB_NAME,INST_ID,SQL_ID,buffers_delta from top_sql_delta_data where db_name=db_name_ and inst_id=inst_id_ and sql_id=sql_id_;
            
            if type_ = 'AWR' then
                v_sql := 'create or replace view '||v_data_view_name||' as select gath_time,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,buffers_delta/decode(execs_delta,0,1,execs_delta) delta_data
              from top_sql_delta_data_awr where dbid='||dbid_||' and inst_id='||inst_id_||' and sql_id='''||sql_id_||''' and plan_hash_value='||plan_hash_value_;
            else 
                v_sql := 'create or replace view '||v_data_view_name||' as select gath_time,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,buffers_delta/decode(execs_delta,0,1,execs_delta) delta_data
              from top_sql_delta_data where dbid='||dbid_||' and inst_id='||inst_id_||' and sql_id='''||sql_id_||''' and plan_hash_value='||plan_hash_value_;
            end if;
            execSQL(v_sql);
            
            dbms_data_mining.create_model(model_name => model_name_,
                       mining_function   => 'TIME_SERIES',
                       data_table_name => v_data_view_name,
                       case_id_column_name => 'GATH_TIME',
                       target_column_name => 'DELTA_DATA',
                       settings_table_name => 'ESM_TOPSQL_SETTINGS');
            
            v_sql := 'select low_data, upper_data  from (select CASE_ID, value, prediction, lower as low_data, upper as upper_data from DM$VP'|| model_name_ ||' ORDER BY CASE_ID desc) where rownum<2';
            EXECUTE IMMEDIATE v_sql into low_,high_;
            
            if type_ = 'AWR' then
                insert into topsql_esm_data values(gath_time_,db_name_,dbid_,inst_id_,sql_id_,plan_hash_value_,'BUFFER_PEREXE',low_,high_,'AWR');
            else
                insert into topsql_esm_data values(gath_time_,db_name_,dbid_,inst_id_,sql_id_,plan_hash_value_,'BUFFER_PEREXE',low_,high_,'MEM');
            end if;
        begin
            DBMS_DATA_MINING.DROP_MODEL(model_name_);
            Exception
                WHEN OTHERS THEN
                   null; 
                end;        
        exception
            when NO_DATA_FOUND then
                --SQLERRM_ := 'SQLID '||sql_id_||':'||SQLERRM||':'||SQLCODE;
                --insert into message_log (log_date,module,msg) values(sysdate,'ZJ_TOPSQL_ESM_BUFFER_MODEL',SQLERRM_);
                null;
            when others then
               if SQLCODE = '-40206' then 
                    begin
                        DBMS_DATA_MINING.DROP_MODEL(model_name_);
                        Exception
                            WHEN OTHERS THEN
                               null; 
                        end;
                    dbms_data_mining.create_model(model_name => model_name_,
                       mining_function   => 'TIME_SERIES',
                       data_table_name => v_data_view_name,
                       case_id_column_name => 'GATH_TIME',
                       target_column_name => 'DELTA_DATA',
                       settings_table_name => 'ESM_TOPSQL_SETTINGS_HOUR');
                    v_sql := 'select low_data, upper_data  from (select CASE_ID, value, prediction, lower as low_data, upper as upper_data from DM$VP'|| model_name_ ||' ORDER BY CASE_ID desc) where rownum<2';
                    EXECUTE IMMEDIATE v_sql into low_,high_;
                    
                    if type_ = 'AWR' then
                        insert into topsql_esm_data values(gath_time_,db_name_,dbid_,inst_id_,sql_id_,plan_hash_value_,'BUFFER_PEREXE',low_,high_,'AWR');
                    else
                        insert into topsql_esm_data values(gath_time_,db_name_,dbid_,inst_id_,sql_id_,plan_hash_value_,'BUFFER_PEREXE',low_,high_,'MEM');
                    end if;
                else
                    SQLERRM_ := 'table_name: '||v_data_view_name||' model_name :'||model_name_||' SQLID '||sql_id_||':'||SQLERRM||':'||SQLCODE;
                    insert into message_log (log_date,module,msg) values(sysdate,'ORA_TOPSQL_ESM_BUFFER_PER_MODEL',SQLERRM_);
                end if;
            end;
end;
/
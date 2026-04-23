create or replace procedure ORA_TOPSQL_SKEW_BUFFER_PER_MODEL(gath_time_ timestamp,db_name_ varchar2,dbid_ number,inst_id_ number,sql_id_ varchar2,plan_hash_value_ number,type_ varchar2,skew_data out number,std_data out number,avg_data out number) AUTHID CURRENT_USER as
    v_data_view_name          VARCHAR2(130);
    v_explore_sampled_data    VARCHAR2(130);
    v_columns         ODMR_OBJECT_NAMES := ODMR_OBJECT_NAMES();
    v_attributes      ODMR_OBJECT_NAMES := ODMR_OBJECT_NAMES();
    v_aliases         ODMR_OBJECT_NAMES := ODMR_OBJECT_NAMES();
    v_attrDataTypes   ODMR_OBJECT_NAMES := ODMR_OBJECT_NAMES();
    v_sql             CLOB;
    skew_table_       varchar2(128);
    SQLERRM_          varchar2(4000);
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
        
        begin 
            skew_table_ := 'TOPSQL_SKEW_BUFFER_PER_DATA_'||dbid_||'_'||inst_id_||'_'||sql_id_||'_'||plan_hash_value_;
            begin
            v_sql := 'drop table '||skew_table_||' purge';
            execSQL(v_sql);
            Exception
            WHEN OTHERS THEN
               null; 
            end;
            
            v_data_view_name := 'TOP_SQL_DATA_SKEW_BUFFER_PER_'||dbid_||'_'||inst_id_||'_'||sql_id_||'_'||plan_hash_value_;
--            begin
--            v_sql := 'drop view '||v_data_view_name;
--            execSQL(v_sql);
--            Exception
--            WHEN OTHERS THEN
--               null; 
--            end;
            
            if type_ = 'AWR' then
              v_sql := 'CREATE or replace VIEW '||v_data_view_name||' AS select gath_time,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,buffers_delta/decode(execs_delta,0,1,execs_delta) buffers_delta from top_sql_delta_data_awr where inst_id='||inst_id_||' and dbid='||dbid_||' and sql_id='''||sql_id_||''' and plan_hash_value='||plan_hash_value_;
              dbms_output.put_line(v_sql);
            else 
              v_sql := 'CREATE or replace VIEW '||v_data_view_name||' AS select gath_time,DB_NAME,dbid,INST_ID,SQL_ID,plan_hash_value,buffers_delta/decode(execs_delta,0,1,execs_delta) buffers_delta from top_sql_delta_data where inst_id='||inst_id_||' and dbid='||dbid_||' and sql_id='''||sql_id_||''' and plan_hash_value='||plan_hash_value_;
              dbms_output.put_line(v_sql);
            end if;
            execSQL(v_sql);
            
            v_explore_sampled_data := ODMR_UTIL.CREATE_SAMPLE_DATA (
             v_data_view_name,
             1,
             2000,
             0,
             null,
             1,
             12345,
             0,
             0,
             '/*+ NO_PARALLEL */',
             '/*+ NO_PARALLEL */',
             'NOPARALLEL NOLOGGING',
             false,
             '',
             '');
             --dbms_output.put_line(v_explore_sampled_data);
             
              v_columns.EXTEND(1);
              v_columns(v_columns.COUNT) := 'GATH_TIME';
              v_aliases.EXTEND(1);
              v_aliases(v_aliases.COUNT) := null;
              v_attrDataTypes.EXTEND(1);
              v_attrDataTypes(v_attrDataTypes.COUNT) := 'VARCHAR2';
            
              v_columns.EXTEND(1);
              v_columns(v_columns.COUNT) := 'DB_NAME';
              v_aliases.EXTEND(1);
              v_aliases(v_aliases.COUNT) := null;
              v_attrDataTypes.EXTEND(1);
              v_attrDataTypes(v_attrDataTypes.COUNT) := 'VARCHAR2';
              
              v_columns.EXTEND(1);
              v_columns(v_columns.COUNT) := 'DBID';
              v_aliases.EXTEND(1);
              v_aliases(v_aliases.COUNT) := null;
              v_attrDataTypes.EXTEND(1);
              v_attrDataTypes(v_attrDataTypes.COUNT) := 'NUMBER';
            
              v_columns.EXTEND(1);
              v_columns(v_columns.COUNT) := 'INST_ID';
              v_aliases.EXTEND(1);
              v_aliases(v_aliases.COUNT) := null;
              v_attrDataTypes.EXTEND(1);
              v_attrDataTypes(v_attrDataTypes.COUNT) := 'NUMBER';
            
              v_columns.EXTEND(1);
              v_columns(v_columns.COUNT) := 'SQL_ID';
              v_aliases.EXTEND(1);
              v_aliases(v_aliases.COUNT) := null;
              v_attrDataTypes.EXTEND(1);
              v_attrDataTypes(v_attrDataTypes.COUNT) := 'VARCHAR2';
              
              v_columns.EXTEND(1);
              v_columns(v_columns.COUNT) := 'PLAN_HASH_VALUE';
              v_aliases.EXTEND(1);
              v_aliases(v_aliases.COUNT) := null;
              v_attrDataTypes.EXTEND(1);
              v_attrDataTypes(v_attrDataTypes.COUNT) := 'NUMBER';
            
              v_columns.EXTEND(1);
              v_columns(v_columns.COUNT) := 'BUFFERS_DELTA';
              v_aliases.EXTEND(1);
              v_aliases(v_aliases.COUNT) := null;
              v_attrDataTypes.EXTEND(1);
              v_attrDataTypes(v_attrDataTypes.COUNT) := 'NUMBER';
              
              FOR j IN 1..v_columns.COUNT LOOP
                v_attributes.EXTEND(1);
                IF ( v_aliases(j) IS NOT NULL ) THEN
                  v_attributes(v_attributes.COUNT) := v_aliases(j);
                ELSE 
                  v_attributes(v_attributes.COUNT) := v_columns(j);
                END IF;
              END LOOP;
              
              ODMR_UTIL.CREATE_EXPLORE_NODE_STATISTICS(
                p_input_view              => v_explore_sampled_data,
                p_statistics_table_name   => skew_table_,
                p_attributes              => v_attributes,
                p_attrDataTypes           => v_attrDataTypes,
                p_calc_percent_distinct   => true,
                p_calc_percent_null       => true,
                p_calc_max                => true,
                p_calc_min                => true,
                p_calc_avg                => true,
                p_calc_stddev             => true,
                p_calc_variance           => true, 
                p_calc_kurtosis           => true,
                p_calc_median             => true, 
                p_calc_skewness           => true,
                p_calc_mode               => true, 
                p_calc_mode_sampled       => true, 
                p_calc_mode_all           => false,
                p_parallel_query_hint     => '/*+ NO_PARALLEL */',
                p_parallel_insert_hint    => '/*+ NO_PARALLEL */',
                p_parallel_table_hint     => 'NOPARALLEL NOLOGGING',
                p_in_memory               => false,
                p_compression             => '',
                p_priority                => '');
                
             v_sql := 'select avg,std,SKEWNESS from '||skew_table_||' where ATTR=''"BUFFERS_DELTA"''';
             --dbms_output.put_line(v_sql);
             execute immediate v_sql into avg_data,std_data,skew_data;
             if type_ = 'AWR' then
                insert into topsql_skew_data values(gath_time_,db_name_,dbid_,inst_id_,sql_id_,plan_hash_value_,'BUFFER_PEREXE',skew_data,std_data,avg_data,'AWR');
             else
                insert into topsql_skew_data values(gath_time_,db_name_,dbid_,inst_id_,sql_id_,plan_hash_value_,'BUFFER_PEREXE',skew_data,std_data,avg_data,'MEM');
             end if;
             begin
            v_sql := 'drop table '||skew_table_||' purge';
            execSQL(v_sql);
            Exception
            WHEN OTHERS THEN
               null; 
            end;
            
    exception
            when NO_DATA_FOUND then
                --SQLERRM_ := sql_id_||':'||SQLERRM||':'||SQLCODE;
                --insert into message_log (log_date,module,msg) values(sysdate,'ZJ_TOPSQL_SKEW_BUFFER_MODEL',SQLERRM_);
                null;
            when others then
                SQLERRM_ := sql_id_||':'||SQLERRM||':'||SQLCODE;
                insert into message_log (log_date,module,msg) values(sysdate,'ORA_TOPSQL_SKEW_BUFFER_PER_MODEL',SQLERRM_);
            end;          
end;
/
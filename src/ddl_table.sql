-------------------------------------------------创建表语句---------------------------------------------- 	-------------------------
create table top_sql_data(GATH_TIME timestamp,DB_NAME varchar2(20),dbid number,INST_ID number,PARSING_SCHEMA_NAME varchar2(128),SQL_ID varchar2(13),plan_hash_value number,
VERSION_COUNT number,ROWS_PROCESSED number,cpu_s number,elap_s number,wait_s number,EXECS number,BUFFERS number,DISK_READS number,PX_EXECS number,CON_TIME number);
create table top_sql_data_his(GATH_TIME timestamp,DB_NAME varchar2(20),dbid number,INST_ID number,PARSING_SCHEMA_NAME varchar2(128),SQL_ID varchar2(13),plan_hash_value number,
VERSION_COUNT number,ROWS_PROCESSED number,cpu_s number,elap_s number,wait_s number,EXECS number,BUFFERS number,DISK_READS number,PX_EXECS number,CON_TIME number);
alter table top_sql_data add constraint top_sql_data_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table top_sql_delta_data(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,PARSING_SCHEMA_NAME varchar2(200),SQL_ID varchar2(13),plan_hash_value number,cpus_delta number,execs_delta number,
elap_s_delta number,buffers_delta number,disk_reads_delta number,inter_val number default 0);
alter table top_sql_delta_data add (row_proc_delta number default 0);
alter table top_sql_delta_data add constraint top_sql_delta_data_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table top_sql_delta_data_awr(GATH_TIME timestamp,
DB_NAME varchar2(30),dbid number,INST_ID number,PARSING_SCHEMA_NAME varchar2(200),SQL_ID varchar2(13),plan_hash_value number,cpus_delta number,execs_delta number,
elap_s_delta number,buffers_delta number,disk_reads_delta number,inter_val number);
alter table top_sql_delta_data_awr add (row_proc_delta number default 0);
alter table top_sql_delta_data_awr add constraint top_sql_delta_data_awr_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table top_sql_delta_data_hist(GATH_TIME timestamp,   
DB_NAME varchar2(30),dbid number,INST_ID number,PARSING_SCHEMA_NAME varchar2(200),SQL_ID varchar2(13),plan_hash_value number,cpus_delta number,execs_delta number,
elap_s_delta number,buffers_delta number,disk_reads_delta number,inter_val number);
alter table top_sql_delta_data_hist add (row_proc_delta number default 0);
alter table top_sql_delta_data_hist add constraint top_sql_delta_data_pri_hist primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_esm_data
(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,SQL_ID varchar2(13),plan_hash_value number,type varchar2(20),
low_esm number,high_esm number,sour varchar2(5));
alter table topsql_esm_data modify (type varchar2(20));
create index topsql_esm_data_idx on topsql_esm_data (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE,type,sour);
create table topsql_skew_data(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,SQL_ID varchar2(13),plan_hash_value number,type varchar2(10),
skew_value number,std_value number,avg_value number,sour varchar2(5));
alter table topsql_skew_data modify (type varchar2(20));
create index topsql_skew_data_idx on topsql_skew_data (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE,type,sour);
--network----
create global temporary table netwrok_data_temp(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,dbname varchar2(20),delta_data number) on commit PRESERVE rows;
create table network_skew_data(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,skew_value number,std_value number,avg_value number);
create index network_skew_data_idx on network_skew_data (gath_time,DBID,INST_ID);
create table network_esm_data(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,low_esm number,high_esm number);
create index network_esm_data_idx on network_esm_data (gath_time,DBID,INST_ID);
create table network_result(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,value number,prob number,pred number);
alter table network_result add constraint topsql_buffer_per_result_pri primary key (gath_time,DBID,INST_ID);
create table network_result_his(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,value number,prob number,pred number);
--
create table outlier_reason(gath_time timestamp,db_name varchar2(30),dbid number,inst_id number,sql_id varchar2(13),plan_hash_value number,type varchar2(10),outlier_value number,esm_high number,skew_new number,skew_old number,std_value number,avg_value number,total_stat_value number);
create table topsql_buffer_result_his(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,buffer_delta_data number,prob number,pred number);
alter table topsql_buffer_result_his add constraint topsql_buffer_result_his_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_buffer_per_result_his(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,buffer_delta_data number,prob number,pred number,type varchar2(1));
alter table topsql_buffer_per_result_his add constraint topsql_buffer_per_result_his_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_disk_result_his(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,disk_delta_data number,prob number,pred number);
alter table topsql_disk_result_his add constraint topsql_disk_result_hist_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_execs_result_his(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,execs_delta_data number,prob number,pred number);
alter table topsql_execs_result_his add constraint topsql_execs_result_his_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_cpu_result_his(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,cpu_delta_data number,prob number,pred number,ration number,type varchar2(1),source varchar2(10));
alter table topsql_cpu_result_his add constraint topsql_cpu_result_hist_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table TOPSQL_ELAP_RESULT_his(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,elap_delta_data number,prob number,pred number,type varchar2(1));
alter table TOPSQL_ELAP_RESULT_his add constraint TOPSQL_ELAP_RESULT_his_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table top_sql_awr_status(DB_NAME varchar2(30),dbid number,INST_ID number,SQL_ID varchar2(13),plan_hash_value number,status varchar2(5));
create table topsql_buffer_result(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,buffer_delta_data number,prob number,pred number);
alter table topsql_buffer_result add constraint topsql_buffer_result_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
alter table topsql_buffer_result drop constraint topsql_buffer_result_pri;
create index topsql_buffer_result_idx on topsql_buffer_result (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_buffer_per_result(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,buffer_delta_data number,prob number,pred number,type varchar2(1));
alter table topsql_buffer_per_result add constraint topsql_buffer_per_result_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_disk_result(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,disk_delta_data number,prob number,pred number);
alter table topsql_disk_result add constraint topsql_disk_result_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
alter table topsql_disk_result drop constraint topsql_disk_result_pri;
create index topsql_disk_result_idx on topsql_disk_result (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_disk_per_result(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,disk_delta_data number,prob number,pred number);
alter table topsql_disk_per_result add constraint topsql_disk_per_result_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_disk_per_result_his(GATH_TIME timestamp,DB_NAME varchar2(30),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,disk_delta_data number,prob number,pred number,type varchar2(1));
alter table topsql_disk_per_result_his add constraint topsql_disk_per_result_hist_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_execs_result(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,execs_delta_data number,prob number,pred number,type varchar2(1));
alter table topsql_execs_result add constraint topsql_execs_result_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table topsql_cpu_result(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,cpu_delta_data number,prob number,pred number,type varchar2(1));
alter table topsql_cpu_result add constraint topsql_cpu_result_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
alter table topsql_cpu_result drop constraint topsql_cpu_result_pri
create index topsql_cpu_result_idx on topsql_cpu_result (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table TOPSQL_ELAP_RESULT(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,sql_id varchar2(13),plan_hash_value number,elap_delta_data number,prob number,pred number,type varchar2(1));
alter table TOPSQL_ELAP_RESULT add constraint TOPSQL_ELAP_RESULT_pri primary key (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
alter table TOPSQL_ELAP_RESULT drop constraint TOPSQL_ELAP_RESULT_pri
create index TOPSQL_ELAP_RESULT_idx on TOPSQL_ELAP_RESULT (gath_time,DBID,INST_ID,SQL_ID,PLAN_HASH_VALUE);
create table outlier_sql_event(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,SESSION_ID number,SQL_ID varchar2(13),event varchar2(64),wait_class varchar2(64),count number,type varchar2(10));
create global temporary table top_sql_data_temp(GATH_TIME timestamp,DB_NAME varchar2(10),dbid number,INST_ID number,SQL_ID varchar2(13),plan_hash_value number,delta_data number) on commit PRESERVE rows;
create table opslog (gath_time timestamp,dbid number,inst_id number,step number,func varchar2(100),optime timestamp)
create or replace view
topsql_all_data_view
as
select distinct gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value from(
                        select * from topsql_buffer_result
                        union
                        select * from topsql_disk_result
                        union
                        select * from topsql_execs_result
                        union
                        select * from topsql_cpu_result
                        union
                        select * from TOPSQL_ELAP_RESULT);                
CREATE TABLE svmo_topsql_settings (
  setting_name  VARCHAR2(30),
  setting_value VARCHAR2(4000));
begin
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.algo_name, dbms_data_mining.algo_support_vector_machines);  
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.prep_auto, dbms_data_mining.prep_auto_on);
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.SVMS_ACTIVE_LEARNING,'SVMS_AL_ENABLE');
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.SVMS_CONV_TOLERANCE,'0.001');
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.SVMS_OUTLIER_RATE,'0.0001');
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.SVMS_KERNEL_CACHE_SIZE,'50000000');
  INSERT INTO svmo_topsql_settings (setting_name, setting_value) VALUES
  (dbms_data_mining.svms_kernel_function, dbms_data_mining.svms_gaussian);
end;
/
CREATE TABLE "DMUSER"."TOTAL_SQL_STATS" 
   (
    GATH_TIME    timestamp,
    "DBID" NUMBER, 
    "INST_ID" NUMBER, 
    value number,
    name  varchar2(10)
   );
/
create or replace view total_sql_stats_view as 
select gath_time,dbid,inst_id,name,value_delta from (
select gath_time,dbid,inst_id,name,
       value-lag(value) over (partition by dbid,inst_id,name order by gath_time) value_delta,
       row_number() over(partition by dbid,inst_id,name order by gath_time desc) as rn
       from total_sql_stats) where rn=1;
/
CREATE OR REPLACE  VIEW "DMUSER"."TOPSQL_ALL_DATA_HIS_VIEW_TEMP" AS 
  select distinct gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,delta_data,type from(
    select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,buffer_delta_data as delta_data,'Buffer Reads' as type from topsql_buffer_per_result_his
    union
    select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,disk_delta_data as delta_data,'Physical Reads' as type from topsql_disk_per_result_his
    union
    select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,execs_delta_data as delta_data,'Executions' as type  from topsql_execs_result_his
    union
    select gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,cpu_delta_data as delta_data,'CPU Time' as type from topsql_cpu_result_his
    union
    select  gath_time,db_name,dbid,inst_id,sql_id,plan_hash_value,elap_delta_data as delta_data,'Elapse Time' as type from TOPSQL_ELAP_RESULT_his);
/
CREATE OR REPLACE VIEW "DMUSER"."TOPSQL_ALL_DATA_HIS_VIEW"  AS 
  select distinct b."GATH_TIME",b."DB_NAME",b."DBID",b."INST_ID",b."SQL_ID",b."PLAN_HASH_VALUE",b."DELTA_DATA",b."TYPE",a.sample from
(select count(*) sample,dbid,inst_id,sql_id,plan_hash_value from top_sql_delta_data group by dbid,inst_id,sql_id,plan_hash_value) a, topsql_all_data_his_view_temp b
 where   a.dbid=b.dbid and a.inst_id=b.inst_id and a.sql_id=b.sql_id and a.plan_hash_value = b.plan_hash_value;
/
create or replace view sql_awr_his_stat as
select *
from (
          with db_cpu as (
          select instance_number,dbid,begin_snap_id,end_snap_id,lag_value/1e6 as lag_value,snap_end_time
          from(
          select sp.INSTANCE_NUMBER,sp.dbid,
        sp.snap_id-1 as begin_snap_id, to_char(begin_interval_time,'yyyy-mm-dd hh24:mi:ss') as snap_begin_time, 
        sp.snap_id   as end_snap_id,   to_char(end_interval_time,  'yyyy-mm-dd hh24:mi:ss') as snap_end_time, 
        (cast(end_interval_time as date)-cast(begin_interval_time as date))*24*60 as interval_min,
        value - lag(value) over (partition by sp.instance_number,stat_name order by sp.snap_id) as lag_value,
        sy.stat_name
        from dba_hist_snapshot sp, dba_hist_sys_time_model sy
        where sp.snap_id=sy.snap_id
          and sp.instance_number=sy.instance_number
          and sy.stat_name='DB Time'
          )),
          sql_stat as(
          select rownum as rn,v.* from (
          select snap_id,instance_number,ELAPSED_TIME_DELTA/1e6 ELAPSED_TIME_DELTA,dbid,sql_id,plan_hash_value
          from dba_hist_sqlstat
   order by cpu_time_delta desc)v)
   select a.begin_snap_id,a.instance_number,nvl(round(ELAPSED_TIME_DELTA/lag_value,1),0) as ration,lag_value,ELAPSED_TIME_DELTA,b.dbid,b.sql_id,b.plan_hash_value,a.snap_end_time,
          ROW_NUMBER() OVER (PARTITION BY b.dbid,b.instance_number ORDER BY ELAPSED_TIME_DELTA DESC) AS RC
   from db_cpu a,sql_stat b
   where a.end_snap_id=b.snap_id
   and   a.instance_number = b.instance_number
   and   a.dbid=b.dbid
   order by ration desc
  )a where ration > 0.3 and ration <1 and RC<50;
/
CREATE TABLE "DMUSER"."TOPSQL_PLAN_CHANGE" 
   (
    GATH_TIME timestamp,   
    "DBID" NUMBER, 
	"INST_ID" NUMBER, 
	"SQL_ID" VARCHAR2(13), 
	"EXEC_USER" VARCHAR2(128), 
	"PHVS" NUMBER, 
	"BEST_PHV" NUMBER, 
	"B_SUM_EXECS" NUMBER, 
	"B_AVG_ETIME_S" NUMBER, 
	"B_AVG_ECPU_S" NUMBER, 
	"WORST_PHV" NUMBER, 
	"W_SUM_EXECS" NUMBER, 
	"W_AVG_ETIME_S" NUMBER, 
	"W_AVG_CPU_S" NUMBER, 
	"NORM_STDDEV" NUMBER, 
	"RATIO" NUMBER
   );
/
CREATE TABLE "DMUSER"."MESSAGE_LOG" 
(	"LOG_DATE" DATE, 
"MODULE" VARCHAR2(50), 
"MSG" VARCHAR2(4000)
);
/
----------------------------------------------------------------------------
--- 创建ESM时序数据检测的模型参数表
CREATE TABLE esm_topsql_settings(setting_name VARCHAR2(30), 
                             setting_value VARCHAR2(128));
begin
  -- Select ESM as the algorithm
  insert into esm_topsql_settings 
         values(dbms_data_mining.algo_name,
                dbms_data_mining.algo_exponential_smoothing);
  -- Set accumulation interval to be quarter
  insert into esm_topsql_settings 
         values(dbms_data_mining.exsm_interval,
                dbms_data_mining.EXSM_INTERVAL_MIN);
				
  insert into esm_topsql_settings 
         values(dbms_data_mining.EXSM_OPT_CRITERION,
                dbms_data_mining.EXSM_OPT_CRIT_MAE);
  -- Set prediction step to be 4 quarters (one year)
  INSERT INTO esm_topsql_settings 
         VALUES(dbms_data_mining.exsm_prediction_step,
                '3');
  -- Set ESM model to be Holt-Winters
  INSERT INTO esm_topsql_settings 
         VALUES(dbms_data_mining.exsm_model,
                dbms_data_mining.EXSM_HOLT);
  --INSERT INTO esm_aws_settings 
         --VALUES(dbms_data_mining.EXSM_NMSE,5); 	
  -- Set seasonal cycle to be 4 quarters
  --insert into esm_aws_settings 
    --     values(dbms_data_mining.exsm_seasonality,
      --          '2');
end;
/
-- 创建ESM时序数据检测的模型参数表
CREATE TABLE esm_topsql_settings_hour(setting_name VARCHAR2(30), 
                             setting_value VARCHAR2(128));
begin
  -- Select ESM as the algorithm
  insert into esm_topsql_settings_hour 
         values(dbms_data_mining.algo_name,
                dbms_data_mining.algo_exponential_smoothing);
  -- Set accumulation interval to be quarter
  insert into esm_topsql_settings_hour 
         values(dbms_data_mining.exsm_interval,
                dbms_data_mining.EXSM_INTERVAL_HOUR);
        
  insert into esm_topsql_settings_hour 
         values(dbms_data_mining.EXSM_OPT_CRITERION,
                dbms_data_mining.EXSM_OPT_CRIT_MAE);
  -- Set prediction step to be 4 quarters (one year)
  INSERT INTO esm_topsql_settings_hour 
         VALUES(dbms_data_mining.exsm_prediction_step,
                '3');
  -- Set ESM model to be Holt-Winters
  INSERT INTO esm_topsql_settings_hour 
         VALUES(dbms_data_mining.exsm_model,
                dbms_data_mining.EXSM_HOLT);
  --INSERT INTO esm_aws_settings 
         --VALUES(dbms_data_mining.EXSM_NMSE,5);  
  -- Set seasonal cycle to be 4 quarters
  --insert into esm_aws_settings 
    --     values(dbms_data_mining.exsm_seasonality,
      --          '2');
end;
/
-----------------------------------------------------------------
--建立空模型
begin
DBMS_DATA_MINING.CREATE_MODEL(
      model_name          => 'SVMO_TOPSQL_DETECT_BUFFER',
      mining_function     => dbms_data_mining.classification,
      data_table_name     => 'top_sql_data_temp',
      case_id_column_name => 'GATH_TIME',
      target_column_name  => NULL,
      settings_table_name => 'svmo_topsql_settings');
end;
/
begin
DBMS_DATA_MINING.CREATE_MODEL(
      model_name          => 'SVMO_TOPSQL_DETECT_DISK',
      mining_function     => dbms_data_mining.classification,
      data_table_name     => 'top_sql_data_temp',
      case_id_column_name => 'GATH_TIME',
      target_column_name  => NULL,
      settings_table_name => 'svmo_topsql_settings');
end;
/
begin
DBMS_DATA_MINING.CREATE_MODEL(
      model_name          => 'SVMO_TOPSQL_DETECT_EXECS',
      mining_function     => dbms_data_mining.classification,
      data_table_name     => 'top_sql_data_temp',
      case_id_column_name => 'GATH_TIME',
      target_column_name  => NULL,
      settings_table_name => 'svmo_topsql_settings');
end;
/
begin
DBMS_DATA_MINING.CREATE_MODEL(
      model_name          => 'SVMO_TOPSQL_DETECT_CPU',
      mining_function     => dbms_data_mining.classification,
      data_table_name     => 'top_sql_data_temp',
      case_id_column_name => 'GATH_TIME',
      target_column_name  => NULL,
      settings_table_name => 'svmo_topsql_settings');
end;
/
begin
DBMS_DATA_MINING.CREATE_MODEL(
      model_name          => 'SVMO_TOPSQL_DETECT_ELAP',
      mining_function     => dbms_data_mining.classification,
      data_table_name     => 'top_sql_data_temp',
      case_id_column_name => 'GATH_TIME',
      target_column_name  => NULL,
      settings_table_name => 'svmo_topsql_settings');
end;
/
CREATE OR REPLACE FORCE EDITIONABLE VIEW "SYSMAN"."SQL_METRICS" ("GATH_TIME", "TARGET_NAME", "DBID", "INST_ID", "SQL_ID", "PLAN_HASH_VALUE", "DB_USER", "CPUS", "ELAPS", "WAIT_S", "BUFFS", "EXECS", "READS", "VERSION_COUNT", "ROWS_PROCESSED", "FETCHES","PX_EXECS", "CON_TIME") AS 
  select "GATH_TIME","TARGET_NAME","DBID","INST_ID","SQL_ID","PLAN_HASH_VALUE",DB_USER,"CPUS","ELAPS",WAIT_S,"BUFFS","EXECS","READS",VERSION_COUNT,ROWS_PROCESSED,FETCHES,PX_EXECS,CON_TIME from (
select c.collection_timestamp gath_time,
c.target_name as target_name,c.key_value as dbid,c.key_value2 as inst_id,c.key_value3 as sql_id,c.key_value4 as plan_hash_value,
c.metric_column ,value
from mgmt$metric_details c
where c.target_type = 'oracle_database' and c.METRIC_LABEL='sql_stats') a
pivot (min(value) for metric_column in ('DB_USER' as DB_USER,'CPU_S' as cpus,'ELAP_S' as elaps,'WAIT_S' as WAIT_S,'BUFFER_GETS' as buffs,'EXECS' as execs,'READS' as reads,
'VERSION_COUNT' as VERSION_COUNT,'ROWS_PROCESSED' as ROWS_PROCESSED, 'FETCHES' as FETCHES,'PX_EXECS' as PX_EXECS,'CON_TIME' as CON_TIME));
/
CREATE OR REPLACE FORCE EDITIONABLE VIEW "SYSMAN"."TOTAL_SQL_STATS" ("GATH_TIME", "TARGET_NAME", "DBID", "INST_ID", "NAME", "VALUE") AS 
  select to_date(to_char(c.collection_timestamp,'yyyy-mm-dd hh24:mi:ss'),'yyyy-mm-dd hh24:mi:ss') gath_time,c.target_name as target_name,
c.key_value3 as dbid,c.key_value as inst_id,c.key_value2 as name,value
from mgmt$metric_details c
 where c.target_type = 'oracle_database' and c.METRIC_LABEL='total_sql_stats';
 /
CREATE OR REPLACE FORCE EDITIONABLE VIEW "SYSMAN"."SQL_PLAN_CHANGE" ("GATH_TIME", "TARGET_NAME", "DBID", "INST_ID", "SQL_ID", "EXEC_USER", "PHVS", "BEST_PHV", "B_SUM_EXECS", "B_AVG_ETIME_S", "B_AVG_ECPU_S", "WORST_PHV", "W_SUM_EXECS", "W_AVG_ETIME_S", "W_AVG_CPU_S", "NORM_STDDEV", "RATIO") AS 
  select "GATH_TIME","TARGET_NAME","DBID","INST_ID","SQL_ID","EXEC_USER","PHVS","BEST_PHV","B_SUM_EXECS","B_AVG_ETIME_S","B_AVG_ECPU_S","WORST_PHV","W_SUM_EXECS","W_AVG_ETIME_S","W_AVG_CPU_S","NORM_STDDEV","RATIO" from(
select c.collection_timestamp gath_time,c.target_name as target_name,c.key_value as dbid,c.key_value2 as inst_id,c.key_value3 as sql_id,
c.metric_column,value
from sysman.mgmt$metric_details c
where c.target_type = 'oracle_database' and c.METRIC_LABEL='sql_plan_change')a
pivot(min(value) for metric_column in ('EXEC_USER' as EXEC_USER,'PHVS' as PHVS,'BEST_PHV' as BEST_PHV,'B_SUM_EXECS' as B_SUM_EXECS,'B_AVG_ETIME_S' as B_AVG_ETIME_S,
'B_AVG_ECPU_S' as B_AVG_ECPU_S,'WORST_PHV' as WORST_PHV,'W_SUM_EXECS' as W_SUM_EXECS,'W_AVG_ETIME_S' as W_AVG_ETIME_S,'W_AVG_CPU_S' as W_AVG_CPU_S,
'NORM_STDDEV' as NORM_STDDEV,'RATIO' as RATIO));
/
@ORA_TOPSQL_SKEW_BUFFER_MODEL.sql
@ORA_TOPSQL_SKEW_BUFFER_PER_MODEL.sql
@ORA_TOPSQL_SKEW_CPU_MODEL.sql
@ORA_TOPSQL_SKEW_DISK_MODEL.sql
@ORA_TOPSQL_SKEW_DISK_PER_MODEL.sql
@ORA_TOPSQL_SKEW_ELAP_MODEL.sql
@ORA_TOPSQL_SKEW_EXECS_MODEL.sql
@ORA_TOPSQL_ESM_BUFFER_MODEL.sql
@ORA_TOPSQL_ESM_BUFFER_PER_MODEL.sql
@ORA_TOPSQL_ESM_CPU_MODEL.sql
@ORA_TOPSQL_ESM_DISK_MODEL.sql
@ORA_TOPSQL_ESM_DISK_PER_MODEL.sql
@ORA_TOPSQL_ESM_ELAP_MODEL.sql
@ORA_TOPSQL_ESM_EXECS_MODEL.sql
@ORA_RUN_DETECT_BUFFER_MODEL.sql
@ORA_RUN_DETECT_BUFFER_PER_MODEL.sql
@ORA_RUN_DETECT_CPU_MODEL.sql
@ORA_RUN_DETECT_DISK_MODEL.sql
@ORA_RUN_DETECT_DISK_PER_MODEL.sql
@ORA_RUN_DETECT_ELAP_MODEL.sql
@ORA_RUN_DETECT_EXEC_MODEL.sql
@ORA_PRE_DEAL_SQLDATA.sql
@ORA_AWR_CPU_DATA.sql
@ORA_CLEAN_DATA.sql



------------------------------------------------network 检测------------------------------------------------------
OEM测执行，创建视图：
--Global Cache Statistics 单独检测
create or replace view global_metric as 
select * from MGMT$METRIC_details where  target_type='oracle_database' 
and column_label  in ('Global Cache Average CR Block Request Time (centi-seconds)','Global Cache Average Current Block Request Time (centi-seconds)','Global Cache Blocks Corrupt','Global Cache Blocks Lost');

--Interconnect Traffic
create or replace view transfer_metric as select * from MGMT$METRIC_details where  target_type='oracle_database' 
and column_label  = 'Transfer Rate (MB/s)';

--Network Throughput
create or replace view network_metric as select * from MGMT$METRIC_details where  target_type='oracle_database' 
and column_label  = 'Network Bytes (per second)';

select substr(target_name,instr(target_name,'_',1,1)+1,length(target_name)) target_name,collection_timestamp gath_time,value from network_metric where target_name = 'orcl_orcl1' order by collection_timestamp desc

分析库创建表
create table network_metric_data(gath_time timestamp,dbid number,inst_id number,target_name varchar2(20),value number)

OEM 创建Extend metric
--cache transfer 
select a.instance,(select dbid from v$database) dbid,a.class,a.lost,a.lost_time,a.cr_block,a.CR_BLOCK_TIME,a.CR_BUSY,a.CR_BUSY_TIME,a.CR_CONGESTED,a.CR_CONGESTED_TIME,a.CURRENT_BLOCK,a.CURRENT_BLOCK_TIME,a.CURRENT_BUSY,a.CURRENT_BUSY_TIME,
a.CURRENT_CONGESTED,a.CURRENT_CONGESTED_TIME from gV$INSTANCE_CACHE_TRANSFER a,gv$instance b
where a.inst_id = b.inst_id and a.class in ('data block','undo block','undo header') 
and a.instance <> a.inst_id and a.instance in (select inst_id from gv$instance)

create or replace view cache_transfer as
select * from (
select c.collection_timestamp gath_time,c.target_name as target_name,c.key_value2 as dbid,c.key_value3 as class,c.key_value as inst_id,c.metric_column,c.value
from MGMT$METRIC_details c where  c.target_type='oracle_database' 
and c.metric_label='cache_transfer') a
pivot (min(value) for metric_column in ('lost' as lost,'lost_time' as lost_time,'cr_block' as cr_block,'cr_block_time' as cr_block_time,'cr_busy' as cr_busy,'cr_busy_time' as cr_busy_time,'cr_congested' as cr_congested,
'cr_congested_time' as cr_congested_time,'current_block' as current_block,'current_block_time' as current_block_time,'current_busy' as current_busy,'current_busy_time' as current_busy_time,'current_congested' as current_congested,
'current_congested_time' as current_congested_time))

--RoundTrip 由以下指标组成
	
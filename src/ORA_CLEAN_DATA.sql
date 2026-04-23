create or replace procedure ORA_CLEAN_DATA(gath_time_ timestamp) AUTHID CURRENT_USER as
     model_name_ varchar2(128);  
BEGIN
    BEGIN
		insert into top_sql_data_his
		select * from top_sql_data where (gath_time,dbid,inst_id,sql_id,plan_hash_value) not in (select gath_time,dbid,inst_id,sql_id,plan_hash_value from top_sql_data_his);
		delete from top_sql_data where gath_time<systimestamp-interval'10'day;
		delete from topsql_skew_data where gath_time<systimestamp-interval'10'day;
		delete from topsql_esm_data where gath_time<systimestamp-interval'10'day;
		delete from top_sql_delta_data where gath_time<systimestamp-interval'10'day;
		insert into message_log (log_date,module,msg) values(gath_time_,'ORA_CLEAN_DATA','Clean Data Success');
		commit;
	Exception
		when others then
			insert into message_log (log_date,module,msg) values(gath_time_,'ORA_CLEAN_DATA','Clean Data Failed');
	END;
END;
/
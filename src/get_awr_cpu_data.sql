declare
 SQLERRM_ varchar2(4000);
begin
 for cur in (select dbid,instance_number  from DBA_HIST_DATABASE_INSTANCE) loop
		BEGIN
			ORA_AWR_CPU_DATA(cur.dbid,cur.instance_number);
			commit;
		Exception
			when others then
				SQLERRM_ := SQLERRM||':'||SQLCODE;
				insert into message_log (log_date,module,msg) values(sysdate,'Get AWR CPU DATA',SQLERRM_);
		END;
	end loop;
END;
/
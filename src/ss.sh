#!/bin/bash
export ORACLE_BASE=/oracle/app/oracle
export ORACLE_HOME=/oracle/app/oracle/product/19.3/db
export PATH=$ORACLE_HOME/bin:$PATH:$ORACLE_BASE/ora_scripts/
rm -rf /oracle/dm_script/result.sql
sqlplus dmuser/dmuser@dmdb << EOF
@/oracle/dm_script/ss.sql
@/oracle/dm_script/result.sql
exit;
EOF

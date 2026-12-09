-- SQL*Plus / SQLcl:  @run_all.sql      SQL Developer: open and press F5
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK
SET FEEDBACK OFF SERVEROUTPUT ON

PROMPT Schema...
@@sql/01_schema.sql
PROMPT Reference data and pay rules...
@@sql/02_reference_data.sql
PROMPT Packages...
@@sql/03_packages.sql
@@sql/03b_check_compiled.sql
PROMPT Generating roster (Q4 2026)...
@@sql/04_generate_roster.sql
PROMPT Closing pay periods...
@@sql/05_close_periods.sql

SET FEEDBACK ON
PROMPT Done. Reports: sql/06_reports.sql   Tests: tests/test_pay_engine.sql

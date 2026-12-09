-- Drops every object of the project. Safe to run on an empty schema.
BEGIN
    FOR obj IN (SELECT 'PACKAGE sr_pay' AS ddl FROM dual
                UNION ALL SELECT 'PACKAGE sr_roster' FROM dual
                UNION ALL SELECT 'TABLE sr_payslip_line PURGE' FROM dual
                UNION ALL SELECT 'TABLE sr_payslip PURGE' FROM dual
                UNION ALL SELECT 'TABLE sr_pay_period PURGE' FROM dual
                UNION ALL SELECT 'TABLE sr_deduction_band PURGE' FROM dual
                UNION ALL SELECT 'TABLE sr_pay_rule PURGE' FROM dual
                UNION ALL SELECT 'TABLE sr_premium_day PURGE' FROM dual
                UNION ALL SELECT 'TABLE sr_shift PURGE' FROM dual
                UNION ALL SELECT 'TABLE sr_worker PURGE' FROM dual
                UNION ALL SELECT 'TABLE sr_pay_grade PURGE' FROM dual
                UNION ALL SELECT 'TABLE sr_site PURGE' FROM dual
                UNION ALL SELECT 'SEQUENCE sr_shift_seq' FROM dual
                UNION ALL SELECT 'SEQUENCE sr_payslip_seq' FROM dual)
    LOOP
        BEGIN
            EXECUTE IMMEDIATE 'DROP ' || obj.ddl;
        EXCEPTION
            WHEN OTHERS THEN
                -- ORA-00942 table, ORA-04043 package, ORA-02289 sequence: already gone
                IF SQLCODE NOT IN (-942, -4043, -2289) THEN
                    RAISE;
                END IF;
        END;
    END LOOP;
END;
/

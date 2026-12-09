-- Close the three demo periods. Each close is its own transaction.
BEGIN
    FOR p IN (SELECT period_id FROM sr_pay_period WHERE period_state = 'OPEN' ORDER BY starts_on) LOOP
        sr_pay.close_period(p.period_id);
        COMMIT;
    END LOOP;
END;
/

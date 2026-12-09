-- Unit tests for sr_roster / sr_pay. Run after run_all.sql:
--     @tests/test_pay_engine.sql
-- Uses a throw-away period (March 2030) and two test workers, then rolls
-- everything back, so the demo data is not touched.
SET SERVEROUTPUT ON SIZE UNLIMITED
WHENEVER SQLERROR EXIT SQL.SQLCODE ROLLBACK

DECLARE
    l_failed   PLS_INTEGER := 0;
    l_passed   PLS_INTEGER := 0;
    l_id       NUMBER;
    l_gross    NUMBER;
    l_net      NUMBER;
    l_num      NUMBER;
    l_code     NUMBER;

    PROCEDURE check_eq (p_name IN VARCHAR2, p_actual IN NUMBER, p_expected IN NUMBER) IS
    BEGIN
        IF p_actual = p_expected THEN
            l_passed := l_passed + 1;
            DBMS_OUTPUT.PUT_LINE('ok    ' || p_name);
        ELSE
            l_failed := l_failed + 1;
            DBMS_OUTPUT.PUT_LINE('FAIL  ' || p_name || ': expected ' || p_expected || ', got ' || NVL(TO_CHAR(p_actual), 'NULL'));
        END IF;
    END;

    -- Runs a shift insert that must fail with p_expected_code.
    PROCEDURE expect_rejected (p_name IN VARCHAR2, p_worker IN NUMBER, p_from IN DATE, p_to IN DATE,
                               p_expected_code IN NUMBER) IS
        l_dummy NUMBER;
    BEGIN
        l_dummy := sr_roster.add_shift(p_worker, p_from, p_to, 0, 'DAY');
        check_eq(p_name || ' (no error raised)', 0, p_expected_code);
    EXCEPTION
        WHEN OTHERS THEN
            check_eq(p_name, SQLCODE, p_expected_code);
    END;

    FUNCTION ts (p_text IN VARCHAR2) RETURN DATE IS
    BEGIN
        RETURN TO_DATE(p_text, 'YYYY-MM-DD HH24:MI');
    END;
BEGIN
    SAVEPOINT before_tests;

    ---------------------------------------------------------------- night window
    check_eq('night 21:00-07:00 = 480 min',        sr_pay.night_minutes(ts('2030-01-07 21:00'), ts('2030-01-08 07:00')), 480);
    check_eq('night 23:30-01:00 = 90 min',         sr_pay.night_minutes(ts('2030-01-07 23:30'), ts('2030-01-08 01:00')), 90);
    check_eq('day shift has no night minutes',     sr_pay.night_minutes(ts('2030-01-07 08:00'), ts('2030-01-07 17:00')), 0);
    check_eq('early start 04:00-09:00 = 120 min',  sr_pay.night_minutes(ts('2030-01-07 04:00'), ts('2030-01-07 09:00')), 120);
    check_eq('20:00-08:00 crosses one night = 480', sr_pay.night_minutes(ts('2030-01-07 20:00'), ts('2030-01-08 08:00')), 480);

    ---------------------------------------------------------------- deduction bands
    check_eq('income tax below first band',  sr_pay.deduction('INCOME_TAX', 700), 0);
    check_eq('income tax 1500',              sr_pay.deduction('INCOME_TAX', 1500), 49);      -- 700 * 7%
    check_eq('income tax 3000 (two bands)',  sr_pay.deduction('INCOME_TAX', 3000), 204);     -- 1200*7% + 1000*12%
    check_eq('health 3000 above cap',        sr_pay.deduction('HEALTH', 3000), 40);          -- 2500*1.5% + 500*0.5%
    check_eq('unknown code gives zero',      sr_pay.deduction('NO_SUCH', 3000), 0);

    ---------------------------------------------------------------- fixture
    INSERT INTO sr_pay_period VALUES (203003, DATE '2030-03-01', DATE '2030-03-31', 'OPEN', NULL);
    INSERT INTO sr_premium_day VALUES (DATE '2030-03-20', 'Test holiday', 2);
    INSERT INTO sr_worker VALUES (9901, 'Test Night Worker', 'DC-ABS', 'G1', DATE '2020-01-01', NULL);
    INSERT INTO sr_worker VALUES (9902, 'Test Late Joiner',  'DC-ABS', 'G1', DATE '2030-03-15', NULL);

    -- one day shift with an unpaid hour, then six nights Mon 18 - Sat 23 March
    l_id := sr_roster.add_shift(9901, ts('2030-03-04 08:00'), ts('2030-03-04 17:00'), 60, 'DAY');
    FOR d IN 0 .. 5 LOOP
        l_id := sr_roster.add_shift(9901, DATE '2030-03-18' + d + 22/24, DATE '2030-03-19' + d + 6/24, 0, 'NIGHT');
    END LOOP;

    ---------------------------------------------------------------- roster rules
    expect_rejected('overlap is rejected',          9901, ts('2030-03-18 23:00'), ts('2030-03-19 03:00'), -20012);
    expect_rejected('rest under 11h is rejected',   9901, ts('2030-03-24 09:00'), ts('2030-03-24 15:00'), -20012);
    expect_rejected('14h shift is too long',        9901, ts('2030-03-27 06:00'), ts('2030-03-27 20:00'), -20011);
    expect_rejected('shift before hire date',       9902, ts('2030-03-10 08:00'), ts('2030-03-10 16:00'), -20010);
    expect_rejected('no pay period for the date',   9901, ts('2031-06-02 08:00'), ts('2031-06-02 16:00'), -20013);

    ---------------------------------------------------------------- payslip
    -- Hand calculation, rate 4.80/h:
    --   base      56h x 4.80            = 268.80
    --   night     48h x 4.80 x 0.40     =  92.16
    --   premium    8h on 20 Mar x 4.80  =  38.40   (multiplier 2 -> +1.0)
    --   overtime   8h x 4.80 x 0.50     =  19.20   (48h in week 18-24 Mar)
    --   gross                           = 418.56
    --   pension 4% = 16.74, health 1.5% = 6.28, income tax 0  -> net 395.54
    sr_pay.close_period(203003);

    SELECT gross_azn, net_azn INTO l_gross, l_net FROM sr_payslip WHERE period_id = 203003 AND worker_id = 9901;
    check_eq('gross pay', l_gross, 418.56);
    check_eq('net pay',   l_net,   395.54);

    SELECT line_azn INTO l_num FROM sr_payslip_line l JOIN sr_payslip p ON p.payslip_id = l.payslip_id
     WHERE p.period_id = 203003 AND p.worker_id = 9901 AND l.line_code = 'OVERTIME';
    check_eq('overtime line', l_num, 19.20);

    SELECT SUM(l.line_azn) INTO l_num FROM sr_payslip_line l JOIN sr_payslip p ON p.payslip_id = l.payslip_id
     WHERE p.period_id = 203003 AND p.worker_id = 9901;
    check_eq('payslip lines add up to net', l_num, l_net);

    SELECT COUNT(*) INTO l_num FROM sr_payslip WHERE period_id = 203003 AND worker_id = 9902;
    check_eq('worker without shifts gets no payslip', l_num, 0);

    ---------------------------------------------------------------- period state
    expect_rejected('cannot add shift to closed period', 9901, ts('2030-03-28 08:00'), ts('2030-03-28 16:00'), -20013);

    BEGIN
        sr_pay.close_period(203003);
        l_code := 0;
    EXCEPTION
        WHEN sr_pay.e_period_state THEN l_code := SQLCODE;
    END;
    check_eq('closing twice is refused', l_code, -20020);

    sr_pay.reopen_period(203003);
    SELECT COUNT(*) INTO l_num FROM sr_payslip WHERE period_id = 203003;
    check_eq('reopen removes payslips', l_num, 0);

    sr_pay.close_period(203003);
    SELECT gross_azn INTO l_num FROM sr_payslip WHERE period_id = 203003 AND worker_id = 9901;
    check_eq('re-close gives the same gross', l_num, 418.56);

    ROLLBACK TO before_tests;

    DBMS_OUTPUT.PUT_LINE(CHR(10) || l_passed || ' passed, ' || l_failed || ' failed');
    IF l_failed > 0 THEN
        RAISE_APPLICATION_ERROR(-20900, l_failed || ' test(s) failed');
    END IF;
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK TO before_tests;
        RAISE;
END;
/

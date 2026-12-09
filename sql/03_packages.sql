-- sr_roster: the only way shifts get into sr_shift.
-- sr_pay:    pay calculation and period closing.
-- Neither package commits; the caller decides.

CREATE OR REPLACE PACKAGE sr_roster AS
    e_not_employed    EXCEPTION;  PRAGMA EXCEPTION_INIT(e_not_employed,   -20010);
    e_bad_length      EXCEPTION;  PRAGMA EXCEPTION_INIT(e_bad_length,     -20011);
    e_shift_conflict  EXCEPTION;  PRAGMA EXCEPTION_INIT(e_shift_conflict, -20012);
    e_period_locked   EXCEPTION;  PRAGMA EXCEPTION_INIT(e_period_locked,  -20013);

    FUNCTION add_shift (
        p_worker_id  IN sr_shift.worker_id%TYPE,
        p_starts_at  IN DATE,
        p_ends_at    IN DATE,
        p_break_min  IN NUMBER DEFAULT 0,
        p_kind       IN VARCHAR2 DEFAULT 'DAY'
    ) RETURN sr_shift.shift_id%TYPE;

    PROCEDURE set_attendance (
        p_shift_id   IN sr_shift.shift_id%TYPE,
        p_attendance IN VARCHAR2
    );
END sr_roster;
/

CREATE OR REPLACE PACKAGE BODY sr_roster AS

    FUNCTION rule_value (p_code IN VARCHAR2) RETURN NUMBER IS
        l_val sr_pay_rule.num_value%TYPE;
    BEGIN
        SELECT num_value INTO l_val FROM sr_pay_rule WHERE rule_code = p_code;
        RETURN l_val;
    END rule_value;

    PROCEDURE assert_period_open (p_day IN DATE) IS
        l_state sr_pay_period.period_state%TYPE;
    BEGIN
        SELECT period_state
          INTO l_state
          FROM sr_pay_period
         WHERE TRUNC(p_day) BETWEEN starts_on AND ends_on;

        IF l_state <> 'OPEN' THEN
            RAISE_APPLICATION_ERROR(-20013, 'Pay period for ' || TO_CHAR(p_day, 'YYYY-MM-DD') || ' is closed');
        END IF;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20013, 'No pay period covers ' || TO_CHAR(p_day, 'YYYY-MM-DD'));
    END assert_period_open;

    FUNCTION add_shift (
        p_worker_id  IN sr_shift.worker_id%TYPE,
        p_starts_at  IN DATE,
        p_ends_at    IN DATE,
        p_break_min  IN NUMBER DEFAULT 0,
        p_kind       IN VARCHAR2 DEFAULT 'DAY'
    ) RETURN sr_shift.shift_id%TYPE
    IS
        l_hired     DATE;
        l_left      DATE;
        l_rest      NUMBER := rule_value('MIN_REST_HOURS') / 24;
        l_clash     sr_shift%ROWTYPE;
        l_shift_id  sr_shift.shift_id%TYPE;
    BEGIN
        -- Lock the worker so two sessions cannot squeeze in overlapping shifts.
        BEGIN
            SELECT hired_on, left_on
              INTO l_hired, l_left
              FROM sr_worker
             WHERE worker_id = p_worker_id
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE_APPLICATION_ERROR(-20010, 'Unknown worker ' || p_worker_id);
        END;

        IF p_starts_at < l_hired OR p_starts_at >= NVL(l_left + 1, p_starts_at + 1) THEN
            RAISE_APPLICATION_ERROR(-20010, 'Worker ' || p_worker_id || ' is not employed on '
                                            || TO_CHAR(p_starts_at, 'YYYY-MM-DD'));
        END IF;

        IF p_ends_at <= p_starts_at
           OR (p_ends_at - p_starts_at) * 24 > rule_value('MAX_SHIFT_HOURS')
           OR p_break_min >= (p_ends_at - p_starts_at) * 1440
        THEN
            RAISE_APPLICATION_ERROR(-20011, 'Shift length/break not accepted: '
                                            || TO_CHAR(p_starts_at, 'YYYY-MM-DD HH24:MI') || ' - '
                                            || TO_CHAR(p_ends_at, 'YYYY-MM-DD HH24:MI'));
        END IF;

        assert_period_open(p_starts_at);

        -- One query covers both overlap and too-short rest: widen the new
        -- shift by the rest time on both sides and look for anything inside.
        BEGIN
            SELECT *
              INTO l_clash
              FROM sr_shift
             WHERE worker_id = p_worker_id
               AND attendance <> 'CANCELLED'
               AND starts_at < p_ends_at + l_rest
               AND ends_at + l_rest > p_starts_at
               AND ROWNUM = 1;

            RAISE_APPLICATION_ERROR(-20012,
                CASE WHEN l_clash.starts_at < p_ends_at AND l_clash.ends_at > p_starts_at
                     THEN 'Overlaps shift ' ELSE 'Less than minimum rest from shift ' END
                || l_clash.shift_id || ' (' || TO_CHAR(l_clash.starts_at, 'YYYY-MM-DD HH24:MI') || ')');
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                NULL;
        END;

        INSERT INTO sr_shift (shift_id, worker_id, starts_at, ends_at, break_min, shift_kind)
        VALUES (sr_shift_seq.NEXTVAL, p_worker_id, p_starts_at, p_ends_at, p_break_min, p_kind)
        RETURNING shift_id INTO l_shift_id;

        RETURN l_shift_id;
    END add_shift;

    PROCEDURE set_attendance (
        p_shift_id   IN sr_shift.shift_id%TYPE,
        p_attendance IN VARCHAR2
    ) IS
        l_start DATE;
    BEGIN
        SELECT starts_at INTO l_start FROM sr_shift WHERE shift_id = p_shift_id FOR UPDATE;
        assert_period_open(l_start);

        UPDATE sr_shift SET attendance = p_attendance WHERE shift_id = p_shift_id;
    END set_attendance;

END sr_roster;
/


CREATE OR REPLACE PACKAGE sr_pay AS
    e_period_state EXCEPTION;  PRAGMA EXCEPTION_INIT(e_period_state, -20020);

    -- Minutes of [p_from, p_to) that fall into the night window.
    FUNCTION night_minutes (p_from IN DATE, p_to IN DATE) RETURN NUMBER;

    -- Progressive deduction for one deduction_code on a gross amount.
    FUNCTION deduction (p_code IN VARCHAR2, p_gross IN NUMBER) RETURN NUMBER;

    PROCEDURE close_period  (p_period_id IN sr_pay_period.period_id%TYPE);
    PROCEDURE reopen_period (p_period_id IN sr_pay_period.period_id%TYPE);
END sr_pay;
/

CREATE OR REPLACE PACKAGE BODY sr_pay AS

    FUNCTION rule_value (p_code IN VARCHAR2) RETURN NUMBER IS
        l_val sr_pay_rule.num_value%TYPE;
    BEGIN
        SELECT num_value INTO l_val FROM sr_pay_rule WHERE rule_code = p_code;
        RETURN l_val;
    END rule_value;

    FUNCTION night_minutes (p_from IN DATE, p_to IN DATE) RETURN NUMBER IS
        l_from_h  NUMBER := rule_value('NIGHT_FROM_HOUR');
        l_to_h    NUMBER := rule_value('NIGHT_TO_HOUR');
        l_day     DATE   := TRUNC(p_from) - 1;   -- a night that began yesterday may still be running
        l_total   NUMBER := 0;
        l_w_from  DATE;
        l_w_to    DATE;
    BEGIN
        WHILE l_day <= TRUNC(p_to) LOOP
            l_w_from := l_day + l_from_h / 24;
            l_w_to   := l_day + 1 + l_to_h / 24;
            l_total  := l_total + GREATEST(0, LEAST(p_to, l_w_to) - GREATEST(p_from, l_w_from));
            l_day    := l_day + 1;
        END LOOP;
        RETURN ROUND(l_total * 1440, 2);
    END night_minutes;

    FUNCTION deduction (p_code IN VARCHAR2, p_gross IN NUMBER) RETURN NUMBER IS
        l_amount NUMBER;
    BEGIN
        SELECT NVL(SUM((LEAST(p_gross, NVL(upper_azn, p_gross)) - lower_azn) * rate_pct / 100), 0)
          INTO l_amount
          FROM sr_deduction_band
         WHERE deduction_code = p_code
           AND p_gross > lower_azn;
        RETURN ROUND(l_amount, 2);
    END deduction;

    PROCEDURE add_line (p_payslip IN NUMBER, p_code IN VARCHAR2, p_hours IN NUMBER, p_amount IN NUMBER) IS
    BEGIN
        IF p_amount <> 0 OR p_code = 'BASE' THEN
            INSERT INTO sr_payslip_line (payslip_id, line_code, qty_hours, line_azn)
            VALUES (p_payslip, p_code, ROUND(p_hours, 2), p_amount);
        END IF;
    END add_line;

    PROCEDURE close_period (p_period_id IN sr_pay_period.period_id%TYPE) IS
        l_period      sr_pay_period%ROWTYPE;
        l_night_up    NUMBER := rule_value('NIGHT_UPLIFT');
        l_ot_up       NUMBER := rule_value('OT_UPLIFT');
        l_ot_limit    NUMBER := rule_value('WEEK_OT_HOURS') * 60;
        l_payslip     sr_payslip.payslip_id%TYPE;
        l_base        NUMBER;
        l_night       NUMBER;
        l_premium     NUMBER;
        l_overtime    NUMBER;
        l_gross       NUMBER;
        l_tax         NUMBER;
        l_pension     NUMBER;
        l_health      NUMBER;
    BEGIN
        SELECT * INTO l_period FROM sr_pay_period WHERE period_id = p_period_id FOR UPDATE;

        IF l_period.period_state <> 'OPEN' THEN
            RAISE_APPLICATION_ERROR(-20020, 'Period ' || p_period_id || ' is already closed');
        END IF;

        -- A shift belongs to the period it starts in. Breaks are unpaid and
        -- assumed to be spread evenly over the shift, so night and premium-day
        -- minutes are scaled by the paid share of the shift.
        -- Overtime is counted per ISO week and paid in the period in which
        -- the week ends (Sunday), using all shifts of that week.
        FOR w IN (
            WITH worked AS (
                SELECT s.worker_id,
                       s.starts_at,
                       s.ends_at,
                       (s.ends_at - s.starts_at) * 1440                          AS raw_min,
                       (s.ends_at - s.starts_at) * 1440 - s.break_min            AS paid_min
                  FROM sr_shift s
                 WHERE s.attendance = 'WORKED'
            ), shift_calc AS (
                SELECT x.worker_id,
                       x.paid_min,
                       sr_pay.night_minutes(x.starts_at, x.ends_at) * x.paid_min / x.raw_min AS night_min,
                       NVL((SELECT SUM(GREATEST(0, LEAST(x.ends_at, d.premium_on + 1)
                                                 - GREATEST(x.starts_at, d.premium_on)) * 1440)
                              FROM sr_premium_day d
                             WHERE d.premium_on < x.ends_at
                               AND d.premium_on + 1 > x.starts_at), 0) * x.paid_min / x.raw_min AS premium_min,
                       -- same overlap, weighted by the extra part of the multiplier
                       NVL((SELECT SUM(GREATEST(0, LEAST(x.ends_at, d.premium_on + 1)
                                                 - GREATEST(x.starts_at, d.premium_on)) * 1440 * (d.multiplier - 1))
                              FROM sr_premium_day d
                             WHERE d.premium_on < x.ends_at
                               AND d.premium_on + 1 > x.starts_at), 0) * x.paid_min / x.raw_min AS premium_wmin
                  FROM worked x
                 WHERE x.starts_at >= l_period.starts_on
                   AND x.starts_at <  l_period.ends_on + 1
            ), in_period AS (
                SELECT worker_id,
                       SUM(paid_min)     AS paid_min,
                       SUM(night_min)    AS night_min,
                       SUM(premium_min)  AS premium_min,
                       SUM(premium_wmin) AS premium_wmin
                  FROM shift_calc
                 GROUP BY worker_id
            ), weeks AS (
                SELECT worker_id, SUM(GREATEST(week_min - l_ot_limit, 0)) AS ot_min
                  FROM (SELECT worker_id, TRUNC(starts_at, 'IW') AS week_start, SUM(paid_min) AS week_min
                          FROM worked
                         GROUP BY worker_id, TRUNC(starts_at, 'IW'))
                 WHERE week_start + 6 BETWEEN l_period.starts_on AND l_period.ends_on
                 GROUP BY worker_id
            )
            SELECT wk.worker_id,
                   g.hourly_azn,
                   NVL(p.paid_min, 0)     AS paid_min,
                   NVL(p.night_min, 0)    AS night_min,
                   NVL(p.premium_min, 0)  AS premium_min,
                   NVL(p.premium_wmin, 0) AS premium_wmin,
                   NVL(o.ot_min, 0)       AS ot_min
              FROM sr_worker wk
              JOIN sr_pay_grade g ON g.grade_code = wk.grade_code
              LEFT JOIN in_period p ON p.worker_id = wk.worker_id
              LEFT JOIN weeks o     ON o.worker_id = wk.worker_id
             WHERE p.worker_id IS NOT NULL OR o.ot_min > 0
             ORDER BY wk.worker_id
        ) LOOP
            l_base     := ROUND(w.paid_min / 60 * w.hourly_azn, 2);
            l_night    := ROUND(w.night_min / 60 * w.hourly_azn * l_night_up, 2);
            l_premium  := ROUND(w.premium_wmin / 60 * w.hourly_azn, 2);
            l_overtime := ROUND(w.ot_min / 60 * w.hourly_azn * l_ot_up, 2);
            l_gross    := l_base + l_night + l_premium + l_overtime;

            l_tax     := deduction('INCOME_TAX', l_gross);
            l_pension := deduction('PENSION', l_gross);
            l_health  := deduction('HEALTH', l_gross);

            INSERT INTO sr_payslip (payslip_id, period_id, worker_id, paid_hours, gross_azn, deductions_azn, net_azn)
            VALUES (sr_payslip_seq.NEXTVAL, p_period_id, w.worker_id, ROUND(w.paid_min / 60, 2), l_gross,
                    l_tax + l_pension + l_health, l_gross - l_tax - l_pension - l_health)
            RETURNING payslip_id INTO l_payslip;

            -- deduction lines are negative, so SUM(line_azn) per payslip = net
            add_line(l_payslip, 'BASE',        w.paid_min / 60,    l_base);
            add_line(l_payslip, 'NIGHT',       w.night_min / 60,   l_night);
            add_line(l_payslip, 'PREMIUM_DAY', w.premium_min / 60, l_premium);
            add_line(l_payslip, 'OVERTIME',    w.ot_min / 60,      l_overtime);
            add_line(l_payslip, 'INCOME_TAX',  NULL, -l_tax);
            add_line(l_payslip, 'PENSION',     NULL, -l_pension);
            add_line(l_payslip, 'HEALTH',      NULL, -l_health);
        END LOOP;

        UPDATE sr_pay_period
           SET period_state = 'CLOSED',
               closed_at    = SYSDATE
         WHERE period_id = p_period_id;
    END close_period;

    PROCEDURE reopen_period (p_period_id IN sr_pay_period.period_id%TYPE) IS
        l_state sr_pay_period.period_state%TYPE;
    BEGIN
        SELECT period_state INTO l_state FROM sr_pay_period WHERE period_id = p_period_id FOR UPDATE;

        IF l_state <> 'CLOSED' THEN
            RAISE_APPLICATION_ERROR(-20020, 'Period ' || p_period_id || ' is not closed');
        END IF;

        DELETE FROM sr_payslip WHERE period_id = p_period_id;   -- lines go with ON DELETE CASCADE

        UPDATE sr_pay_period
           SET period_state = 'OPEN',
               closed_at    = NULL
         WHERE period_id = p_period_id;
    END reopen_period;

END sr_pay;
/

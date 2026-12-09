-- Synthetic workers and a Q4 2026 roster, built through sr_roster.add_shift
-- so every generated shift passes the same validation as a real one.
-- DBMS_RANDOM.SEED makes the run repeatable on the same Oracle version.
SET SERVEROUTPUT ON

DECLARE
    TYPE t_names IS TABLE OF VARCHAR2(30);
    l_first_m  t_names := t_names('Elvin', 'Rashad', 'Kamran', 'Tural', 'Orxan', 'Nijat', 'Ramil', 'Farid',
                                  'Samir', 'Vugar', 'Emin', 'Ilkin', 'Murad', 'Anar');
    l_first_f  t_names := t_names('Aysel', 'Gunel', 'Leyla', 'Nigar', 'Sevinj', 'Aynur', 'Konul', 'Lala',
                                  'Narmin', 'Turkan', 'Ulviyya', 'Sabina');
    l_last     t_names := t_names('Aliyev', 'Huseynov', 'Mammadov', 'Guliyev', 'Hasanov', 'Ismayilov',
                                  'Abbasov', 'Karimov', 'Rzayev', 'Orujov', 'Babayev', 'Jafarov', 'Valiyev');

    TYPE t_worker IS RECORD (
        worker_id  NUMBER,
        site_code  VARCHAR2(6),
        pattern    VARCHAR2(8),
        hired_on   DATE,
        left_on    DATE,
        sixth_day  NUMBER          -- chance of working a 6th day in a week
    );
    TYPE t_workers IS TABLE OF t_worker INDEX BY PLS_INTEGER;
    l_workers  t_workers;

    l_q_start  CONSTANT DATE := DATE '2026-10-01';
    l_q_end    CONSTANT DATE := DATE '2026-12-31';

    l_created   PLS_INTEGER := 0;
    l_rejected  PLS_INTEGER := 0;
    l_id        NUMBER;
    l_week      DATE;
    l_day       DATE;
    l_kind      VARCHAR2(8);
    l_off1      PLS_INTEGER;
    l_off2      PLS_INTEGER;
    l_name      sr_worker.full_name%TYPE;

    FUNCTION pick (p_list IN t_names) RETURN VARCHAR2 IS
    BEGIN
        RETURN p_list(TRUNC(DBMS_RANDOM.VALUE(1, p_list.COUNT + 1)));
    END;

    -- Standard 8 paid hours for every shift type
    PROCEDURE try_shift (p_worker IN t_worker, p_day IN DATE, p_kind IN VARCHAR2) IS
        l_from DATE;
        l_to   DATE;
        l_brk  NUMBER;
    BEGIN
        IF p_day < p_worker.hired_on OR p_day > NVL(p_worker.left_on, p_day) THEN
            RETURN;
        END IF;

        CASE p_kind
            WHEN 'DAY'     THEN l_from := p_day + 8/24;     l_to := p_day + 17/24;      l_brk := 60;
            WHEN 'EVENING' THEN l_from := p_day + 14/24;    l_to := p_day + 22.5/24;    l_brk := 30;
            WHEN 'NIGHT'   THEN l_from := p_day + 22/24;    l_to := p_day + 1 + 7/24;   l_brk := 60;
            ELSE                l_from := p_day + 9/24;     l_to := p_day + 14/24;      l_brk := 0;
        END CASE;

        l_id := sr_roster.add_shift(p_worker.worker_id, l_from, l_to, l_brk, p_kind);
        l_created := l_created + 1;

        -- about 2% no-shows, 1% cancelled by the planner
        CASE
            WHEN DBMS_RANDOM.VALUE < 0.02 THEN sr_roster.set_attendance(l_id, 'NO_SHOW');
            WHEN DBMS_RANDOM.VALUE < 0.01 THEN sr_roster.set_attendance(l_id, 'CANCELLED');
            ELSE NULL;
        END CASE;
    EXCEPTION
        WHEN sr_roster.e_shift_conflict THEN
            l_rejected := l_rejected + 1;
    END try_shift;

BEGIN
    DBMS_RANDOM.SEED(4417);

    FOR i IN 1 .. 42 LOOP
        l_workers(i).worker_id := 7000 + i;
        l_workers(i).site_code := CASE WHEN i <= 20 THEN 'DC-ABS' WHEN i <= 30 THEN 'DC-GNC' ELSE 'ST-24N' END;
        l_workers(i).pattern   := CASE MOD(i, 5) WHEN 0 THEN 'NIGHT' WHEN 1 THEN 'EVENING' WHEN 2 THEN 'ROTA' ELSE 'DAY' END;
        l_workers(i).hired_on  := DATE '2019-01-01' + TRUNC(DBMS_RANDOM.VALUE(0, 2700));
        l_workers(i).sixth_day := CASE WHEN DBMS_RANDOM.VALUE < 0.3 THEN 0.45 ELSE 0.05 END;

        -- a few joiners during the quarter and two leavers
        IF i IN (12, 27, 39) THEN
            l_workers(i).hired_on := l_q_start + TRUNC(DBMS_RANDOM.VALUE(20, 70));
        END IF;
        IF i IN (8, 33) THEN
            l_workers(i).left_on := l_q_start + TRUNC(DBMS_RANDOM.VALUE(30, 80));
        END IF;

        IF MOD(i, 3) = 0 THEN
            l_name := pick(l_first_f) || ' ' || pick(l_last) || 'a';   -- Aliyev -> Aliyeva
        ELSE
            l_name := pick(l_first_m) || ' ' || pick(l_last);
        END IF;

        INSERT INTO sr_worker (worker_id, full_name, site_code, grade_code, hired_on, left_on)
        VALUES (l_workers(i).worker_id,
                l_name,
                l_workers(i).site_code,
                CASE WHEN MOD(i, 10) = 0 THEN 'G3' WHEN MOD(i, 3) = 1 THEN 'G2' ELSE 'G1' END,
                l_workers(i).hired_on,
                l_workers(i).left_on);
    END LOOP;

    -- Monday of the week that contains 1 Oct
    l_week := TRUNC(l_q_start, 'IW');
    WHILE l_week <= l_q_end LOOP
        FOR i IN 1 .. l_workers.COUNT LOOP
            -- distribution centres mostly rest at weekends, the store rotates days off
            IF l_workers(i).site_code LIKE 'DC%' AND DBMS_RANDOM.VALUE < 0.8 THEN
                l_off1 := 5; l_off2 := 6;
            ELSE
                l_off1 := TRUNC(DBMS_RANDOM.VALUE(0, 7));
                l_off2 := MOD(l_off1 + 1 + TRUNC(DBMS_RANDOM.VALUE(0, 5)), 7);
            END IF;
            IF DBMS_RANDOM.VALUE < l_workers(i).sixth_day THEN
                l_off2 := l_off1;   -- only one day off this week
            END IF;

            l_kind := l_workers(i).pattern;
            IF l_kind = 'ROTA' THEN
                l_kind := CASE MOD(TO_NUMBER(TO_CHAR(l_week, 'IW')), 3)
                               WHEN 0 THEN 'DAY' WHEN 1 THEN 'EVENING' ELSE 'NIGHT' END;
            END IF;

            FOR d IN 0 .. 6 LOOP
                l_day := l_week + d;
                CONTINUE WHEN l_day NOT BETWEEN l_q_start AND l_q_end;

                IF d NOT IN (l_off1, l_off2) THEN
                    try_shift(l_workers(i), l_day, l_kind);
                ELSIF DBMS_RANDOM.VALUE < 0.06 THEN
                    -- short extra shift on a day off; rejected when rest is too short
                    try_shift(l_workers(i), l_day, 'EXTRA');
                END IF;
            END LOOP;
        END LOOP;
        l_week := l_week + 7;
    END LOOP;

    -- peak days: whoever is off gets called in (store: Black Friday, DCs: stock count).
    -- People already on shift that day are simply rejected by the rest rule.
    FOR i IN 1 .. l_workers.COUNT LOOP
        IF l_workers(i).site_code = 'ST-24N' THEN
            try_shift(l_workers(i), DATE '2026-11-27', 'EXTRA');
        ELSE
            try_shift(l_workers(i), DATE '2026-12-26', 'EXTRA');
        END IF;
    END LOOP;

    COMMIT;
    DBMS_OUTPUT.PUT_LINE('workers: ' || l_workers.COUNT || ', shifts created: ' || l_created
                         || ', rejected by roster rules: ' || l_rejected);
END;
/

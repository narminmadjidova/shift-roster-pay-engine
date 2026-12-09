-- Reports on closed pay periods. Standalone queries, run one at a time.


-- 1. Payroll cost per site and month, split by pay component.
SELECT p.period_id,
       w.site_code,
       COUNT(DISTINCT s.worker_id)                                          AS workers_paid,
       SUM(CASE WHEN l.line_code = 'BASE'        THEN l.line_azn END)     AS base_azn,
       SUM(CASE WHEN l.line_code = 'NIGHT'       THEN l.line_azn END)     AS night_azn,
       SUM(CASE WHEN l.line_code = 'PREMIUM_DAY' THEN l.line_azn END)     AS premium_day_azn,
       SUM(CASE WHEN l.line_code = 'OVERTIME'    THEN l.line_azn END)     AS overtime_azn,
       SUM(CASE WHEN l.line_azn > 0 THEN l.line_azn END)                AS gross_azn
  FROM sr_pay_period p
  JOIN sr_payslip s       ON s.period_id = p.period_id
  JOIN sr_worker w        ON w.worker_id = s.worker_id
  JOIN sr_payslip_line l  ON l.payslip_id = s.payslip_id
 WHERE p.period_state = 'CLOSED'
 GROUP BY p.period_id, w.site_code
 ORDER BY p.period_id, w.site_code;


-- 2. How much of each site's gross is premium pay (night + premium days + overtime).
--    A high share means the site is staffed around the clock or understaffed.
SELECT w.site_code,
       ROUND(SUM(s.gross_azn), 2)                                        AS gross_azn,
       ROUND(SUM(NVL(pr.premium_azn, 0)), 2)                             AS premium_azn,
       ROUND(100 * SUM(NVL(pr.premium_azn, 0)) / SUM(s.gross_azn), 1)    AS premium_share_pct
  FROM sr_payslip s
  JOIN sr_worker w ON w.worker_id = s.worker_id
  LEFT JOIN (SELECT payslip_id, SUM(line_azn) AS premium_azn
               FROM sr_payslip_line
              WHERE line_code IN ('NIGHT', 'PREMIUM_DAY', 'OVERTIME')
              GROUP BY payslip_id) pr
         ON pr.payslip_id = s.payslip_id
 GROUP BY w.site_code
 ORDER BY premium_share_pct DESC;


-- 3. Weekly hours per worker; anything over 48 paid hours is a compliance flag.
SELECT w.worker_id,
       w.full_name,
       w.site_code,
       TO_CHAR(TRUNC(sh.starts_at, 'IW'), 'YYYY-MM-DD')                               AS week_monday,
       COUNT(*)                                                                       AS shifts,
       ROUND(SUM((sh.ends_at - sh.starts_at) * 24 - sh.break_min / 60), 1)            AS paid_hours
  FROM sr_shift sh
  JOIN sr_worker w ON w.worker_id = sh.worker_id
 WHERE sh.attendance = 'WORKED'
 GROUP BY w.worker_id, w.full_name, w.site_code, TRUNC(sh.starts_at, 'IW')
HAVING SUM((sh.ends_at - sh.starts_at) * 24 - sh.break_min / 60) > 48
 ORDER BY paid_hours DESC, week_monday;


-- 4. No-show rate by site and shift type.
SELECT w.site_code,
       sh.shift_kind,
       COUNT(*)                                                                       AS planned,
       COUNT(CASE WHEN sh.attendance = 'NO_SHOW' THEN 1 END)                          AS no_shows,
       ROUND(100 * COUNT(CASE WHEN sh.attendance = 'NO_SHOW' THEN 1 END) / COUNT(*), 2) AS no_show_pct
  FROM sr_shift sh
  JOIN sr_worker w ON w.worker_id = sh.worker_id
 WHERE sh.attendance <> 'CANCELLED'
 GROUP BY w.site_code, sh.shift_kind
 ORDER BY w.site_code, sh.shift_kind;


-- 5. Rest-time audit straight from the table. Should be empty because every
--    shift went through sr_roster.add_shift; a row here means someone bypassed it.
SELECT *
  FROM (SELECT sh.worker_id,
               sh.shift_id,
               sh.starts_at,
               LAG(sh.ends_at) OVER (PARTITION BY sh.worker_id ORDER BY sh.starts_at)              AS prev_end,
               ROUND((sh.starts_at - LAG(sh.ends_at) OVER (PARTITION BY sh.worker_id
                                                           ORDER BY sh.starts_at)) * 24, 1)        AS rest_hours
          FROM sr_shift sh
         WHERE sh.attendance <> 'CANCELLED')
 WHERE rest_hours < (SELECT num_value FROM sr_pay_rule WHERE rule_code = 'MIN_REST_HOURS');


-- 6. Effective net hourly pay by grade: what a paid hour is really worth
--    to the worker after premiums and deductions.
SELECT w.grade_code,
       g.hourly_azn                                           AS base_rate,
       COUNT(*)                                               AS payslips,
       ROUND(SUM(s.gross_azn) / SUM(s.paid_hours), 2)         AS gross_per_hour,
       ROUND(SUM(s.net_azn) / SUM(s.paid_hours), 2)           AS net_per_hour,
       ROUND(MIN(s.net_azn / NULLIF(s.paid_hours, 0)), 2)     AS lowest_net_per_hour,
       ROUND(MAX(s.net_azn / NULLIF(s.paid_hours, 0)), 2)     AS highest_net_per_hour
  FROM sr_payslip s
  JOIN sr_worker w    ON w.worker_id = s.worker_id
  JOIN sr_pay_grade g ON g.grade_code = w.grade_code
 GROUP BY w.grade_code, g.hourly_azn
 ORDER BY w.grade_code;


-- 7. Who carries the night shifts: top 10 workers by night hours this quarter.
SELECT *
  FROM (SELECT w.worker_id,
               w.full_name,
               w.site_code,
               SUM(l.qty_hours)                                       AS night_hours,
               SUM(l.line_azn)                                      AS night_premium_azn,
               RANK() OVER (ORDER BY SUM(l.qty_hours) DESC)           AS rnk
          FROM sr_payslip_line l
          JOIN sr_payslip s ON s.payslip_id = l.payslip_id
          JOIN sr_worker w  ON w.worker_id = s.worker_id
         WHERE l.line_code = 'NIGHT'
         GROUP BY w.worker_id, w.full_name, w.site_code)
 WHERE rnk <= 10
 ORDER BY rnk;


-- 8. Reconciliation: payslip header vs its lines. Must return no rows.
SELECT s.payslip_id,
       s.gross_azn,
       s.net_azn,
       SUM(CASE WHEN l.line_azn > 0 THEN l.line_azn END) AS lines_gross,
       SUM(l.line_azn)                                     AS lines_net
  FROM sr_payslip s
  JOIN sr_payslip_line l ON l.payslip_id = s.payslip_id
 GROUP BY s.payslip_id, s.gross_azn, s.net_azn
HAVING SUM(CASE WHEN l.line_azn > 0 THEN l.line_azn END) <> s.gross_azn
    OR SUM(l.line_azn) <> s.net_azn;

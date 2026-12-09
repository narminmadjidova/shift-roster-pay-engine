-- Sites, grades, rules and the demo pay periods (Q4 2026).
-- Deduction rates below are ILLUSTRATIVE. Replace them with the rates that
-- apply to your employer before using the numbers for anything real.

INSERT INTO sr_site VALUES ('DC-ABS', 'Absheron distribution centre', 'Baku');
INSERT INTO sr_site VALUES ('DC-GNC', 'Ganja cross-dock', 'Ganja');
INSERT INTO sr_site VALUES ('ST-24N', 'Narimanov 24h store', 'Baku');

INSERT INTO sr_pay_grade VALUES ('G1', 'Picker / cashier', 4.80);
INSERT INTO sr_pay_grade VALUES ('G2', 'Forklift operator / senior cashier', 6.20);
INSERT INTO sr_pay_grade VALUES ('G3', 'Shift lead', 8.50);

INSERT INTO sr_pay_rule VALUES ('NIGHT_FROM_HOUR', 22, 'Night window starts (hour of day)');
INSERT INTO sr_pay_rule VALUES ('NIGHT_TO_HOUR', 6, 'Night window ends next morning');
INSERT INTO sr_pay_rule VALUES ('NIGHT_UPLIFT', 0.40, 'Extra share of base rate per night hour');
INSERT INTO sr_pay_rule VALUES ('WEEK_OT_HOURS', 40, 'Paid hours per ISO week before overtime starts');
INSERT INTO sr_pay_rule VALUES ('OT_UPLIFT', 0.50, 'Extra share of base rate per overtime hour');
INSERT INTO sr_pay_rule VALUES ('MAX_SHIFT_HOURS', 13, 'Longest shift the roster accepts');
INSERT INTO sr_pay_rule VALUES ('MIN_REST_HOURS', 11, 'Minimum rest between two shifts of one worker');

-- Labels only describe why the day is paid extra; the multiplier is what counts.
INSERT INTO sr_premium_day VALUES (DATE '2026-11-09', 'State Flag Day', 2.00);
INSERT INTO sr_premium_day VALUES (DATE '2026-11-10', 'Victory Day (moved from Sunday)', 2.00);
INSERT INTO sr_premium_day VALUES (DATE '2026-11-27', 'Black Friday peak', 1.50);
INSERT INTO sr_premium_day VALUES (DATE '2026-12-26', 'Year-end stock count', 1.25);
INSERT INTO sr_premium_day VALUES (DATE '2026-12-31', 'Solidarity Day / New Year eve', 2.00);

INSERT INTO sr_deduction_band VALUES (1, 'INCOME_TAX', 0, 800, 0);
INSERT INTO sr_deduction_band VALUES (2, 'INCOME_TAX', 800, 2000, 7);
INSERT INTO sr_deduction_band VALUES (3, 'INCOME_TAX', 2000, NULL, 12);
INSERT INTO sr_deduction_band VALUES (4, 'PENSION', 0, NULL, 4);
INSERT INTO sr_deduction_band VALUES (5, 'HEALTH', 0, 2500, 1.5);
INSERT INTO sr_deduction_band VALUES (6, 'HEALTH', 2500, NULL, 0.5);

INSERT INTO sr_pay_period VALUES (202610, DATE '2026-10-01', DATE '2026-10-31', 'OPEN', NULL);
INSERT INTO sr_pay_period VALUES (202611, DATE '2026-11-01', DATE '2026-11-30', 'OPEN', NULL);
INSERT INTO sr_pay_period VALUES (202612, DATE '2026-12-01', DATE '2026-12-31', 'OPEN', NULL);

COMMIT;

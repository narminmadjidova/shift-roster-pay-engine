# Shift Roster Pay Engine

Oracle PL/SQL engine that turns a shift roster into payslips for hourly staff working around the clock: warehouse pickers, forklift operators, night cashiers.

It handles the parts that make shift pay awkward to do in Excel:

- **night hours** – any part of a shift inside the night window (22:00–06:00 by default) earns an uplift, including shifts that cross midnight;
- **premium days** – public holidays and company peak days (Black Friday, stock count) with their own multiplier;
- **weekly overtime** – hours above 40 in an ISO week, paid in the period the week ends in, even when the week started in the previous month;
- **unpaid breaks**;
- **progressive deductions** defined as bands in a table;
- **roster rules** – no overlapping shifts, at least 11 h rest between shifts, maximum shift length, no shifts outside employment dates or in a closed period.

All rates and thresholds live in tables (`sr_pay_rule`, `sr_premium_day`, `sr_deduction_band`), so changing the night uplift or adding a holiday is an `UPDATE`/`INSERT`, not a code change.

> The deduction bands shipped in `02_reference_data.sql` are illustrative numbers for the demo. They are not any country's actual tax rules.

## How pay is calculated

For each worker and closed period (a shift belongs to the period it **starts** in):

| Line | Formula |
|------|---------|
| `BASE` | paid hours × hourly rate (paid hours = shift length − break) |
| `NIGHT` | night hours × rate × `NIGHT_UPLIFT` (0.40) |
| `PREMIUM_DAY` | hours on a premium day × rate × (multiplier − 1) |
| `OVERTIME` | hours above `WEEK_OT_HOURS` (40) per ISO week × rate × `OT_UPLIFT` (0.50) |
| `INCOME_TAX`, `PENSION`, `HEALTH` | progressive bands on gross, stored as negative lines |

Uplifts stack: a night hour on a holiday gets both. Breaks are treated as spread evenly over the shift, so night and premium-day hours are scaled by the paid share of the shift. The sum of all lines of a payslip equals its net pay; report 8 checks that.

Worked example (also a unit test): six night shifts 22:00–06:00 from Monday to Saturday plus one 8 h day shift earlier in the month, rate 4.80, one holiday on Wednesday:

```
base       56 h × 4.80          = 268.80
night      48 h × 4.80 × 0.40   =  92.16
holiday     8 h × 4.80 × 1.00   =  38.40   (6 h of Tue→Wed night + 2 h of Wed→Thu night)
overtime    8 h × 4.80 × 0.50   =  19.20   (48 h in that week)
gross                           = 418.56
pension 4% 16.74, health 1.5% 6.28, income tax 0  → net 395.54
```

## Data model

```
sr_site ─┐                 sr_pay_rule        (named numeric settings)
sr_pay_grade ─┤            sr_premium_day     (date, label, multiplier)
              └─ sr_worker sr_deduction_band  (code, lower, upper, rate %)
                    │
                 sr_shift  (starts_at, ends_at, break_min, shift_kind, attendance)
                    │
sr_pay_period ── sr_payslip ── sr_payslip_line (BASE / NIGHT / PREMIUM_DAY / OVERTIME / deductions)
```

## Packages

`sr_roster`
- `add_shift(worker, starts_at, ends_at, break_min, kind) RETURN shift_id` – validates and inserts. Locks the worker row so two sessions can't book overlapping shifts at the same time. Raises `e_not_employed` (-20010), `e_bad_length` (-20011), `e_shift_conflict` (-20012), `e_period_locked` (-20013).
- `set_attendance(shift_id, 'WORKED' | 'NO_SHOW' | 'CANCELLED')`

`sr_pay`
- `night_minutes(from, to)` – overlap with the night window, any number of midnights.
- `deduction(code, gross)` – progressive bands.
- `close_period(period_id)` – builds payslips, marks the period `CLOSED`.
- `reopen_period(period_id)` – deletes the period's payslips and opens it again.

Neither package commits; the caller owns the transaction.

## Demo data

`04_generate_roster.sql` creates 42 workers at three sites (two distribution centres, one 24h store) and a Q4 2026 roster: day, evening, night and rotating patterns, two days off a week (sometimes one), random extra shifts, no-shows, two leavers and three joiners. It is written in PL/SQL with a fixed `DBMS_RANDOM.SEED`, and every shift goes through `sr_roster.add_shift`. 70 planned shifts get rejected by the overlap/rest rule: rota changeovers from nights to days, extra shifts planned too soon after a night, and peak-day call-ins for people who were already on shift.

The generated data is also exported to `data/workers.csv`, `data/shifts.csv` and `data/payslips.csv`.

## Running

Tested on **Oracle Database 11g Express Edition 11.2.0.2**. Required privileges: `CREATE TABLE`, `CREATE SEQUENCE`, `CREATE PROCEDURE`.

```bash
sqlplus your_user/your_password@//localhost:1521/XE @run_all.sql
sqlplus your_user/your_password@//localhost:1521/XE @tests/test_pay_engine.sql
```

In SQL Developer open `run_all.sql` and press F5, then do the same with `tests/test_pay_engine.sql`. Turn on DBMS Output to see the test log.

The test script creates a March 2030 period with two test workers, checks 24 cases (night windows, bands, every roster rule, the worked example above, close/reopen behaviour) and rolls everything back at the end.

Reports are in `sql/06_reports.sql`: cost by site and component, premium share, weeks above 48 h, no-show rates, rest-time audit, effective hourly pay by grade, top night workers, payslip reconciliation. Output from the test run: [docs/sample_output.md](docs/sample_output.md).

Start again with `@sql/00_drop_all.sql` followed by `@run_all.sql`.

## Files

```
run_all.sql
sql/00_drop_all.sql            clean-up
sql/01_schema.sql              tables, constraints, sequences
sql/02_reference_data.sql      sites, grades, rules, premium days, bands, periods
sql/03_packages.sql            sr_roster, sr_pay
sql/03b_check_compiled.sql     stops the build if a package is INVALID
sql/04_generate_roster.sql     synthetic workers and roster
sql/05_close_periods.sql       closes Oct–Dec 2026
sql/06_reports.sql
tests/test_pay_engine.sql
data/*.csv
docs/sample_output.md
```

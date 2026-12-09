# Sample output

From Oracle Database 11g XE 11.2.0.2 after `run_all.sql` (42 workers, Q4 2026 roster, all three periods closed).

Build log:

```text
workers: 42, shifts created: 2709, rejected by roster rules: 70
```

## 1. Payroll cost per site and month

```text
 PERIOD_ID SITE_C WORKERS_PAID   BASE_AZN  NIGHT_AZN PREMIUM_DAY_AZN OVERTIME_AZN  GROSS_AZN
---------- ------ ------------ ---------- ---------- --------------- ------------ ----------
    202610 DC-ABS           19    18771.4    2224.83                        220.1   21216.33
    202610 DC-GNC           10     9482.4    1239.32                        115.6   10837.32
    202610 ST-24N           11    10435.2    1271.59                         50.4   11757.19
    202611 DC-ABS           20    18272.8    2021.17         1882.04        358.5   22534.51
    202611 DC-GNC           10     9458.4    1038.71          988.13        159.2   11644.44
    202611 ST-24N           11     9932.4    1181.34          943.01        183.9   12240.65
    202612 DC-ABS           19    19799.8    2386.41          964.39        372.6    23523.2
    202612 DC-GNC           10    10514.8    1328.52          467.01        265.1   12575.43
    202612 ST-24N           11      10564    1338.48          580.34           88   12570.82
```

## 2. Premium share of gross by site

```text
SITE_C  GROSS_AZN PREMIUM_AZN PREMIUM_SHARE_PCT
------ ---------- ----------- -----------------
DC-GNC   35057.19     5601.59                16
DC-ABS   67274.04    10430.04              15.5
ST-24N   36568.66     5637.06              15.4
```

## 3. Weeks over 48 paid hours

```text
 WORKER_ID FULL_NAME              SITE_C WEEK_MONDA     SHIFTS PAID_HOURS
---------- ---------------------- ------ ---------- ---------- ----------
      7007 Anar Mammadov          DC-ABS 2026-11-23          7         53
      7024 Sabina Rzayeva         DC-GNC 2026-12-21          7         53
      7023 Elvin Huseynov         DC-GNC 2026-12-21          7         53
```

## 4. No-show rate by site and shift type

```text
SITE_C SHIFT_KI    PLANNED   NO_SHOWS NO_SHOW_PCT
------ -------- ---------- ---------- -----------
DC-ABS DAY             557         15        2.69
DC-ABS EVENING         361          9        2.49
DC-ABS EXTRA            27          0           0
DC-ABS NIGHT           354          4        1.13
DC-GNC DAY             313          5         1.6
DC-GNC EVENING         171          1         .58
DC-GNC EXTRA            10          1          10
DC-GNC NIGHT           179          3        1.68
ST-24N DAY             238          6        2.52
ST-24N EVENING         266          2         .75
ST-24N EXTRA             4          0           0
ST-24N NIGHT           208          6        2.88
```

## 5. Rest-time audit

No rows: every shift in the table respects the 11-hour rest rule.

## 6. Effective hourly pay by grade

```text
GRADE_  BASE_RATE   PAYSLIPS GROSS_PER_HOUR NET_PER_HOUR LOWEST_NET_PER_HOUR HIGHEST_NET_PER_HOUR
------ ---------- ---------- -------------- ------------ ------------------- --------------------
G1            4.8         73           5.52         5.14                4.52                 6.68
G2            6.2         36           7.07          6.5                5.74                 8.22
G3            8.5         12          11.95        10.74               10.42                11.31
```

## 7. Top night-shift workers

```text
 WORKER_ID FULL_NAME              SITE_C NIGHT_HOURS NIGHT_PREMIUM_AZN        RNK
---------- ---------------------- ------ ----------- ----------------- ----------
      7035 Nijat Abbasov          ST-24N      497.79            955.74          1
      7025 Kamran Valiyev         DC-GNC      490.66           1216.85          2
      7015 Leyla Valiyeva         DC-ABS      476.44            914.77          3
      7010 Emin Mammadov          DC-ABS      469.33           1595.73          4
      7020 Tural Karimov          DC-ABS      469.33           1595.73          4
      7005 Farid Aliyev           DC-ABS      462.22            887.47          6
      7040 Orxan Babayev          ST-24N      462.22           1571.56          6
      7030 Leyla Abbasova         DC-GNC      455.11           1547.38          8
      7007 Anar Mammadov          DC-ABS      196.66             487.7          9
      7022 Vugar Guliyev          DC-GNC       181.5            450.09         10
```

## 8. Payslip reconciliation

No rows: for every payslip, positive lines = gross and all lines = net.

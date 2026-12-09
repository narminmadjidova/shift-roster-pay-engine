-- Shift Roster Pay Engine: schema (Oracle 11g XE compatible)

CREATE TABLE sr_site (
    site_code   VARCHAR2(6)  CONSTRAINT sr_site_pk PRIMARY KEY,
    site_title  VARCHAR2(60) NOT NULL,
    city        VARCHAR2(30) NOT NULL
);

CREATE TABLE sr_pay_grade (
    grade_code  VARCHAR2(6)  CONSTRAINT sr_pay_grade_pk PRIMARY KEY,
    grade_title VARCHAR2(40) NOT NULL,
    hourly_azn  NUMBER(6,2)  NOT NULL CONSTRAINT sr_pay_grade_rate_ck CHECK (hourly_azn > 0)
);

CREATE TABLE sr_worker (
    worker_id   NUMBER(6)    CONSTRAINT sr_worker_pk PRIMARY KEY,
    full_name   VARCHAR2(80) NOT NULL,
    site_code   VARCHAR2(6)  NOT NULL CONSTRAINT sr_worker_site_fk REFERENCES sr_site (site_code),
    grade_code  VARCHAR2(6)  NOT NULL CONSTRAINT sr_worker_grade_fk REFERENCES sr_pay_grade (grade_code),
    hired_on    DATE         NOT NULL,
    left_on     DATE,
    CONSTRAINT sr_worker_dates_ck CHECK (left_on IS NULL OR left_on >= hired_on)
);

-- Rows are written through sr_roster.add_shift, which checks overlaps and rest time.
CREATE TABLE sr_shift (
    shift_id     NUMBER(10)   CONSTRAINT sr_shift_pk PRIMARY KEY,
    worker_id    NUMBER(6)    NOT NULL CONSTRAINT sr_shift_worker_fk REFERENCES sr_worker (worker_id),
    starts_at    DATE         NOT NULL,
    ends_at      DATE         NOT NULL,
    break_min    NUMBER(3)    DEFAULT 0 NOT NULL CONSTRAINT sr_shift_break_ck CHECK (break_min BETWEEN 0 AND 120),
    shift_kind   VARCHAR2(8)  NOT NULL CONSTRAINT sr_shift_kind_ck CHECK (shift_kind IN ('DAY', 'EVENING', 'NIGHT', 'EXTRA')),
    attendance   VARCHAR2(10) DEFAULT 'WORKED' NOT NULL CONSTRAINT sr_shift_att_ck CHECK (attendance IN ('WORKED', 'NO_SHOW', 'CANCELLED')),
    CONSTRAINT sr_shift_span_ck CHECK (ends_at > starts_at)
);
CREATE INDEX sr_shift_worker_ix ON sr_shift (worker_id, starts_at);
CREATE SEQUENCE sr_shift_seq START WITH 1 CACHE 50;

-- Days paid with a multiplier: public holidays, but also company events
CREATE TABLE sr_premium_day (
    premium_on  DATE         CONSTRAINT sr_premium_day_pk PRIMARY KEY,
    label       VARCHAR2(60) NOT NULL,
    multiplier  NUMBER(3,2)  NOT NULL CONSTRAINT sr_premium_day_mult_ck CHECK (multiplier > 1),
    CONSTRAINT sr_premium_day_trunc_ck CHECK (premium_on = TRUNC(premium_on))
);

-- Numeric knobs of the pay calculation. Changing a rule = updating a row.
CREATE TABLE sr_pay_rule (
    rule_code   VARCHAR2(24) CONSTRAINT sr_pay_rule_pk PRIMARY KEY,
    num_value   NUMBER       NOT NULL,
    note        VARCHAR2(200)
);

-- Progressive bands per deduction type. upper_azn NULL = no upper limit.
CREATE TABLE sr_deduction_band (
    band_id         NUMBER(4)    CONSTRAINT sr_deduction_band_pk PRIMARY KEY,
    deduction_code  VARCHAR2(12) NOT NULL,
    lower_azn       NUMBER(9,2)  NOT NULL,
    upper_azn       NUMBER(9,2),
    rate_pct        NUMBER(5,2)  NOT NULL CONSTRAINT sr_band_rate_ck CHECK (rate_pct BETWEEN 0 AND 100),
    CONSTRAINT sr_band_range_ck CHECK (upper_azn IS NULL OR upper_azn > lower_azn)
);

CREATE TABLE sr_pay_period (
    period_id     NUMBER(6)   CONSTRAINT sr_pay_period_pk PRIMARY KEY,
    starts_on     DATE        NOT NULL,
    ends_on       DATE        NOT NULL,
    period_state  VARCHAR2(6) DEFAULT 'OPEN' NOT NULL CONSTRAINT sr_period_state_ck CHECK (period_state IN ('OPEN', 'CLOSED')),
    closed_at     DATE,
    CONSTRAINT sr_period_span_ck CHECK (ends_on >= starts_on)
);

CREATE TABLE sr_payslip (
    payslip_id      NUMBER(10)   CONSTRAINT sr_payslip_pk PRIMARY KEY,
    period_id       NUMBER(6)    NOT NULL CONSTRAINT sr_payslip_period_fk REFERENCES sr_pay_period (period_id),
    worker_id       NUMBER(6)    NOT NULL CONSTRAINT sr_payslip_worker_fk REFERENCES sr_worker (worker_id),
    paid_hours      NUMBER(7,2)  NOT NULL,
    gross_azn       NUMBER(10,2) NOT NULL,
    deductions_azn  NUMBER(10,2) NOT NULL,
    net_azn         NUMBER(10,2) NOT NULL,
    CONSTRAINT sr_payslip_uk UNIQUE (period_id, worker_id)
);
CREATE SEQUENCE sr_payslip_seq START WITH 1 CACHE 20;

CREATE TABLE sr_payslip_line (
    payslip_id  NUMBER(10)   NOT NULL CONSTRAINT sr_line_payslip_fk REFERENCES sr_payslip (payslip_id) ON DELETE CASCADE,
    line_code   VARCHAR2(12) NOT NULL,
    qty_hours   NUMBER(7,2),
    line_azn  NUMBER(10,2) NOT NULL,
    CONSTRAINT sr_payslip_line_pk PRIMARY KEY (payslip_id, line_code)
);

-- =============================================================================
-- Лабораторна робота № 5 з дисципліни МРІКС (НУХТ, група УІ-1-2М)
-- Автор базової архітектури: Власов А. О. (роль: Архітектор даних)
-- СУБД: PostgreSQL 16 (ANSI SQL-сумісний DDL)
-- Схема сховища даних: «сніжинка» (Snowflake) з двома таблицями фактів
-- Предметна область: Управління та аналіз особистих фінансів користувача
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS dw;
SET search_path TO dw;

-- 1. Консольна таблиця тарифних планів користувачів (Outrigger для dim_user)
CREATE TABLE dw.dim_subscription_plan (
    plan_key          INTEGER        PRIMARY KEY,
    plan_code         VARCHAR(16)    NOT NULL UNIQUE,
    plan_name         VARCHAR(60)    NOT NULL,
    monthly_fee_uah   NUMERIC(10,2)  NOT NULL CHECK (monthly_fee_uah >= 0),
    forecast_enabled  BOOLEAN        NOT NULL DEFAULT FALSE
);
COMMENT ON TABLE dw.dim_subscription_plan IS 'Консольна таблиця тарифних планів підписки (Free / Premium)';

-- 2. Вимір користувачів системи
CREATE TABLE dw.dim_user (
    user_key          INTEGER        PRIMARY KEY,
    user_src_id       VARCHAR(20)    NOT NULL UNIQUE,
    full_name         VARCHAR(80)    NOT NULL,
    home_currency     CHAR(3)        NOT NULL DEFAULT 'UAH',
    plan_key          INTEGER        NOT NULL REFERENCES dw.dim_subscription_plan(plan_key) ON DELETE RESTRICT,
    registered_date   DATE           NOT NULL
);
COMMENT ON TABLE dw.dim_user IS 'Конформований вимір користувачів системи';

-- 3. Консольна таблиця типів рахунків (Outrigger для dim_account)
CREATE TABLE dw.dim_account_type (
    account_type_key  INTEGER        PRIMARY KEY,
    type_code         VARCHAR(16)    NOT NULL UNIQUE,
    type_name         VARCHAR(50)    NOT NULL,
    is_liquid         BOOLEAN        NOT NULL DEFAULT TRUE
);
COMMENT ON TABLE dw.dim_account_type IS 'Консольна таблиця типів рахунків (картка, готівка, накопичувальний)';

-- 4. Вимір фінансових рахунків
CREATE TABLE dw.dim_account (
    account_key       INTEGER        PRIMARY KEY,
    account_src_id    VARCHAR(20)    NOT NULL UNIQUE,
    account_name      VARCHAR(60)    NOT NULL,
    provider_name     VARCHAR(50)    NOT NULL,
    account_type_key  INTEGER        NOT NULL REFERENCES dw.dim_account_type(account_type_key) ON DELETE RESTRICT,
    is_bank_synced    BOOLEAN        NOT NULL DEFAULT FALSE
);
COMMENT ON TABLE dw.dim_account IS 'Конформований вимір рахунків та платіжних провайдерів';

-- 5. Консольна таблиця груп категорій (Outrigger для dim_category)
CREATE TABLE dw.dim_category_group (
    cat_group_key     INTEGER        PRIMARY KEY,
    group_code        VARCHAR(20)    NOT NULL UNIQUE,
    group_name        VARCHAR(60)    NOT NULL,
    group_kind        VARCHAR(8)     NOT NULL CHECK (group_kind IN ('INCOME', 'EXPENSE'))
);
COMMENT ON TABLE dw.dim_category_group IS 'Консольна таблиця верхнього рівня ієрархії категорій';

-- 6. Вимір категорій доходів і витрат
CREATE TABLE dw.dim_category (
    category_key      INTEGER        PRIMARY KEY,
    category_src_id   VARCHAR(20)    NOT NULL UNIQUE,
    category_name     VARCHAR(60)    NOT NULL,
    cat_group_key     INTEGER        NOT NULL REFERENCES dw.dim_category_group(cat_group_key) ON DELETE RESTRICT,
    is_essential      BOOLEAN        NOT NULL DEFAULT FALSE
);
COMMENT ON TABLE dw.dim_category IS 'Конформований вимір категорій транзакцій';

-- 7. Конформований вимір часу (Calendar Dimension)
CREATE TABLE dw.dim_date (
    date_key          INTEGER        PRIMARY KEY,
    full_date         DATE           NOT NULL UNIQUE,
    year_num          SMALLINT       NOT NULL,
    quarter_num       SMALLINT       NOT NULL CHECK (quarter_num BETWEEN 1 AND 4),
    month_num         SMALLINT       NOT NULL CHECK (month_num BETWEEN 1 AND 12),
    month_name_uk     VARCHAR(16)    NOT NULL,
    year_month        CHAR(7)        NOT NULL,
    day_of_week       SMALLINT       NOT NULL CHECK (day_of_week BETWEEN 1 AND 7),
    is_weekend        BOOLEAN        NOT NULL DEFAULT FALSE
);
COMMENT ON TABLE dw.dim_date IS 'Конформований вимір дати для OLAP-згортання (рік → квартал → місяць → день)';

-- 8. Вимір каналу введення операцій (зв'язок з A1 ЛР №1 та ABC ЛР №2)
CREATE TABLE dw.dim_channel (
    channel_key       INTEGER        PRIMARY KEY,
    channel_code      VARCHAR(16)    NOT NULL UNIQUE,
    channel_name      VARCHAR(60)    NOT NULL,
    avg_manual_sec    INTEGER        NOT NULL CHECK (avg_manual_sec >= 0)
);
COMMENT ON TABLE dw.dim_channel IS 'Вимір каналів надходження транзакцій (ручне, API, автоплатіж)';

-- 9. Вимір валют
CREATE TABLE dw.dim_currency (
    currency_key      INTEGER        PRIMARY KEY,
    iso_code          CHAR(3)        NOT NULL UNIQUE,
    currency_name     VARCHAR(40)    NOT NULL,
    symbol            VARCHAR(4)     NOT NULL
);
COMMENT ON TABLE dw.dim_currency IS 'Вимір валют транзакцій (UAH, USD, EUR)';

-- 10. Вимір контрагентів (торгових точок / роботодавців)
CREATE TABLE dw.dim_merchant (
    merchant_key      INTEGER        PRIMARY KEY,
    merchant_name     VARCHAR(80)    NOT NULL UNIQUE,
    merchant_sector   VARCHAR(40)    NOT NULL,
    city              VARCHAR(40)    NOT NULL
);
COMMENT ON TABLE dw.dim_merchant IS 'Вимір контрагентів та торгових точок';

-- 11. Основна таблиця фактів: фінансові транзакції (гранулярність: 1 операція)
CREATE TABLE dw.fact_transactions (
    tx_fact_key        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    tx_src_id          VARCHAR(24)    NOT NULL UNIQUE,
    date_key           INTEGER        NOT NULL REFERENCES dw.dim_date(date_key) ON DELETE RESTRICT,
    user_key           INTEGER        NOT NULL REFERENCES dw.dim_user(user_key) ON DELETE RESTRICT,
    account_key        INTEGER        NOT NULL REFERENCES dw.dim_account(account_key) ON DELETE RESTRICT,
    category_key       INTEGER        NOT NULL REFERENCES dw.dim_category(category_key) ON DELETE RESTRICT,
    channel_key        INTEGER        NOT NULL REFERENCES dw.dim_channel(channel_key) ON DELETE RESTRICT,
    currency_key       INTEGER        NOT NULL REFERENCES dw.dim_currency(currency_key) ON DELETE RESTRICT,
    merchant_key       INTEGER        NOT NULL REFERENCES dw.dim_merchant(merchant_key) ON DELETE RESTRICT,
    tx_direction       VARCHAR(8)     NOT NULL CHECK (tx_direction IN ('INCOME', 'EXPENSE')),
    is_recurring       BOOLEAN        NOT NULL DEFAULT FALSE,
    amount_orig        NUMERIC(14,2)  NOT NULL CHECK (amount_orig > 0),
    fx_rate_to_uah     NUMERIC(12,6)  NOT NULL CHECK (fx_rate_to_uah > 0),
    amount_uah         NUMERIC(14,2)  NOT NULL CHECK (amount_uah > 0),
    signed_amount_uah  NUMERIC(14,2)  NOT NULL,
    commission_uah     NUMERIC(10,2)  NOT NULL DEFAULT 0 CHECK (commission_uah >= 0),
    duration_min       NUMERIC(6,2)   NOT NULL DEFAULT 0 CHECK (duration_min >= 0),
    tx_count           SMALLINT       NOT NULL DEFAULT 1 CHECK (tx_count = 1)
);
COMMENT ON TABLE dw.fact_transactions IS 'Таблиця фактів фінансових операцій (гранулярність: 1 транзакція, лише CONFIRMED)';

-- 12. Таблиця фактів періодичного зрізу: виконання бюджету по місяцях
CREATE TABLE dw.fact_budget_monthly (
    budget_fact_key          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    month_end_date_key       INTEGER        NOT NULL REFERENCES dw.dim_date(date_key) ON DELETE RESTRICT,
    user_key                 INTEGER        NOT NULL REFERENCES dw.dim_user(user_key) ON DELETE RESTRICT,
    category_key             INTEGER        NOT NULL REFERENCES dw.dim_category(category_key) ON DELETE RESTRICT,
    account_key              INTEGER        NOT NULL REFERENCES dw.dim_account(account_key) ON DELETE RESTRICT,
    budget_limit_uah         NUMERIC(14,2)  NOT NULL CHECK (budget_limit_uah > 0),
    spent_uah                NUMERIC(14,2)  NOT NULL DEFAULT 0 CHECK (spent_uah >= 0),
    variance_uah             NUMERIC(14,2)  NOT NULL,
    budget_utilization_pct   NUMERIC(7,2)   NOT NULL CHECK (budget_utilization_pct >= 0),
    account_balance_eom_uah  NUMERIC(14,2)  NOT NULL,
    CONSTRAINT uq_budget_month_user_cat UNIQUE (month_end_date_key, user_key, category_key)
);
COMMENT ON TABLE dw.fact_budget_monthly IS 'Періодичний зріз виконання бюджету та залишку рахунку на кінець місяця';

-- Індекси для прискорення JOIN-операцій та аналітичної фільтрації (OLAP)
CREATE INDEX idx_ft_date_key     ON dw.fact_transactions (date_key);
CREATE INDEX idx_ft_user_date    ON dw.fact_transactions (user_key, date_key);
CREATE INDEX idx_ft_category_key ON dw.fact_transactions (category_key);
CREATE INDEX idx_ft_account_key  ON dw.fact_transactions (account_key);
CREATE INDEX idx_ft_channel_key  ON dw.fact_transactions (channel_key);
CREATE INDEX idx_ft_merchant_key ON dw.fact_transactions (merchant_key);
CREATE INDEX idx_ft_direction    ON dw.fact_transactions (tx_direction);
CREATE INDEX idx_fb_month_user   ON dw.fact_budget_monthly (month_end_date_key, user_key);
CREATE INDEX idx_fb_category_key ON dw.fact_budget_monthly (category_key);
CREATE INDEX idx_cat_group_fk    ON dw.dim_category (cat_group_key);
CREATE INDEX idx_acc_type_fk     ON dw.dim_account (account_type_key);
CREATE INDEX idx_user_plan_fk    ON dw.dim_user (plan_key);

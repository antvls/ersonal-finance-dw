-- =============================================================================
-- Лабораторна робота № 5 з дисципліни МРІКС (НУХТ, група УІ-1-2М)
-- Аналітичні OLAP-запити Q1–Q5 до схеми dw
-- =============================================================================

-- Q1 (AZ-01): Структура витрат за групами та категоріями (IV кв. 2026 р.)
SELECT cg.group_name,
       c.category_name,
       COUNT(f.tx_fact_key) AS tx_cnt,
       ROUND(SUM(f.amount_uah), 2) AS total_uah,
       ROUND(100.0 * SUM(f.amount_uah) / NULLIF(SUM(SUM(f.amount_uah)) OVER (), 0), 2) AS share_pct
FROM dw.fact_transactions f
JOIN dw.dim_date d            ON d.date_key = f.date_key
JOIN dw.dim_category c        ON c.category_key = f.category_key
JOIN dw.dim_category_group cg ON cg.cat_group_key = c.cat_group_key
WHERE d.year_num = 2026
  AND d.quarter_num = 4
  AND f.tx_direction = 'EXPENSE'
GROUP BY cg.group_name, c.category_name
ORDER BY total_uah DESC;

-- Q2 (AZ-02): План-факт контроль бюджетних лімітів (грудень 2026 р.)
SELECT c.category_name,
       b.budget_limit_uah,
       b.spent_uah,
       b.variance_uah,
       b.budget_utilization_pct,
       CASE
           WHEN b.budget_utilization_pct > 100 THEN 'ПЕРЕВИЩЕНО'
           WHEN b.budget_utilization_pct >= 85 THEN 'УВАГА (≥85%)'
           ELSE 'НОРМА'
       END AS budget_status
FROM dw.fact_budget_monthly b
JOIN dw.dim_date d     ON d.date_key = b.month_end_date_key
JOIN dw.dim_category c ON c.category_key = b.category_key
WHERE d.year_month = '2026-12'
  AND b.user_key = 1
ORDER BY b.budget_utilization_pct DESC;

-- Q3 (AZ-03): Помісячна динаміка доходів, витрат, чистого потоку та MoM
WITH monthly AS (
    SELECT d.year_month,
           SUM(f.amount_uah) FILTER (WHERE f.tx_direction = 'INCOME')  AS income_uah,
           SUM(f.amount_uah) FILTER (WHERE f.tx_direction = 'EXPENSE') AS expense_uah,
           SUM(f.signed_amount_uah)                                    AS net_cash_flow_uah
    FROM dw.fact_transactions f
    JOIN dw.dim_date d ON d.date_key = f.date_key
    GROUP BY d.year_month
)
SELECT year_month,
       COALESCE(income_uah, 0)  AS income_uah,
       COALESCE(expense_uah, 0) AS expense_uah,
       net_cash_flow_uah,
       SUM(net_cash_flow_uah) OVER (ORDER BY year_month) AS cumulative_balance_uah,
       ROUND(100.0 * (expense_uah - LAG(expense_uah) OVER (ORDER BY year_month))
             / NULLIF(LAG(expense_uah) OVER (ORDER BY year_month), 0), 2) AS expense_mom_pct
FROM monthly
ORDER BY year_month;

-- Q4 (AZ-04): Ефективність каналів введення даних (ABC-показники з ЛР № 2)
SELECT ch.channel_name,
       COUNT(f.tx_fact_key) AS tx_cnt,
       ROUND(SUM(f.amount_uah), 2) AS turnover_uah,
       ROUND(SUM(f.commission_uah), 2) AS total_comm_uah,
       ROUND(SUM(f.duration_min), 2) AS total_duration_min,
       ROUND(SUM(f.commission_uah)::NUMERIC / NULLIF(COUNT(f.tx_fact_key), 0), 2) AS avg_comm_per_tx,
       ROUND(SUM(f.duration_min)::NUMERIC   / NULLIF(COUNT(f.tx_fact_key), 0), 2) AS avg_min_per_tx
FROM dw.fact_transactions f
JOIN dw.dim_channel ch ON ch.channel_key = f.channel_key
GROUP BY ch.channel_name
ORDER BY tx_cnt DESC;

-- Q5a (AZ-05): ТОП-5 контрагентів за сумою витрат та середнім чеком
SELECT RANK() OVER (ORDER BY SUM(f.amount_uah) DESC) AS spend_rank,
       m.merchant_name,
       m.merchant_sector,
       COUNT(f.tx_fact_key) AS tx_cnt,
       ROUND(SUM(f.amount_uah), 2) AS total_spent_uah,
       ROUND(AVG(f.amount_uah), 2) AS avg_check_uah
FROM dw.fact_transactions f
JOIN dw.dim_merchant m ON m.merchant_key = f.merchant_key
WHERE f.tx_direction = 'EXPENSE'
GROUP BY m.merchant_name, m.merchant_sector
ORDER BY total_spent_uah DESC
LIMIT 5;

-- Q5b (AZ-06): Контроль напівадитивної міри EOM без подвійного підсумовування
SELECT DISTINCT d.year_month,
                a.account_name,
                b.account_balance_eom_uah
FROM dw.fact_budget_monthly b
JOIN dw.dim_date d    ON d.date_key = b.month_end_date_key
JOIN dw.dim_account a ON a.account_key = b.account_key
ORDER BY d.year_month;

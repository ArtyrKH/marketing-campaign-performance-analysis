SELECT *
FROM `mornhouse-test-environment.test_app_dataset.cost_table`
LIMIT 10;

-- Cost aggregation (cost_table)
SELECT
  CAST(date AS DATE) AS event_date,
  campaign_id,
  campaign,
  ROUND(SUM(cost), 2) AS total_cost
FROM `mornhouse-test-environment.test_app_dataset.cost_table`
WHERE campaign_id IS NOT NULL
GROUP BY
  event_date,
  campaign_id,
  campaign
ORDER BY
  event_date DESC,
  total_cost DESC
LIMIT 20;

-- Advertising Revenue Aggregation (ad_revenue_raw)
SELECT
  CAST(event_date AS DATE) AS event_date,
  campaign_id,
  ROUND(SUM(event_revenue_usd), 2) AS total_ad_revenue
FROM `mornhouse-test-environment.test_app_dataset.ad_revenue_raw`
WHERE campaign_id IS NOT NULL
GROUP BY
  event_date,
  campaign_id
ORDER BY
  event_date DESC,
  total_ad_revenue DESC
LIMIT 20;

-- In-app purchase revenue aggregation (in_app_events_report)
SELECT
  CAST(event_date AS DATE) AS event_date,
  campaign_id,
  ROUND(SUM(event_revenue_usd), 2) AS total_inapp_revenue
FROM `mornhouse-test-environment.test_app_dataset.in_app_events_report`
WHERE campaign_id IS NOT NULL
GROUP BY
  event_date,
  campaign_id
ORDER BY
  event_date DESC,
  total_inapp_revenue DESC
LIMIT 20;

-- Aggregation of installations (non_org_installs_report)
SELECT
  CAST(timestamp AS DATE) AS event_date,
  campaign_id,
  COUNT(analytics_installation_id) AS total_installs
FROM `mornhouse-test-environment.test_app_dataset.non_org_installs_report`
WHERE campaign_id IS NOT NULL
GROUP BY
  event_date,
  campaign_id
ORDER BY
  event_date DESC,
  total_installs DESC
LIMIT 20;

-- Database assembly
WITH 
-- 1. Collecting expenses
costs AS (
  SELECT
    CAST(date AS DATE) AS event_date,
    CAST(campaign_id AS STRING) AS campaign_id,
    MAX(campaign) AS campaign_name,
    SUM(cost) AS total_cost
  FROM `mornhouse-test-environment.test_app_dataset.cost_table`
  WHERE campaign_id IS NOT NULL
  GROUP BY 
    event_date, 
    campaign_id
),

-- 2. Collecting advertising revenue
ad_rev AS (
  SELECT
    CAST(event_date AS DATE) AS event_date,
    CAST(campaign_id AS STRING) AS campaign_id,
    MAX(campaign_name) AS campaign_name,
    SUM(event_revenue_usd) AS ad_revenue
  FROM `mornhouse-test-environment.test_app_dataset.ad_revenue_raw`
  WHERE campaign_id IS NOT NULL
  GROUP BY 
    event_date, 
    campaign_id
),

-- 3. Collecting revenue from in-app purchases
in_app_rev AS (
  SELECT
    CAST(event_date AS DATE) AS event_date,
    CAST(campaign_id AS STRING) AS campaign_id,
    MAX(campaign_name) AS campaign_name,
    SUM(event_revenue_usd) AS in_app_revenue
  FROM `mornhouse-test-environment.test_app_dataset.in_app_events_report`
  WHERE campaign_id IS NOT NULL
  GROUP BY 
    event_date, 
    campaign_id
),

-- 4. Assembling the installations
installs AS (
  SELECT
    CAST(timestamp AS DATE) AS event_date,
    CAST(campaign_id AS STRING) AS campaign_id,
    MAX(campaign_name) AS campaign_name,
    COUNT(*) AS total_installs -- Считаем каждую строку как отдельный факт установки
  FROM `mornhouse-test-environment.test_app_dataset.non_org_installs_report`
  WHERE campaign_id IS NOT NULL
  GROUP BY 
    event_date, 
    campaign_id
),

-- 5. Build a database of unique dates and campaigns
master_keys AS (
  SELECT event_date, campaign_id FROM costs
  UNION DISTINCT
  SELECT event_date, campaign_id FROM ad_rev
  UNION DISTINCT
  SELECT event_date, campaign_id FROM in_app_rev
  UNION DISTINCT
  SELECT event_date, campaign_id FROM installs
)

-- 6. Final assembly and metrics calculation
SELECT
  mk.event_date,
  mk.campaign_id,
  
  -- We search for the campaign name in all sources in turn
  COALESCE(c.campaign_name, a.campaign_name, ia.campaign_name, i.campaign_name) AS campaign_name,
  
  COALESCE(i.total_installs, 0) AS total_installs,
  ROUND(COALESCE(c.total_cost, 0), 2) AS total_cost,
  ROUND(COALESCE(a.ad_revenue, 0), 2) AS ad_revenue,
  ROUND(COALESCE(ia.in_app_revenue, 0), 2) AS in_app_revenue,
  
  -- Financial business metrics:
  ROUND((COALESCE(a.ad_revenue, 0) + COALESCE(ia.in_app_revenue, 0)), 2) AS total_revenue,
  ROUND(((COALESCE(a.ad_revenue, 0) + COALESCE(ia.in_app_revenue, 0)) - COALESCE(c.total_cost, 0)), 2) AS profit,
  
  -- Payback (ROAS):
  CASE 
    WHEN COALESCE(c.total_cost, 0) = 0 THEN NULL 
    ELSE ROUND(((COALESCE(a.ad_revenue, 0) + COALESCE(ia.in_app_revenue, 0)) / c.total_cost) * 100, 2) 
  END AS roas_percent

FROM master_keys mk
LEFT JOIN costs c 
  ON mk.event_date = c.event_date AND mk.campaign_id = c.campaign_id
LEFT JOIN ad_rev a 
  ON mk.event_date = a.event_date AND mk.campaign_id = a.campaign_id
LEFT JOIN in_app_rev ia 
  ON mk.event_date = ia.event_date AND mk.campaign_id = ia.campaign_id
LEFT JOIN installs i 
  ON mk.event_date = i.event_date AND mk.campaign_id = i.campaign_id
ORDER BY 
  mk.event_date DESC, 
  profit DESC;
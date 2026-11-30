/'/* =====================================================================
   DaAnalytics | Snowflake Dashboards demo: semantic view SV_SALES
   ---------------------------------------------------------------------
   Run after 01_setup_demo_data.sql.

   Why a semantic view next to V_SALES?
   - V_SALES is the physical contract for the dashboard tiles (chart actions
     need all tiles on the same table or view).
   - SV_SALES is the semantic contract: one definition of net revenue, margin %,
     AOV, return rate and YoY, reused by Cortex Code when it writes tile SQL,
     by CoWork follow-up questions, and by Cortex Analyst / agents.

   Design notes (patterns from Snowflake-Labs coco-skills, semantic-view-patterns):
   - Built on the star schema, not on V_SALES, so relationships and grain are explicit.
   - Time intelligence: FACT_SALES appears twice. "sales_ly" joins to the calendar
     on ORDER_DATE + 1 year, so its metrics return same-period-last-year values.
   - Dimensions that live on the fact table (CHANNEL, IS_RETURNED) only work with
     "sales" metrics, not with the *_ly / yoy_* metrics.
   - CUSTOMER is not linked to GEOGRAPHY on purpose: that would create a second
     path from sales to geography (multi-path error).
   - Semantic views run with owner's rights. Put row access policies on FACT_SALES
     (see 04_viewer_roles_optional.sql), not on V_SALES or a dimension table.

   Status: NOT YET RUN by Daan. Ask Cortex Code to review before running.
   ===================================================================== */

USE ROLE DASH_DEMO_ROLE;
USE WAREHOUSE DASH_DEMO_WH;
USE SCHEMA DASH_DEMO_DB.SALES;

-- Last-year copy of FACT_SALES with the shifted date as a physical column.
-- A semantic view cannot join on a computed FACT, so the shift lives here.
CREATE OR REPLACE VIEW DASH_DEMO_DB.SALES.V_FACT_SALES_LY
  COMMENT = 'FACT_SALES with ORDER_DATE_SHIFTED_LY = ORDER_DATE + 1 year, for same-period-last-year metrics in SV_SALES.'
AS
SELECT f.*, DATEADD(YEAR, 1, f.ORDER_DATE) AS ORDER_DATE_SHIFTED_LY
FROM DASH_DEMO_DB.SALES.FACT_SALES f;

CREATE OR REPLACE SEMANTIC VIEW DASH_DEMO_DB.SALES.SV_SALES

  TABLES (
    sales AS DASH_DEMO_DB.SALES.FACT_SALES
      PRIMARY KEY (SALES_LINE_ID)
      WITH SYNONYMS ('sales', 'order lines', 'transactions')
      COMMENT = 'Sales order lines, one row per product per order. Amounts in EUR.',
    sales_ly AS DASH_DEMO_DB.SALES.V_FACT_SALES_LY
      PRIMARY KEY (SALES_LINE_ID)
      COMMENT = 'Same table as sales, joined to the calendar on ORDER_DATE + 1 year: same period last year.',
    calendar AS DASH_DEMO_DB.SALES.DIM_DATE
      PRIMARY KEY (DATE_KEY)
      UNIQUE (DATE_DAY)
      COMMENT = 'Calendar 2024-01-01 to 2026-10-31.',
    geography AS DASH_DEMO_DB.SALES.DIM_GEOGRAPHY
      PRIMARY KEY (GEO_ID)
      COMMENT = 'Customer delivery geography: sales region > country > province > city.',
    product AS DASH_DEMO_DB.SALES.DIM_PRODUCT
      PRIMARY KEY (PRODUCT_ID)
      COMMENT = 'Products: category > subcategory > brand > product.',
    customer AS DASH_DEMO_DB.SALES.DIM_CUSTOMER
      PRIMARY KEY (CUSTOMER_ID)
      COMMENT = 'Customers with segment, loyalty tier and age band.',
    store AS DASH_DEMO_DB.SALES.DIM_STORE
      PRIMARY KEY (STORE_ID)
      COMMENT = 'Physical stores. STORE_ID 0 = webshop (Online and Marketplace).'
  )

  RELATIONSHIPS (
    sales_to_calendar     AS sales(DATE_KEY)        REFERENCES calendar(DATE_KEY),
    sales_to_geography    AS sales(GEO_ID)          REFERENCES geography,
    sales_to_product      AS sales(PRODUCT_ID)      REFERENCES product,
    sales_to_customer     AS sales(CUSTOMER_ID)     REFERENCES customer,
    sales_to_store        AS sales(STORE_ID)        REFERENCES store,
    -- last-year entity: joins on the shifted date (physical column in V_FACT_SALES_LY)
    sales_ly_to_calendar  AS sales_ly(ORDER_DATE_SHIFTED_LY) REFERENCES calendar(DATE_DAY),
    sales_ly_to_geography AS sales_ly(GEO_ID)       REFERENCES geography,
    sales_ly_to_product   AS sales_ly(PRODUCT_ID)   REFERENCES product,
    sales_ly_to_customer  AS sales_ly(CUSTOMER_ID)  REFERENCES customer,
    sales_ly_to_store     AS sales_ly(STORE_ID)     REFERENCES store
  )

  DIMENSIONS (
    -- time
    calendar.order_date AS DATE_DAY
      WITH SYNONYMS ('date', 'day', 'order day')
      COMMENT = 'Order date',
    calendar.year AS YEAR_NUM
      WITH SYNONYMS ('year', 'calendar year'),
    calendar.year_quarter AS YEAR_QUARTER
      WITH SYNONYMS ('quarter', 'qtr'),
    calendar.month AS MONTH_START
      WITH SYNONYMS ('month', 'period')
      COMMENT = 'First day of the month',
    calendar.year_month AS YEAR_MONTH
      WITH SYNONYMS ('year month'),
    calendar.month_name AS MONTH_NAME,
    calendar.iso_week AS ISO_WEEK
      WITH SYNONYMS ('week'),
    calendar.day_name AS DAY_NAME
      WITH SYNONYMS ('weekday', 'day of week'),
    calendar.is_weekend AS IS_WEEKEND,

    -- geography
    geography.sales_region AS SALES_REGION
      WITH SYNONYMS ('region', 'territory', 'market'),
    geography.country_code AS COUNTRY_CODE,
    geography.country AS COUNTRY_NAME
      WITH SYNONYMS ('country', 'nation'),
    geography.province AS PROVINCE
      WITH SYNONYMS ('state', 'province', 'county'),
    geography.city AS CITY
      WITH SYNONYMS ('city', 'town', 'place'),
    geography.city_latitude AS LATITUDE,
    geography.city_longitude AS LONGITUDE,
    geography.city_h3_res4 AS H3_RES4
      COMMENT = 'H3 cell (resolution 4) of the city centre',

    -- product
    product.category AS CATEGORY
      WITH SYNONYMS ('product category', 'department'),
    product.subcategory AS SUBCATEGORY
      WITH SYNONYMS ('product subcategory', 'product group'),
    product.brand AS BRAND,
    product.product_name AS PRODUCT_NAME
      WITH SYNONYMS ('product', 'item', 'article'),
    product.sku AS SKU,

    -- customer
    customer.segment AS SEGMENT
      WITH SYNONYMS ('customer segment', 'customer type'),
    customer.loyalty_tier AS LOYALTY_TIER
      WITH SYNONYMS ('loyalty', 'tier', 'membership'),
    customer.age_band AS AGE_BAND
      WITH SYNONYMS ('age', 'age group'),

    -- store
    store.store_name AS STORE_NAME
      WITH SYNONYMS ('store', 'shop', 'branch'),
    store.store_format AS STORE_FORMAT,

    -- on the fact itself (only usable with "sales" metrics)
    sales.channel AS CHANNEL
      WITH SYNONYMS ('sales channel', 'online or store')
      COMMENT = 'Store, Online or Marketplace',
    sales.is_returned AS IS_RETURNED
      WITH SYNONYMS ('returned', 'return flag')
  )

  METRICS (
    -- base metrics, current period
    sales.net_revenue AS SUM(NET_AMOUNT)
      WITH SYNONYMS ('revenue', 'sales', 'net sales', 'turnover', 'omzet')
      COMMENT = 'Net revenue in EUR = gross minus discount. Returns not deducted.',
    sales.gross_revenue AS SUM(GROSS_AMOUNT)
      WITH SYNONYMS ('gross sales', 'revenue before discount'),
    sales.discount_amount AS SUM(DISCOUNT_AMOUNT)
      WITH SYNONYMS ('discount', 'markdown'),
    sales.cost_of_goods AS SUM(COST_AMOUNT)
      WITH SYNONYMS ('cost', 'COGS'),
    sales.gross_margin AS SUM(MARGIN_AMOUNT)
      WITH SYNONYMS ('margin', 'profit', 'gross profit')
      COMMENT = 'Net revenue minus cost of goods. Can be negative under deep discounts.',
    sales.returned_amount AS SUM(RETURNED_AMOUNT)
      WITH SYNONYMS ('returns', 'returned revenue'),
    sales.units AS SUM(QUANTITY)
      WITH SYNONYMS ('quantity', 'units sold', 'items sold'),
    sales.orders AS COUNT(DISTINCT ORDER_ID)
      WITH SYNONYMS ('number of orders', 'order count', 'transactions'),
    sales.order_lines AS COUNT(SALES_LINE_ID)
      WITH SYNONYMS ('lines', 'order line count'),
    sales.active_customers AS COUNT(DISTINCT CUSTOMER_ID)
      WITH SYNONYMS ('customers', 'buying customers', 'number of customers'),

    -- base metrics, same period last year
    sales_ly.net_revenue_ly AS SUM(NET_AMOUNT)
      WITH SYNONYMS ('revenue last year', 'LY revenue', 'prior year revenue', 'same period last year')
      COMMENT = 'Net revenue for the same period one year earlier.',
    sales_ly.gross_margin_ly AS SUM(MARGIN_AMOUNT)
      WITH SYNONYMS ('margin last year', 'LY margin'),
    sales_ly.orders_ly AS COUNT(DISTINCT ORDER_ID)
      WITH SYNONYMS ('orders last year', 'LY orders'),

    -- derived metrics (no table prefix)
    gross_margin_pct AS DIV0(sales.gross_margin, sales.net_revenue) * 100
      WITH SYNONYMS ('margin %', 'margin percentage', 'gross margin percentage')
      COMMENT = 'Gross margin as % of net revenue.',
    avg_order_value AS DIV0(sales.net_revenue, sales.orders)
      WITH SYNONYMS ('AOV', 'average order value', 'average basket'),
    return_rate_pct AS DIV0(sales.returned_amount, sales.net_revenue) * 100
      WITH SYNONYMS ('return rate', 'returns %'),
    avg_discount_pct AS DIV0(sales.discount_amount, sales.gross_revenue) * 100
      WITH SYNONYMS ('discount %', 'discount rate', 'average discount'),
    net_revenue_after_returns AS sales.net_revenue - sales.returned_amount
      WITH SYNONYMS ('revenue after returns', 'net net revenue'),
    yoy_net_revenue_change AS sales.net_revenue - sales_ly.net_revenue_ly
      WITH SYNONYMS ('YoY change', 'revenue growth in euro'),
    yoy_net_revenue_pct AS DIV0(sales.net_revenue - sales_ly.net_revenue_ly, sales_ly.net_revenue_ly) * 100
      WITH SYNONYMS ('YoY %', 'YoY growth', 'revenue growth', 'year over year growth'),
    yoy_orders_pct AS DIV0(sales.orders - sales_ly.orders_ly, sales_ly.orders_ly) * 100
      WITH SYNONYMS ('order growth', 'YoY order growth'),
    gross_margin_pct_ly AS DIV0(sales_ly.gross_margin_ly, sales_ly.net_revenue_ly) * 100
      WITH SYNONYMS ('margin % last year')
  )

  COMMENT = 'DaAnalytics demo: sales of a fictional European retailer, 2024-01-01 to 2026-10-31, 7 regions, 16 countries, 79 cities. Amounts in EUR. Source for metric definitions used by Snowflake Dashboards, CoWork and Cortex Analyst.'

  AI_SQL_GENERATION 'All amounts are EUR. Data runs from 2024-01-01 to 2026-10-31; 2026 is a partial year, so compare 2026 with 2025 on the same months (or use the yoy_* metrics with a month or quarter dimension). Use net_revenue for revenue unless the user asks for gross revenue or revenue after returns. Percentages (*_pct) are already multiplied by 100; round them to 1 decimal and money to 0 decimals. The *_ly and yoy_* metrics only combine with calendar, geography, product, customer and store dimensions, not with channel or is_returned. Ignore rows where the calendar dimensions are NULL in *_ly results: those are last-year rows that shift past 2026-10-31. Geography is the customer delivery city, also for online orders.'

  AI_QUESTION_CATEGORIZATION 'Answer questions about sales, revenue, margin, discounts, returns, orders, products, customer segments, channels, stores and geography of this demo retailer. Decline questions about individual customers beyond their customer code, and questions about data outside 2024-01-01 to 2026-10-31.'

  AI_VERIFIED_QUERIES (
    revenue_margin_by_region AS (
      QUESTION 'What is net revenue and gross margin % by sales region?'
      SQL 'SELECT * FROM SEMANTIC_VIEW(DASH_DEMO_DB.SALES.SV_SALES METRICS sales.net_revenue, gross_margin_pct DIMENSIONS geography.sales_region) ORDER BY net_revenue DESC'
    ),
    yoy_by_region_per_year AS (
      QUESTION 'How did net revenue grow year over year per sales region?'
      SQL 'SELECT * FROM SEMANTIC_VIEW(DASH_DEMO_DB.SALES.SV_SALES METRICS sales.net_revenue, sales_ly.net_revenue_ly, yoy_net_revenue_pct DIMENSIONS calendar.year, geography.sales_region) WHERE year IS NOT NULL ORDER BY sales_region, year'
    ),
    monthly_revenue_trend AS (
      QUESTION 'Show the monthly net revenue trend'
      SQL 'SELECT * FROM SEMANTIC_VIEW(DASH_DEMO_DB.SALES.SV_SALES METRICS sales.net_revenue, sales.orders, avg_order_value DIMENSIONS calendar.month) ORDER BY month'
    )
  );

/* ---------------------------------------------------------------------
   Inspect
   --------------------------------------------------------------------- */
DESCRIBE SEMANTIC VIEW DASH_DEMO_DB.SALES.SV_SALES;
SHOW SEMANTIC DIMENSIONS IN DASH_DEMO_DB.SALES.SV_SALES FOR METRIC yoy_net_revenue_pct;

/* ---------------------------------------------------------------------
   Test queries
   --------------------------------------------------------------------- */

-- 1. Headline KPIs per year (must match query 2 in 02_validate.sql)
SELECT * FROM SEMANTIC_VIEW(
  DASH_DEMO_DB.SALES.SV_SALES
  DIMENSIONS calendar.year
  METRICS sales.net_revenue, sales.orders, gross_margin_pct, avg_order_value, return_rate_pct
)
ORDER BY year;

-- 2. YoY by region (Story 3: Nordics should top 2025)
SELECT * FROM SEMANTIC_VIEW(
  DASH_DEMO_DB.SALES.SV_SALES
  DIMENSIONS calendar.year, geography.sales_region
  METRICS sales.net_revenue, sales_ly.net_revenue_ly, yoy_net_revenue_pct
)
WHERE year = 2025
ORDER BY yoy_net_revenue_pct DESC;

-- 3. Drill path Germany > Electronics by month in 2026 (Story 2)
SELECT * FROM SEMANTIC_VIEW(
  DASH_DEMO_DB.SALES.SV_SALES
  DIMENSIONS calendar.year_month
  METRICS sales.net_revenue, yoy_net_revenue_pct
  WHERE geography.country = 'Germany' AND product.category = 'Electronics' AND calendar.year = 2026
)
ORDER BY year_month;

-- 4. Channel mix (fact-level dimension with current-period metrics)
SELECT * FROM SEMANTIC_VIEW(
  DASH_DEMO_DB.SALES.SV_SALES
  DIMENSIONS sales.channel
  METRICS sales.net_revenue, avg_order_value, return_rate_pct
)
ORDER BY net_revenue DESC;

-- 5. Standard SQL form (metrics wrapped in AGG): handy for dashboard tile SQL
SELECT sales_region, AGG(net_revenue) AS net_revenue, AGG(gross_margin_pct) AS gross_margin_pct
FROM DASH_DEMO_DB.SALES.SV_SALES
GROUP BY sales_region
ORDER BY net_revenue DESC;

-- 6. Reconciliation: semantic view vs V_SALES per region (DIFF must be 0)
WITH sv AS (
  SELECT * FROM SEMANTIC_VIEW(
    DASH_DEMO_DB.SALES.SV_SALES
    DIMENSIONS geography.sales_region
    METRICS sales.net_revenue
  )
),
v AS (
  SELECT SALES_REGION, SUM(NET_AMOUNT) AS NET_REVENUE
  FROM DASH_DEMO_DB.SALES.V_SALES
  GROUP BY 1
)
SELECT v.SALES_REGION, v.NET_REVENUE AS V_SALES_REVENUE, sv.net_revenue AS SV_REVENUE,
       ROUND(v.NET_REVENUE - sv.net_revenue, 2) AS DIFF
FROM v JOIN sv ON sv.sales_region = v.SALES_REGION
ORDER BY 1;

-- 7. YoY sanity check: net_revenue_ly for 2025 must equal net_revenue for 2024.
--    2026 is partial (calendar ends 2026-10-31), so net_revenue_ly for 2026 = Jan-Oct 2025 only,
--    not full-year 2025. Nov-Dec 2025 and all of 2026 shift past the calendar into the NULL-year row.
SELECT * FROM SEMANTIC_VIEW(
  DASH_DEMO_DB.SALES.SV_SALES
  DIMENSIONS calendar.year
  METRICS sales.net_revenue, sales_ly.net_revenue_ly
)
ORDER BY year;

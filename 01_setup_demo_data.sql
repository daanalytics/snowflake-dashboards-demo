/* =====================================================================
   DaAnalytics | Snowflake Dashboards demo: Sales star schema with geo
   ---------------------------------------------------------------------
   Creates DASH_DEMO_DB.SALES with:
     DIM_DATE        1,035 days   (2024-01-01 .. 2026-10-31)
     DIM_GEOGRAPHY   79 cities    Sales Region > Country > Province > City (+ lat/long, H3), 7 regions, 16 countries
     DIM_STORE       148 stores   per city, jittered lat/long, + 1 "Webshop" row (STORE_ID 0)
     DIM_PRODUCT     725 products Category > Subcategory > Brand > Product
     DIM_CUSTOMER    250,000      weighted over cities, home lat/long, H3 res 7
     FACT_SALES      ~8-9 million order lines (4M orders, 1-6 lines each)
     DIM_COUNTRY_SHAPE  empty country-outline table, filled by 05_country_shapes_optional.sql
     V_SALES         wide reporting view: ONE source for all dashboard tiles
                     (chart actions only work between tiles on the same table/view)

   Built-in "stories" so drill-down and cross-filtering have something to find:
     1. Seasonality: Nov/Dec peak, Black Friday + Cyber Monday spikes, ~12%/yr growth
     2. Germany > Electronics: stock-out in May-June 2026 (about half the volume gone)
     3. Nordics: launched late, 2024 volume ~45% lower, so strong 2025 YoY growth
     4. Spain: extra 10 pt discount from July 2026 -> margin squeeze
     5. Benelux: Black Friday 2025 at 30% instead of 20% -> Electronics margin negative
   All amounts are EUR (also for GB, CH, SE, DK, NO: kept simple on purpose).
   Brand names are invented. City coordinates are approximate (2 decimals).

   Status: NOT YET RUN by Daan. Tip (from the Snowflake quickstart): ask Cortex
   Code to review this script before running it. Runtime on MEDIUM: a few minutes.
   ===================================================================== */

-- Run 00_create_user.sql first: it creates DASH_DEMO_ROLE, DASH_DEMO_WH,
-- DASH_DEMO_DB and schema SALES. Run this as the demo user (or any user
-- with DASH_DEMO_ROLE).
USE ROLE DASH_DEMO_ROLE;
USE WAREHOUSE DASH_DEMO_WH;
CREATE SCHEMA IF NOT EXISTS DASH_DEMO_DB.SALES;
USE SCHEMA DASH_DEMO_DB.SALES;

/* ---------------------------------------------------------------------
   1. DIM_DATE
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE DIM_DATE AS
WITH d AS (
  SELECT DATEADD(DAY, ROW_NUMBER() OVER (ORDER BY SEQ4()) - 1, '2024-01-01'::DATE) AS DATE_DAY
  FROM TABLE(GENERATOR(ROWCOUNT => 1035))
)
SELECT
  TO_NUMBER(TO_CHAR(DATE_DAY, 'YYYYMMDD'))                        AS DATE_KEY,
  DATE_DAY,
  YEAR(DATE_DAY)                                                  AS YEAR_NUM,
  QUARTER(DATE_DAY)                                               AS QUARTER_NUM,
  YEAR(DATE_DAY)::VARCHAR || '-Q' || QUARTER(DATE_DAY)::VARCHAR   AS YEAR_QUARTER,
  MONTH(DATE_DAY)                                                 AS MONTH_NUM,
  TO_CHAR(DATE_DAY, 'YYYY-MM')                                    AS YEAR_MONTH,
  DATE_TRUNC('MONTH', DATE_DAY)                                   AS MONTH_START,
  MONTHNAME(DATE_DAY)                                             AS MONTH_NAME,
  WEEKISO(DATE_DAY)                                               AS ISO_WEEK,
  DAYOFWEEKISO(DATE_DAY)                                          AS DAY_OF_WEEK_ISO,
  DAYNAME(DATE_DAY)                                               AS DAY_NAME,
  DAYOFWEEKISO(DATE_DAY) IN (6, 7)                                AS IS_WEEKEND
FROM d
WHERE DATE_DAY <= '2026-10-31'::DATE;

/* ---------------------------------------------------------------------
   2. DIM_GEOGRAPHY  (DEMAND_WEIGHT is a demo weight, not real population)
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE DIM_GEOGRAPHY AS
SELECT
  ROW_NUMBER() OVER (ORDER BY SALES_REGION, COUNTRY_NAME, PROVINCE, CITY) AS GEO_ID,
  SALES_REGION, COUNTRY_CODE, COUNTRY_NAME, PROVINCE, CITY,
  LATITUDE::FLOAT                                        AS LATITUDE,
  LONGITUDE::FLOAT                                       AS LONGITUDE,
  DEMAND_WEIGHT,
  ST_MAKEPOINT(LONGITUDE::FLOAT, LATITUDE::FLOAT)        AS GEO_POINT,
  H3_LATLNG_TO_CELL_STRING(LATITUDE::FLOAT, LONGITUDE::FLOAT, 4) AS H3_RES4
FROM VALUES
  -- Benelux
  ('Benelux','NL','Netherlands','Noord-Holland','Amsterdam',52.37,4.90,9),
  ('Benelux','NL','Netherlands','Zuid-Holland','Rotterdam',51.92,4.48,7),
  ('Benelux','NL','Netherlands','Zuid-Holland','The Hague',52.08,4.30,6),
  ('Benelux','NL','Netherlands','Utrecht','Utrecht',52.09,5.12,5),
  ('Benelux','NL','Netherlands','Noord-Brabant','Eindhoven',51.44,5.47,4),
  ('Benelux','NL','Netherlands','Groningen','Groningen',53.22,6.57,3),
  ('Benelux','NL','Netherlands','Noord-Brabant','Tilburg',51.56,5.09,3),
  ('Benelux','NL','Netherlands','Noord-Brabant','Breda',51.59,4.78,2),
  ('Benelux','NL','Netherlands','Gelderland','Nijmegen',51.84,5.86,2),
  ('Benelux','NL','Netherlands','Gelderland','Arnhem',51.98,5.91,2),
  ('Benelux','NL','Netherlands','Overijssel','Zwolle',52.52,6.08,2),
  ('Benelux','NL','Netherlands','Overijssel','Enschede',52.22,6.89,2),
  ('Benelux','NL','Netherlands','Limburg','Maastricht',50.85,5.69,2),
  ('Benelux','NL','Netherlands','Noord-Holland','Haarlem',52.38,4.64,2),
  ('Benelux','NL','Netherlands','Flevoland','Almere',52.35,5.26,2),
  ('Benelux','NL','Netherlands','Friesland','Leeuwarden',53.20,5.80,1),
  ('Benelux','BE','Belgium','Brussels-Capital','Brussels',50.85,4.35,6),
  ('Benelux','BE','Belgium','Antwerp','Antwerp',51.22,4.40,5),
  ('Benelux','BE','Belgium','East Flanders','Ghent',51.05,3.72,3),
  ('Benelux','BE','Belgium','Liège','Liège',50.63,5.57,2),
  ('Benelux','BE','Belgium','West Flanders','Bruges',51.21,3.22,1),
  ('Benelux','BE','Belgium','Flemish Brabant','Leuven',50.88,4.70,1),
  ('Benelux','LU','Luxembourg','Luxembourg','Luxembourg',49.61,6.13,1),
  -- DACH
  ('DACH','DE','Germany','Berlin','Berlin',52.52,13.40,10),
  ('DACH','DE','Germany','Hamburg','Hamburg',53.55,9.99,6),
  ('DACH','DE','Germany','Bavaria','Munich',48.14,11.58,7),
  ('DACH','DE','Germany','North Rhine-Westphalia','Cologne',50.94,6.96,5),
  ('DACH','DE','Germany','Hesse','Frankfurt',50.11,8.68,5),
  ('DACH','DE','Germany','North Rhine-Westphalia','Düsseldorf',51.23,6.78,4),
  ('DACH','DE','Germany','Baden-Württemberg','Stuttgart',48.78,9.18,4),
  ('DACH','DE','Germany','Saxony','Leipzig',51.34,12.37,2),
  ('DACH','DE','Germany','Saxony','Dresden',51.05,13.74,2),
  ('DACH','DE','Germany','Bavaria','Nuremberg',49.45,11.08,2),
  ('DACH','AT','Austria','Vienna','Vienna',48.21,16.37,4),
  ('DACH','AT','Austria','Styria','Graz',47.07,15.44,1),
  ('DACH','AT','Austria','Salzburg','Salzburg',47.81,13.04,1),
  ('DACH','CH','Switzerland','Zurich','Zurich',47.38,8.54,3),
  ('DACH','CH','Switzerland','Geneva','Geneva',46.20,6.14,2),
  ('DACH','CH','Switzerland','Basel-Stadt','Basel',47.56,7.59,1),
  -- France
  ('France','FR','France','Île-de-France','Paris',48.86,2.35,10),
  ('France','FR','France','Auvergne-Rhône-Alpes','Lyon',45.76,4.84,4),
  ('France','FR','France','Provence-Alpes-Côte d''Azur','Marseille',43.30,5.37,4),
  ('France','FR','France','Occitanie','Toulouse',43.60,1.44,3),
  ('France','FR','France','Provence-Alpes-Côte d''Azur','Nice',43.70,7.27,2),
  ('France','FR','France','Pays de la Loire','Nantes',47.22,-1.55,2),
  ('France','FR','France','Nouvelle-Aquitaine','Bordeaux',44.84,-0.58,2),
  ('France','FR','France','Hauts-de-France','Lille',50.63,3.06,2),
  ('France','FR','France','Grand Est','Strasbourg',48.57,7.75,2),
  -- UK & Ireland
  ('UK & Ireland','GB','United Kingdom','England','London',51.51,-0.13,12),
  ('UK & Ireland','GB','United Kingdom','England','Manchester',53.48,-2.24,4),
  ('UK & Ireland','GB','United Kingdom','England','Birmingham',52.49,-1.89,4),
  ('UK & Ireland','GB','United Kingdom','England','Leeds',53.80,-1.55,2),
  ('UK & Ireland','GB','United Kingdom','England','Bristol',51.45,-2.59,2),
  ('UK & Ireland','GB','United Kingdom','Scotland','Edinburgh',55.95,-3.19,2),
  ('UK & Ireland','GB','United Kingdom','Scotland','Glasgow',55.86,-4.25,2),
  ('UK & Ireland','GB','United Kingdom','Wales','Cardiff',51.48,-3.18,1),
  ('UK & Ireland','GB','United Kingdom','Northern Ireland','Belfast',54.60,-5.93,1),
  ('UK & Ireland','IE','Ireland','Leinster','Dublin',53.35,-6.26,3),
  ('UK & Ireland','IE','Ireland','Munster','Cork',51.90,-8.47,1),
  -- Iberia
  ('Iberia','ES','Spain','Community of Madrid','Madrid',40.42,-3.70,7),
  ('Iberia','ES','Spain','Catalonia','Barcelona',41.39,2.17,6),
  ('Iberia','ES','Spain','Valencian Community','Valencia',39.47,-0.38,3),
  ('Iberia','ES','Spain','Andalusia','Seville',37.39,-5.98,2),
  ('Iberia','ES','Spain','Andalusia','Málaga',36.72,-4.42,2),
  ('Iberia','ES','Spain','Basque Country','Bilbao',43.26,-2.93,1),
  ('Iberia','PT','Portugal','Lisbon','Lisbon',38.72,-9.14,3),
  ('Iberia','PT','Portugal','Porto','Porto',41.16,-8.63,2),
  -- Italy
  ('Italy','IT','Italy','Lazio','Rome',41.90,12.50,6),
  ('Italy','IT','Italy','Lombardy','Milan',45.46,9.19,7),
  ('Italy','IT','Italy','Campania','Naples',40.85,14.27,3),
  ('Italy','IT','Italy','Piedmont','Turin',45.07,7.69,3),
  ('Italy','IT','Italy','Tuscany','Florence',43.77,11.26,2),
  ('Italy','IT','Italy','Emilia-Romagna','Bologna',44.49,11.34,2),
  -- Nordics
  ('Nordics','SE','Sweden','Stockholm','Stockholm',59.33,18.07,4),
  ('Nordics','SE','Sweden','Västra Götaland','Gothenburg',57.71,11.97,2),
  ('Nordics','DK','Denmark','Capital Region','Copenhagen',55.68,12.57,4),
  ('Nordics','DK','Denmark','Central Jutland','Aarhus',56.16,10.20,1),
  ('Nordics','NO','Norway','Oslo','Oslo',59.91,10.75,3),
  ('Nordics','FI','Finland','Uusimaa','Helsinki',60.17,24.94,3)
AS v(SALES_REGION, COUNTRY_CODE, COUNTRY_NAME, PROVINCE, CITY, LATITUDE, LONGITUDE, DEMAND_WEIGHT);

/* ---------------------------------------------------------------------
   3. DIM_STORE  (1 to 6 stores per city + STORE_ID 0 = webshop)
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE DIM_STORE AS
WITH n AS (
  SELECT ROW_NUMBER() OVER (ORDER BY SEQ4()) AS STORE_SEQ
  FROM TABLE(GENERATOR(ROWCOUNT => 10))
),
s AS (
  SELECT g.GEO_ID, g.CITY, g.LATITUDE, g.LONGITUDE, n.STORE_SEQ,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())         AS R_FORMAT,
         UNIFORM(-0.03::FLOAT, 0.03::FLOAT, RANDOM())  AS J_LAT,
         UNIFORM(-0.05::FLOAT, 0.05::FLOAT, RANDOM())  AS J_LON,
         UNIFORM(6, 120, RANDOM())                     AS AGE_MONTHS
  FROM DIM_GEOGRAPHY g
  JOIN n ON n.STORE_SEQ <= GREATEST(1, CEIL(g.DEMAND_WEIGHT / 2))
)
SELECT
  ROW_NUMBER() OVER (ORDER BY GEO_ID, STORE_SEQ)                       AS STORE_ID,
  GEO_ID,
  STORE_SEQ,
  'DaShop ' || CITY || ' ' || LPAD(STORE_SEQ::VARCHAR, 2, '0')         AS STORE_NAME,
  CASE WHEN STORE_SEQ = 1 THEN 'Flagship'
       WHEN R_FORMAT < 0.6 THEN 'Standard'
       ELSE 'Express' END                                              AS STORE_FORMAT,
  ROUND(LATITUDE + J_LAT, 5)                                           AS LATITUDE,
  ROUND(LONGITUDE + J_LON, 5)                                          AS LONGITUDE,
  DATEADD(MONTH, -AGE_MONTHS, '2024-01-01'::DATE)                      AS OPENED_DATE
FROM s
UNION ALL
SELECT 0, NULL, 0, 'Webshop (online & marketplace)', 'Online', NULL, NULL, NULL;

/* ---------------------------------------------------------------------
   4. DIM_PRODUCT  (725 products, invented brands)
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE DIM_PRODUCT AS
WITH spec AS (
  SELECT * FROM VALUES
    ('Electronics','Smartphones',199,1199,0.74,30,1.2),
    ('Electronics','Laptops',499,2499,0.74,25,0.6),
    ('Electronics','Audio',29,399,0.74,40,1.3),
    ('Electronics','Wearables',79,499,0.74,25,0.8),
    ('Electronics','Accessories',9,79,0.74,60,2.0),
    ('Home & Kitchen','Cookware',19,249,0.55,40,1.0),
    ('Home & Kitchen','Small Appliances',39,499,0.55,35,0.9),
    ('Home & Kitchen','Furniture',79,1299,0.55,30,0.4),
    ('Home & Kitchen','Decor',9,149,0.55,50,1.1),
    ('Fashion','Womenswear',15,199,0.42,60,1.6),
    ('Fashion','Menswear',15,199,0.42,50,1.3),
    ('Fashion','Kidswear',9,89,0.42,40,0.9),
    ('Fashion','Footwear',29,249,0.42,40,1.0),
    ('Sports & Outdoor','Fitness',15,899,0.58,35,0.8),
    ('Sports & Outdoor','Cycling',29,2499,0.58,25,0.5),
    ('Sports & Outdoor','Camping',19,499,0.58,30,0.6),
    ('Beauty & Health','Skincare',9,89,0.38,45,1.4),
    ('Beauty & Health','Fragrance',29,149,0.38,30,0.8),
    ('Beauty & Health','Personal Care',9,129,0.38,35,1.0)
  AS v(CATEGORY, SUBCATEGORY, MIN_PRICE, MAX_PRICE, COST_RATIO, N_PRODUCTS, POPULARITY)
),
n AS (
  SELECT ROW_NUMBER() OVER (ORDER BY SEQ4()) AS N
  FROM TABLE(GENERATOR(ROWCOUNT => 60))
),
brands AS (
  SELECT * FROM VALUES
    (1,'Nordvik'),(2,'Lumora'),(3,'Kestrel'),(4,'Veltro'),
    (5,'Aurin'),(6,'Brisa'),(7,'Halden'),(8,'Marlo')
  AS b(BRAND_NO, BRAND)
),
p AS (
  SELECT s.*, n.N,
         UNIFORM(1, 8, RANDOM())                      AS BRAND_NO,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())        AS R_PRICE,
         UNIFORM(0.2::FLOAT, 1.8::FLOAT, RANDOM())    AS R_POP
  FROM spec s
  JOIN n ON n.N <= s.N_PRODUCTS
)
SELECT
  ROW_NUMBER() OVER (ORDER BY p.CATEGORY, p.SUBCATEGORY, p.N)                     AS PRODUCT_ID,
  'SKU-' || LPAD((ROW_NUMBER() OVER (ORDER BY p.CATEGORY, p.SUBCATEGORY, p.N))::VARCHAR, 5, '0') AS SKU,
  b.BRAND || ' ' || p.SUBCATEGORY || ' ' || LPAD(p.N::VARCHAR, 2, '0')            AS PRODUCT_NAME,
  p.CATEGORY,
  p.SUBCATEGORY,
  b.BRAND,
  -- skewed towards the cheaper end of the range, prices end on .99
  ROUND(p.MIN_PRICE + POWER(p.R_PRICE, 2) * (p.MAX_PRICE - p.MIN_PRICE), 0) - 0.01 AS LIST_PRICE,
  p.COST_RATIO,
  -- cheaper products sell more often
  (p.POPULARITY * p.R_POP / (1 + POWER(p.R_PRICE, 2)))::FLOAT                    AS POPULARITY_WEIGHT
FROM p
JOIN brands b ON b.BRAND_NO = p.BRAND_NO;

/* ---------------------------------------------------------------------
   5. Working tables with cumulative weights (for weighted random picks
      via ASOF JOIN on a uniform random number in [0,1])
   --------------------------------------------------------------------- */
CREATE OR REPLACE TRANSIENT TABLE WRK_W_GEO AS
SELECT GEO_ID, LATITUDE, LONGITUDE,
       ((SUM(DEMAND_WEIGHT) OVER (ORDER BY GEO_ID) - DEMAND_WEIGHT)
        / SUM(DEMAND_WEIGHT) OVER ())::FLOAT AS CUM_LO
FROM DIM_GEOGRAPHY;

CREATE OR REPLACE TRANSIENT TABLE WRK_W_PRODUCT AS
SELECT PRODUCT_ID, CATEGORY, SUBCATEGORY, LIST_PRICE, COST_RATIO,
       ((SUM(POPULARITY_WEIGHT) OVER (ORDER BY PRODUCT_ID) - POPULARITY_WEIGHT)
        / SUM(POPULARITY_WEIGHT) OVER ())::FLOAT AS CUM_LO
FROM DIM_PRODUCT;

CREATE OR REPLACE TRANSIENT TABLE WRK_W_DATE AS
WITH w AS (
  SELECT DATE_DAY, DATE_KEY,
    -- month seasonality
    (CASE MONTH_NUM WHEN 1 THEN 0.85 WHEN 2 THEN 0.80 WHEN 3 THEN 0.90 WHEN 4 THEN 0.95
                    WHEN 5 THEN 1.00 WHEN 6 THEN 1.00 WHEN 7 THEN 0.95 WHEN 8 THEN 0.90
                    WHEN 9 THEN 0.95 WHEN 10 THEN 1.05 WHEN 11 THEN 1.35 ELSE 1.60 END)
    -- weekday pattern
    * (CASE DAY_OF_WEEK_ISO WHEN 5 THEN 1.10 WHEN 6 THEN 1.25 WHEN 7 THEN 0.80 ELSE 1.00 END)
    -- ~12% growth per year
    * (1 + 0.12 * DATEDIFF(DAY, '2024-01-01'::DATE, DATE_DAY) / 365.0)
    -- Black Friday and Cyber Monday
    * (CASE WHEN DATE_DAY IN ('2024-11-29'::DATE, '2025-11-28'::DATE) THEN 2.5
            WHEN DATE_DAY IN ('2024-12-02'::DATE, '2025-12-01'::DATE) THEN 1.6
            ELSE 1.0 END) AS W
  FROM DIM_DATE
)
SELECT DATE_DAY, DATE_KEY,
       ((SUM(W) OVER (ORDER BY DATE_DAY) - W) / SUM(W) OVER ())::FLOAT AS CUM_LO
FROM w;

/* ---------------------------------------------------------------------
   6. DIM_CUSTOMER  (250k, home location jittered around the city)
   --------------------------------------------------------------------- */
CREATE OR REPLACE TABLE DIM_CUSTOMER AS
WITH c AS (
  SELECT ROW_NUMBER() OVER (ORDER BY SEQ4())            AS CUSTOMER_ID,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())          AS R_GEO,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())          AS R_SEG,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())          AS R_TIER,
         UNIFORM(18, 85, RANDOM())                      AS AGE,
         UNIFORM(-0.08::FLOAT, 0.08::FLOAT, RANDOM())   AS J_LAT,
         UNIFORM(-0.12::FLOAT, 0.12::FLOAT, RANDOM())   AS J_LON
  FROM TABLE(GENERATOR(ROWCOUNT => 250000))
)
SELECT
  c.CUSTOMER_ID,
  'CUST-' || LPAD(c.CUSTOMER_ID::VARCHAR, 7, '0')       AS CUSTOMER_CODE,
  g.GEO_ID,
  CASE WHEN c.R_SEG < 0.80 THEN 'Consumer'
       WHEN c.R_SEG < 0.95 THEN 'Small Business'
       ELSE 'Corporate' END                             AS SEGMENT,
  CASE WHEN c.R_TIER < 0.55 THEN 'None'
       WHEN c.R_TIER < 0.80 THEN 'Silver'
       WHEN c.R_TIER < 0.95 THEN 'Gold'
       ELSE 'Platinum' END                              AS LOYALTY_TIER,
  CASE WHEN c.AGE < 25 THEN '18-24' WHEN c.AGE < 35 THEN '25-34'
       WHEN c.AGE < 45 THEN '35-44' WHEN c.AGE < 55 THEN '45-54'
       WHEN c.AGE < 65 THEN '55-64' ELSE '65+' END      AS AGE_BAND,
  ROUND(g.LATITUDE + c.J_LAT, 5)                        AS LATITUDE,
  ROUND(g.LONGITUDE + c.J_LON, 5)                       AS LONGITUDE,
  H3_LATLNG_TO_CELL_STRING(g.LATITUDE + c.J_LAT, g.LONGITUDE + c.J_LON, 7) AS H3_RES7
FROM c
ASOF JOIN WRK_W_GEO g
  MATCH_CONDITION (c.R_GEO >= g.CUM_LO);

/* ---------------------------------------------------------------------
   7. Orders (4M) -> order lines -> FACT_SALES
   --------------------------------------------------------------------- */
CREATE OR REPLACE TRANSIENT TABLE WRK_ORDERS AS
WITH o AS (
  SELECT ROW_NUMBER() OVER (ORDER BY SEQ4())     AS ORDER_ID,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())   AS R_DATE,
         UNIFORM(1, 250000, RANDOM())::NUMBER(18,0) AS CUSTOMER_ID,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())   AS R_CHANNEL,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())   AS R_LINES,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())   AS R_STORE,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM())   AS R_KEEP
  FROM TABLE(GENERATOR(ROWCOUNT => 4000000))
),
od AS (
  SELECT o.*, d.DATE_DAY AS ORDER_DATE, d.DATE_KEY
  FROM o
  ASOF JOIN WRK_W_DATE d
    MATCH_CONDITION (o.R_DATE >= d.CUM_LO)
)
SELECT
  od.ORDER_ID, od.ORDER_DATE, od.DATE_KEY, od.CUSTOMER_ID,
  c.GEO_ID, g.SALES_REGION, g.COUNTRY_CODE,
  CASE WHEN od.R_CHANNEL < 0.55 THEN 'Store'
       WHEN od.R_CHANNEL < 0.90 THEN 'Online'
       ELSE 'Marketplace' END                    AS CHANNEL,
  CASE WHEN od.R_LINES < 0.35 THEN 1 WHEN od.R_LINES < 0.60 THEN 2
       WHEN od.R_LINES < 0.78 THEN 3 WHEN od.R_LINES < 0.90 THEN 4
       WHEN od.R_LINES < 0.97 THEN 5 ELSE 6 END  AS NUM_LINES,
  od.R_STORE
FROM od
JOIN DIM_CUSTOMER  c ON c.CUSTOMER_ID = od.CUSTOMER_ID
JOIN DIM_GEOGRAPHY g ON g.GEO_ID      = c.GEO_ID
-- Story 3: Nordics launched late, 2024 volume ~45% lower
WHERE NOT (g.SALES_REGION = 'Nordics'
           AND od.ORDER_DATE < '2025-01-01'::DATE
           AND od.R_KEEP < 0.45);

CREATE OR REPLACE TABLE FACT_SALES AS
WITH store_cnt AS (
  SELECT GEO_ID, COUNT(*) AS N_STORES
  FROM DIM_STORE WHERE STORE_ID > 0
  GROUP BY GEO_ID
),
lines AS (
  SELECT ROW_NUMBER() OVER (ORDER BY SEQ4()) AS LINE_NO
  FROM TABLE(GENERATOR(ROWCOUNT => 6))
),
ol AS (
  SELECT o.ORDER_ID, o.ORDER_DATE, o.DATE_KEY, o.CUSTOMER_ID, o.GEO_ID,
         o.SALES_REGION, o.COUNTRY_CODE, o.CHANNEL, l.LINE_NO,
         IFF(o.CHANNEL = 'Store',
             LEAST(sc.N_STORES, 1 + FLOOR(o.R_STORE * sc.N_STORES)), NULL) AS STORE_SEQ,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) AS R_PRODUCT,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) AS R_QTY,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) AS R_DISC,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) AS R_RET,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) AS R_SEASON,
         UNIFORM(0::FLOAT, 1::FLOAT, RANDOM()) AS R_STOCK
  FROM WRK_ORDERS o
  JOIN lines l ON l.LINE_NO <= o.NUM_LINES
  LEFT JOIN store_cnt sc ON sc.GEO_ID = o.GEO_ID
),
olp AS (
  SELECT ol.*, p.PRODUCT_ID, p.CATEGORY, p.SUBCATEGORY, p.LIST_PRICE, p.COST_RATIO
  FROM ol
  ASOF JOIN WRK_W_PRODUCT p
    MATCH_CONDITION (ol.R_PRODUCT >= p.CUM_LO)
),
kept AS (
  SELECT * FROM olp
  -- Category seasonality (keep probability per category and month)
  WHERE R_SEASON <= CASE
          WHEN CATEGORY = 'Electronics'      THEN IFF(MONTH(ORDER_DATE) IN (11, 12), 1.00, 0.75)
          WHEN CATEGORY = 'Fashion'          THEN CASE WHEN MONTH(ORDER_DATE) IN (3, 4, 5, 9, 10) THEN 0.95
                                                       WHEN MONTH(ORDER_DATE) IN (11, 12, 1)    THEN 0.90
                                                       ELSE 0.75 END
          WHEN CATEGORY = 'Sports & Outdoor' THEN CASE WHEN MONTH(ORDER_DATE) BETWEEN 4 AND 8 THEN 1.00
                                                       WHEN MONTH(ORDER_DATE) = 1             THEN 0.85
                                                       ELSE 0.65 END
          WHEN CATEGORY = 'Home & Kitchen'   THEN IFF(MONTH(ORDER_DATE) IN (10, 11, 12), 0.95, 0.80)
          WHEN CATEGORY = 'Beauty & Health'  THEN IFF(MONTH(ORDER_DATE) IN (2, 5, 12), 1.00, 0.80)
          ELSE 1.00 END
    -- Story 2: Germany Electronics stock-out May-June 2026
    AND NOT (COUNTRY_CODE = 'DE'
             AND CATEGORY = 'Electronics'
             AND ORDER_DATE BETWEEN '2026-05-01'::DATE AND '2026-06-30'::DATE
             AND R_STOCK < 0.55)
),
priced AS (
  SELECT k.*,
    LEAST(0.45,
      CASE
        -- Black Friday week through Cyber Monday (Story 5: Benelux 2025 at 30%)
        WHEN k.ORDER_DATE BETWEEN '2024-11-25'::DATE AND '2024-12-02'::DATE THEN 0.20
        WHEN k.ORDER_DATE BETWEEN '2025-11-24'::DATE AND '2025-12-01'::DATE
             THEN IFF(k.SALES_REGION = 'Benelux', 0.30, 0.20)
        -- January sale and summer sale
        WHEN MONTH(k.ORDER_DATE) = 1 AND DAY(k.ORDER_DATE) <= 21 THEN 0.15
        WHEN MONTH(k.ORDER_DATE) = 7 THEN 0.10
        -- everyday promotions
        WHEN k.R_DISC < 0.20 THEN 0.05
        ELSE 0.00
      END
      -- Story 4: Spain extra 10 pt discount from July 2026
      + IFF(k.COUNTRY_CODE = 'ES' AND k.ORDER_DATE >= '2026-07-01'::DATE, 0.10, 0.00)
    ) AS DISCOUNT_PCT,
    CASE WHEN k.CATEGORY = 'Beauty & Health'
              OR k.SUBCATEGORY IN ('Accessories', 'Decor', 'Kidswear')
         THEN 1 + FLOOR(k.R_QTY * k.R_QTY * 4)
         ELSE IFF(k.R_QTY < 0.90, 1, 2) END AS QUANTITY,
    k.R_RET < CASE
                WHEN k.CATEGORY = 'Fashion' AND k.CHANNEL <> 'Store' THEN 0.25
                WHEN k.CATEGORY = 'Fashion'     THEN 0.08
                WHEN k.CATEGORY = 'Electronics' THEN 0.06
                ELSE 0.04 END AS IS_RETURNED
  FROM kept k
)
SELECT
  ROW_NUMBER() OVER (ORDER BY pr.ORDER_DATE, pr.ORDER_ID, pr.LINE_NO)        AS SALES_LINE_ID,
  pr.ORDER_ID,
  pr.LINE_NO,
  pr.DATE_KEY,
  pr.ORDER_DATE,
  pr.CUSTOMER_ID,
  pr.PRODUCT_ID,
  COALESCE(s.STORE_ID, 0)                                                     AS STORE_ID,
  pr.GEO_ID,
  pr.CHANNEL,
  pr.QUANTITY::NUMBER(5,0)                                                    AS QUANTITY,
  pr.LIST_PRICE                                                               AS UNIT_LIST_PRICE,
  pr.DISCOUNT_PCT::NUMBER(4,2)                                                AS DISCOUNT_PCT,
  ROUND(pr.QUANTITY * pr.LIST_PRICE, 2)                                       AS GROSS_AMOUNT,
  ROUND(pr.QUANTITY * pr.LIST_PRICE * pr.DISCOUNT_PCT, 2)                     AS DISCOUNT_AMOUNT,
  ROUND(pr.QUANTITY * pr.LIST_PRICE * (1 - pr.DISCOUNT_PCT), 2)               AS NET_AMOUNT,
  ROUND(pr.QUANTITY * pr.LIST_PRICE * pr.COST_RATIO, 2)                       AS COST_AMOUNT,
  ROUND(pr.QUANTITY * pr.LIST_PRICE * (1 - pr.DISCOUNT_PCT - pr.COST_RATIO), 2) AS MARGIN_AMOUNT,
  pr.IS_RETURNED,
  IFF(pr.IS_RETURNED, ROUND(pr.QUANTITY * pr.LIST_PRICE * (1 - pr.DISCOUNT_PCT), 2), 0) AS RETURNED_AMOUNT
FROM priced pr
LEFT JOIN DIM_STORE s
  ON s.GEO_ID = pr.GEO_ID AND s.STORE_SEQ = pr.STORE_SEQ;

/* ---------------------------------------------------------------------
   8. Informational keys + comments (context for Cortex Code)
   --------------------------------------------------------------------- */
ALTER TABLE DIM_DATE      ADD PRIMARY KEY (DATE_KEY);
ALTER TABLE DIM_GEOGRAPHY ADD PRIMARY KEY (GEO_ID);
ALTER TABLE DIM_STORE     ADD PRIMARY KEY (STORE_ID);
ALTER TABLE DIM_PRODUCT   ADD PRIMARY KEY (PRODUCT_ID);
ALTER TABLE DIM_CUSTOMER  ADD PRIMARY KEY (CUSTOMER_ID);
ALTER TABLE FACT_SALES    ADD PRIMARY KEY (SALES_LINE_ID);
ALTER TABLE FACT_SALES ADD FOREIGN KEY (DATE_KEY)    REFERENCES DIM_DATE (DATE_KEY);
ALTER TABLE FACT_SALES ADD FOREIGN KEY (GEO_ID)      REFERENCES DIM_GEOGRAPHY (GEO_ID);
ALTER TABLE FACT_SALES ADD FOREIGN KEY (STORE_ID)    REFERENCES DIM_STORE (STORE_ID);
ALTER TABLE FACT_SALES ADD FOREIGN KEY (PRODUCT_ID)  REFERENCES DIM_PRODUCT (PRODUCT_ID);
ALTER TABLE FACT_SALES ADD FOREIGN KEY (CUSTOMER_ID) REFERENCES DIM_CUSTOMER (CUSTOMER_ID);

COMMENT ON TABLE FACT_SALES    IS 'Sales order lines, one row per product per order. Grain: ORDER_ID + LINE_NO. Amounts in EUR.';
COMMENT ON TABLE DIM_GEOGRAPHY IS 'Customer delivery geography. Hierarchy: SALES_REGION > COUNTRY_NAME > PROVINCE > CITY.';
COMMENT ON TABLE DIM_PRODUCT   IS 'Product master. Hierarchy: CATEGORY > SUBCATEGORY > BRAND > PRODUCT_NAME.';
COMMENT ON TABLE DIM_STORE     IS 'Physical stores per city. STORE_ID 0 = webshop (Online and Marketplace channels).';
COMMENT ON TABLE DIM_CUSTOMER  IS 'Customers with home location (lat/long jittered around the city).';
COMMENT ON TABLE DIM_DATE      IS 'Calendar 2024-01-01 to 2026-10-31. Hierarchy: YEAR > QUARTER > MONTH > DAY.';

COMMENT ON COLUMN FACT_SALES.GROSS_AMOUNT    IS 'Quantity x list price, before discount.';
COMMENT ON COLUMN FACT_SALES.DISCOUNT_AMOUNT IS 'Discount given on the line.';
COMMENT ON COLUMN FACT_SALES.NET_AMOUNT      IS 'Net revenue = gross - discount. Booked revenue, returns not deducted.';
COMMENT ON COLUMN FACT_SALES.COST_AMOUNT     IS 'Cost of goods sold for the line.';
COMMENT ON COLUMN FACT_SALES.MARGIN_AMOUNT   IS 'Gross margin = net - cost. Can be negative under deep discounts.';
COMMENT ON COLUMN FACT_SALES.RETURNED_AMOUNT IS 'Net amount of returned lines (0 if not returned).';
COMMENT ON COLUMN FACT_SALES.GEO_ID          IS 'Customer delivery city (also for Online and Marketplace).';

/* ---------------------------------------------------------------------
   9a. DIM_COUNTRY_SHAPE: country outlines as GeoJSON for Vega-Lite maps.
       Created empty here (IF NOT EXISTS, so a re-run keeps the shapes);
       filled by 05_country_shapes_optional.sql from Overture Maps.
   --------------------------------------------------------------------- */
CREATE TABLE IF NOT EXISTS DIM_COUNTRY_SHAPE (
  COUNTRY_CODE         VARCHAR(2) PRIMARY KEY COMMENT 'ISO 3166-1 alpha-2, matches DIM_GEOGRAPHY.COUNTRY_CODE',
  COUNTRY_GEOJSON      OBJECT     COMMENT 'Simplified land outline as a GeoJSON geometry object (for Vega-Lite geoshape)',
  COUNTRY_GEOJSON_TEXT VARCHAR    COMMENT 'Same geometry as a JSON string, in case the dashboard passes OBJECT columns as text',
  SOURCE               VARCHAR    COMMENT 'Data source and release'
)
COMMENT = 'Country outlines for map tiles. One row per country.';

/* ---------------------------------------------------------------------
   9b. Netherlands detail (CBS/PDOK). Created empty here, filled by
       06_nl_cbs_boundaries_optional.sql. IF NOT EXISTS keeps loaded data.
   --------------------------------------------------------------------- */
CREATE TABLE IF NOT EXISTS NL_AREA_SHAPE (
  LEVEL        VARCHAR   COMMENT 'provincie | gemeente | land (NL land outline)',
  CODE         VARCHAR   COMMENT 'CBS code, e.g. PV27, GM0363',
  NAME         VARCHAR,
  PARENT_CODE  VARCHAR   COMMENT 'Province code for a gemeente',
  YEAR         NUMBER(4,0),
  SOURCE       VARCHAR   COMMENT 'CBS_GPKG | PDOK_API | PDOK_API_WB',
  GEOJSON      OBJECT    COMMENT 'Simplified WGS84 GeoJSON geometry for Vega-Lite geoshape',
  GEOJSON_TEXT VARCHAR,
  PRIMARY KEY (LEVEL, CODE)
)
COMMENT = 'CBS boundaries (provinces, municipalities, NL land outline) for map tiles. Source: CBS via PDOK, CC-BY 4.0.';

CREATE TABLE IF NOT EXISTS NL_CUSTOMER_AREA (
  CUSTOMER_ID    NUMBER PRIMARY KEY,
  GEMEENTE_CODE  VARCHAR,
  GEMEENTE_NAAM  VARCHAR,
  PROVINCIE_CODE VARCHAR,
  PROVINCIE_NAAM VARCHAR,
  MATCH_METHOD   VARCHAR COMMENT 'contains = point in municipality; nearest = closest municipality within 25 km'
)
COMMENT = 'Dutch customers mapped to their CBS municipality and province by point-in-polygon.';

/* ---------------------------------------------------------------------
   9c. V_SALES: the single source for all dashboard tiles
   --------------------------------------------------------------------- */
CREATE OR REPLACE VIEW V_SALES
  COMMENT = 'Wide sales view for Snowflake Dashboards. One row per order line. Use this view for ALL tiles so chart actions (cross-filtering) work. Measures: NET_AMOUNT (revenue), MARGIN_AMOUNT, GROSS_AMOUNT, DISCOUNT_AMOUNT, RETURNED_AMOUNT, QUANTITY. Orders = COUNT(DISTINCT ORDER_ID). Amounts in EUR.'
AS
SELECT
  f.SALES_LINE_ID, f.ORDER_ID, f.LINE_NO,
  -- time
  f.ORDER_DATE, d.YEAR_NUM, d.QUARTER_NUM, d.YEAR_QUARTER, d.MONTH_NUM, d.YEAR_MONTH,
  d.MONTH_START, d.MONTH_NAME, d.ISO_WEEK, d.DAY_NAME, d.DAY_OF_WEEK_ISO, d.IS_WEEKEND,
  -- geography (customer delivery city)
  g.GEO_ID, g.SALES_REGION, g.COUNTRY_CODE, g.COUNTRY_NAME, g.PROVINCE, g.CITY,
  g.LATITUDE  AS CITY_LATITUDE,
  g.LONGITUDE AS CITY_LONGITUDE,
  g.H3_RES4   AS CITY_H3_RES4,
  cs.COUNTRY_GEOJSON,
  cs.COUNTRY_GEOJSON_TEXT,
  -- Netherlands detail (NULL outside NL or until 06 has run)
  na.PROVINCIE_CODE AS NL_PROVINCIE_CODE,
  na.PROVINCIE_NAAM AS NL_PROVINCIE_NAAM,
  na.GEMEENTE_CODE  AS NL_GEMEENTE_CODE,
  na.GEMEENTE_NAAM  AS NL_GEMEENTE_NAAM,
  nl_pv.GEOJSON     AS NL_PROVINCIE_GEOJSON,
  nl_gm.GEOJSON     AS NL_GEMEENTE_GEOJSON,
  nl_gm.GEOJSON_TEXT AS NL_GEMEENTE_GEOJSON_TEXT,
  -- channel & store
  f.CHANNEL, f.STORE_ID, s.STORE_NAME, s.STORE_FORMAT,
  s.LATITUDE  AS STORE_LATITUDE,
  s.LONGITUDE AS STORE_LONGITUDE,
  -- product
  f.PRODUCT_ID, p.SKU, p.PRODUCT_NAME, p.CATEGORY, p.SUBCATEGORY, p.BRAND,
  -- customer
  f.CUSTOMER_ID, c.CUSTOMER_CODE, c.SEGMENT, c.LOYALTY_TIER, c.AGE_BAND,
  c.LATITUDE  AS CUSTOMER_LATITUDE,
  c.LONGITUDE AS CUSTOMER_LONGITUDE,
  c.H3_RES7   AS CUSTOMER_H3_RES7,
  -- measures
  f.QUANTITY, f.UNIT_LIST_PRICE, f.DISCOUNT_PCT,
  f.GROSS_AMOUNT, f.DISCOUNT_AMOUNT, f.NET_AMOUNT, f.COST_AMOUNT, f.MARGIN_AMOUNT,
  f.IS_RETURNED, f.RETURNED_AMOUNT
FROM FACT_SALES f
JOIN DIM_DATE      d ON d.DATE_KEY    = f.DATE_KEY
JOIN DIM_GEOGRAPHY g ON g.GEO_ID      = f.GEO_ID
JOIN DIM_PRODUCT   p ON p.PRODUCT_ID  = f.PRODUCT_ID
JOIN DIM_CUSTOMER  c ON c.CUSTOMER_ID = f.CUSTOMER_ID
LEFT JOIN DIM_STORE s ON s.STORE_ID   = f.STORE_ID
LEFT JOIN DIM_COUNTRY_SHAPE cs ON cs.COUNTRY_CODE = g.COUNTRY_CODE
LEFT JOIN NL_CUSTOMER_AREA na  ON na.CUSTOMER_ID   = f.CUSTOMER_ID
LEFT JOIN NL_AREA_SHAPE nl_gm  ON nl_gm.LEVEL = 'gemeente'  AND nl_gm.CODE = na.GEMEENTE_CODE
LEFT JOIN NL_AREA_SHAPE nl_pv  ON nl_pv.LEVEL = 'provincie' AND nl_pv.CODE = na.PROVINCIE_CODE;

/* ---------------------------------------------------------------------
   10. Clean up working tables and size the warehouse down
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS WRK_W_GEO;
DROP TABLE IF EXISTS WRK_W_PRODUCT;
DROP TABLE IF EXISTS WRK_W_DATE;
DROP TABLE IF EXISTS WRK_ORDERS;

-- Dashboards run every tile live, per viewer (caller's rights). X-SMALL or SMALL is enough here.
ALTER WAREHOUSE DASH_DEMO_WH SET WAREHOUSE_SIZE = 'SMALL';

SELECT 'FACT_SALES' AS TABLE_NAME, COUNT(*) AS ROW_COUNT FROM FACT_SALES;

/* =====================================================================
   DaAnalytics | Snowflake Dashboards demo: country outlines for map tiles
   ---------------------------------------------------------------------
   Dashboard charts are Vega-Lite specs. Vega-Lite can draw maps with the
   geoshape mark, but its examples load TopoJSON from a URL. Here the
   outlines come from Snowflake itself, so a map tile needs nothing outside
   the account and the shapes reach the tile through V_SALES (same view as
   all other tiles, so chart actions can still work).

   Source: Overture Maps Divisions, published on Snowflake Marketplace by CARTO
   (free listing). Get it via Snowsight > Marketplace > search "CARTO Overture
   Divisions", then fill in the placeholder below.

   Database/table/column names below are NOT verified. Check them with the
   queries in step 1, or ask Cortex Code to adapt this script to the listing.
   Overture schema: division_area has SUBTYPE ('country'), COUNTRY (ISO alpha-2),
   CLASS ('land' / 'maritime') and a GEOMETRY column.
   ===================================================================== */

USE ROLE DASH_DEMO_ROLE;
USE WAREHOUSE DASH_DEMO_WH;
USE SCHEMA DASH_DEMO_DB.SALES;

-- 0. The listing is usually installed by ACCOUNTADMIN. Give the demo role read access:
-- USE ROLE ACCOUNTADMIN;
-- GRANT IMPORTED PRIVILEGES ON DATABASE <OVERTURE_DIVISIONS_DB> TO ROLE DASH_DEMO_ROLE;
-- USE ROLE DASH_DEMO_ROLE;

-- 1. Find the listing objects (adjust names to what you see)
SHOW DATABASES LIKE '%OVERTURE%';
-- SHOW TABLES IN DATABASE <OVERTURE_DIVISIONS_DB>;
-- DESCRIBE TABLE <OVERTURE_DIVISIONS_DB>.CARTO.DIVISION_AREA;

-- 2. Fill DIM_COUNTRY_SHAPE for the 16 demo countries
--    ST_SIMPLIFY tolerance is in metres: 2,000 m keeps Europe recognisable
--    and the GeoJSON small enough for a chart tile. Raise it if tiles get slow.
-- Run this SET in the same session before the MERGE (running the MERGE alone gives "invalid identifier '$OVERTURE_DIVISION_AREA'").
SET OVERTURE_DIVISION_AREA = 'OVERTURE_DIVISIONS_DB.CARTO.DIVISION_AREA';

MERGE INTO DIM_COUNTRY_SHAPE t
USING (
  WITH land AS (
    SELECT COUNTRY            AS COUNTRY_CODE,
           ST_UNION_AGG(GEOMETRY) AS GEO
    FROM IDENTIFIER($OVERTURE_DIVISION_AREA)
    WHERE SUBTYPE = 'country'
      AND CLASS   = 'land'
      AND COUNTRY IN (SELECT DISTINCT COUNTRY_CODE FROM DIM_GEOGRAPHY)
    GROUP BY COUNTRY
  )
  SELECT COUNTRY_CODE,
         ST_ASGEOJSON(ST_SIMPLIFY(GEO, 2000))           AS COUNTRY_GEOJSON,
         TO_JSON(ST_ASGEOJSON(ST_SIMPLIFY(GEO, 2000)))  AS COUNTRY_GEOJSON_TEXT
  FROM land
) s
ON t.COUNTRY_CODE = s.COUNTRY_CODE
WHEN MATCHED THEN UPDATE SET
  t.COUNTRY_GEOJSON      = s.COUNTRY_GEOJSON,
  t.COUNTRY_GEOJSON_TEXT = s.COUNTRY_GEOJSON_TEXT,
  t.SOURCE               = 'Overture Maps Divisions via CARTO (Snowflake Marketplace)'
WHEN NOT MATCHED THEN INSERT (COUNTRY_CODE, COUNTRY_GEOJSON, COUNTRY_GEOJSON_TEXT, SOURCE)
  VALUES (s.COUNTRY_CODE, s.COUNTRY_GEOJSON, s.COUNTRY_GEOJSON_TEXT,
          'Overture Maps Divisions via CARTO (Snowflake Marketplace)');

-- 3. Checks: 16 rows, sensible sizes (aim for well under ~200 KB per country)
SELECT COUNTRY_CODE,
       COUNTRY_GEOJSON:type::VARCHAR         AS GEOMETRY_TYPE,
       LENGTH(COUNTRY_GEOJSON_TEXT)          AS GEOJSON_CHARS
FROM DIM_COUNTRY_SHAPE
ORDER BY GEOJSON_CHARS DESC;

SELECT g.COUNTRY_CODE, g.COUNTRY_NAME
FROM (SELECT DISTINCT COUNTRY_CODE, COUNTRY_NAME FROM DIM_GEOGRAPHY) g
LEFT JOIN DIM_COUNTRY_SHAPE s ON s.COUNTRY_CODE = g.COUNTRY_CODE
WHERE s.COUNTRY_CODE IS NULL;    -- must return no rows

-- 4. What a choropleth tile query looks like (one row per country, shape + measure)
SELECT COUNTRY_CODE,
       COUNTRY_NAME,
       ANY_VALUE(COUNTRY_GEOJSON)                         AS COUNTRY_GEOJSON,
       SUM(NET_AMOUNT)                                    AS NET_REVENUE,
       DIV0(SUM(MARGIN_AMOUNT), SUM(NET_AMOUNT)) * 100    AS GROSS_MARGIN_PCT
FROM V_SALES
WHERE ORDER_DATE BETWEEN '2025-11-01' AND '2026-10-31'
GROUP BY COUNTRY_CODE, COUNTRY_NAME
ORDER BY NET_REVENUE DESC;

/* Attribution: Overture Maps data is open data; check the licence and
   attribution requirements of the Divisions theme (https://docs.overturemaps.org)
   and mention the source under the map tile and in the blog post. */

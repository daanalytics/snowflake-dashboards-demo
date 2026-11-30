/* =====================================================================
   DaAnalytics | Snowflake Dashboards demo: viewer roles (optional)
   Purpose: show caller's rights in the blog. Shared dashboard artifacts run
   every tile with the VIEWER's privileges, so two viewers can see different
   numbers on the same dashboard.
     DASH_DEMO_VIEWER  : sees all regions
     DASH_DEMO_BENELUX : sees Benelux only (row access policy, Enterprise Edition or higher)

   The policy sits on FACT_SALES (not on V_SALES or DIM_GEOGRAPHY), so it applies
   to both V_SALES and the semantic view SV_SALES. A policy on the dimension table
   alone would leave filtered fact rows in SV results under a NULL region
   (pattern: coco-skills semantic-view-patterns/row_access_policies).

   Run after 01 and 03. Replace <your_user> before running.
   The policy is created by DASH_DEMO_ROLE (owner of the schema and FACT_SALES).
   ===================================================================== */
USE ROLE SECURITYADMIN;

CREATE ROLE IF NOT EXISTS DASH_DEMO_VIEWER  COMMENT = 'Dashboards demo: read V_SALES and SV_SALES, all regions';
CREATE ROLE IF NOT EXISTS DASH_DEMO_BENELUX COMMENT = 'Dashboards demo: read V_SALES and SV_SALES, Benelux only';

GRANT ROLE DASH_DEMO_VIEWER  TO ROLE SYSADMIN;
GRANT ROLE DASH_DEMO_BENELUX TO ROLE SYSADMIN;
GRANT ROLE DASH_DEMO_VIEWER  TO USER <your_user>;
GRANT ROLE DASH_DEMO_BENELUX TO USER <your_user>;

-- Read access to the reporting view and the semantic view only, not to the base tables
GRANT USAGE  ON WAREHOUSE DASH_DEMO_WH                        TO ROLE DASH_DEMO_VIEWER;
GRANT USAGE  ON DATABASE  DASH_DEMO_DB                        TO ROLE DASH_DEMO_VIEWER;
GRANT USAGE  ON SCHEMA    DASH_DEMO_DB.SALES                  TO ROLE DASH_DEMO_VIEWER;
GRANT SELECT ON VIEW      DASH_DEMO_DB.SALES.V_SALES          TO ROLE DASH_DEMO_VIEWER;
GRANT SELECT ON SEMANTIC VIEW DASH_DEMO_DB.SALES.SV_SALES     TO ROLE DASH_DEMO_VIEWER;

GRANT USAGE  ON WAREHOUSE DASH_DEMO_WH                        TO ROLE DASH_DEMO_BENELUX;
GRANT USAGE  ON DATABASE  DASH_DEMO_DB                        TO ROLE DASH_DEMO_BENELUX;
GRANT USAGE  ON SCHEMA    DASH_DEMO_DB.SALES                  TO ROLE DASH_DEMO_BENELUX;
GRANT SELECT ON VIEW      DASH_DEMO_DB.SALES.V_SALES          TO ROLE DASH_DEMO_BENELUX;
GRANT SELECT ON SEMANTIC VIEW DASH_DEMO_DB.SALES.SV_SALES     TO ROLE DASH_DEMO_BENELUX;

-- Row access policy on the fact table, via the geography lookup
USE ROLE DASH_DEMO_ROLE;
USE SCHEMA DASH_DEMO_DB.SALES;

CREATE OR REPLACE ROW ACCESS POLICY RAP_SALES_REGION
  AS (P_GEO_ID NUMBER) RETURNS BOOLEAN ->
    CURRENT_ROLE() <> 'DASH_DEMO_BENELUX'
    OR EXISTS (
      SELECT 1
      FROM DASH_DEMO_DB.SALES.DIM_GEOGRAPHY g
      WHERE g.GEO_ID = P_GEO_ID
        AND g.SALES_REGION = 'Benelux'
    );

ALTER TABLE FACT_SALES ADD ROW ACCESS POLICY RAP_SALES_REGION ON (GEO_ID);

-- Test (secondary roles off, so only the active role counts)
USE SECONDARY ROLES NONE;

USE ROLE DASH_DEMO_BENELUX;
SELECT SALES_REGION, COUNT(*) FROM DASH_DEMO_DB.SALES.V_SALES GROUP BY 1;        -- Benelux only
SELECT * FROM SEMANTIC_VIEW(DASH_DEMO_DB.SALES.SV_SALES
  DIMENSIONS geography.sales_region METRICS sales.net_revenue);                  -- Benelux only, no NULL row

USE ROLE DASH_DEMO_VIEWER;
SELECT SALES_REGION, COUNT(*) FROM DASH_DEMO_DB.SALES.V_SALES GROUP BY 1;        -- all 7 regions

USE ROLE DASH_DEMO_ROLE;
USE SECONDARY ROLES ALL;

/* ---------- Cleanup when the blog is done ----------
-- (then run the cleanup block of 00_create_user.sql for database, warehouse, user and role)
USE ROLE DASH_DEMO_ROLE;
ALTER TABLE DASH_DEMO_DB.SALES.FACT_SALES DROP ROW ACCESS POLICY DASH_DEMO_DB.SALES.RAP_SALES_REGION;
USE ROLE SECURITYADMIN;
DROP ROLE IF EXISTS DASH_DEMO_VIEWER;
DROP ROLE IF EXISTS DASH_DEMO_BENELUX;
------------------------------------------------------ */

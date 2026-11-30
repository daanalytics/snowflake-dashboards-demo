/* =====================================================================
   DaAnalytics | Snowflake Dashboards demo: demo user, role, warehouse, database
   ---------------------------------------------------------------------
   Same pattern as the Apache Ossie demo (OSSIE_DEMO_ROLE / OSSIE_DEMO_WH /
   OSSIE_DEMO.ECOMMERCE), so the demo runs as its own user with a least-privilege role
   instead of SYSADMIN:

     User       AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO
     Role       DASH_DEMO_ROLE   (owns DASH_DEMO_WH and DASH_DEMO_DB, granted to SYSADMIN)
     Warehouse  DASH_DEMO_WH
     Namespace  DASH_DEMO_DB.SALES

   Run this first, before 01_setup_demo_data.sql. All later scripts run as
   DASH_DEMO_ROLE. Replace <initial_password> and <your_user> before running.

   Status: NOT YET RUN by Daan.
   ===================================================================== */

/* ---------------------------------------------------------------------
   1. Role, granted to SYSADMIN so admins keep control over its objects
   --------------------------------------------------------------------- */
USE ROLE USERADMIN;

CREATE ROLE IF NOT EXISTS DASH_DEMO_ROLE
  COMMENT = 'Demo role for the Snowflake Dashboards demo (DaAnalytics blog)';

GRANT ROLE DASH_DEMO_ROLE TO ROLE SYSADMIN;

/* ---------------------------------------------------------------------
   2. Warehouse, database and schema, owned by the demo role
   --------------------------------------------------------------------- */
USE ROLE SYSADMIN;

CREATE WAREHOUSE IF NOT EXISTS DASH_DEMO_WH
  WAREHOUSE_SIZE = 'MEDIUM'          -- 01 sizes it down to SMALL after loading
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE
  COMMENT = 'DaAnalytics Snowflake Dashboards demo';

CREATE DATABASE IF NOT EXISTS DASH_DEMO_DB
  COMMENT = 'DaAnalytics Snowflake Dashboards demo';

GRANT OWNERSHIP ON WAREHOUSE DASH_DEMO_WH TO ROLE DASH_DEMO_ROLE COPY CURRENT GRANTS;
GRANT OWNERSHIP ON DATABASE  DASH_DEMO_DB TO ROLE DASH_DEMO_ROLE COPY CURRENT GRANTS;

USE ROLE DASH_DEMO_ROLE;
CREATE SCHEMA IF NOT EXISTS DASH_DEMO_DB.SALES
  COMMENT = 'Sales star schema, V_SALES and SV_SALES for the dashboard';

/* ---------------------------------------------------------------------
   3. Cortex Code access (docs: "CoCo in Snowsight", access control)
      - SNOWFLAKE.CORTEX_USER (or CORTEX_AGENT_USER) is required.
      - SNOWFLAKE.COPILOT_USER is only needed until BCR-2445 reaches the account.
      CORTEX_USER is granted to PUBLIC by default; granting it to the role
      explicitly keeps the demo working if an admin revoked it from PUBLIC.
      Publishing dashboard artifacts needs MANAGE ACCESS ON DASHBOARD ARTIFACTS,
      granted to PUBLIC by default (quickstart); check it if sharing fails.
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;

GRANT DATABASE ROLE SNOWFLAKE.CORTEX_USER  TO ROLE DASH_DEMO_ROLE;
GRANT DATABASE ROLE SNOWFLAKE.COPILOT_USER TO ROLE DASH_DEMO_ROLE;   -- harmless after BCR-2445

/* ---------------------------------------------------------------------
   4. The demo user
      Human user with a password that must be changed at first login.
      If your account enforces MFA for password sign-in, the user is asked
      to enrol at first login.
   --------------------------------------------------------------------- */
USE ROLE USERADMIN;

CREATE USER IF NOT EXISTS AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO
  TYPE                 = PERSON
  LOGIN_NAME           = 'AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO'
  DISPLAY_NAME         = 'AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO'
  PASSWORD             = '<initial_password>'
  MUST_CHANGE_PASSWORD = TRUE
  DEFAULT_ROLE         = DASH_DEMO_ROLE
  DEFAULT_WAREHOUSE    = DASH_DEMO_WH
  DEFAULT_NAMESPACE    = DASH_DEMO_DB.SALES
  COMMENT              = 'Demo user for the Snowflake Dashboards demo';

USE ROLE SECURITYADMIN;
GRANT ROLE DASH_DEMO_ROLE TO USER AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO;

-- Optional: let your own user switch to the demo role as well
-- GRANT ROLE DASH_DEMO_ROLE TO USER <your_user>;

/* ---------------------------------------------------------------------
   5. Check
   --------------------------------------------------------------------- */
SHOW GRANTS TO ROLE DASH_DEMO_ROLE;
SHOW GRANTS TO USER AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO;
DESCRIBE USER AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO;

/* ---------- Cleanup when the blog is done (after the cleanup in 04) ----------
USE ROLE SYSADMIN;
DROP DATABASE  IF EXISTS DASH_DEMO_DB;
DROP WAREHOUSE IF EXISTS DASH_DEMO_WH;
USE ROLE USERADMIN;
DROP USER IF EXISTS AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO;
DROP ROLE IF EXISTS DASH_DEMO_ROLE;
------------------------------------------------------------------------------ */

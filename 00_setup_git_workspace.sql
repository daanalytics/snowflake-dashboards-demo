/* =====================================================================
   DaAnalytics | Snowflake Dashboards demo: Git workspace in Snowsight
   ---------------------------------------------------------------------
   Connects Snowsight Workspaces to
     https://github.com/daanalytics/snowflake-dashboards-demo
   so the demo user can run the scripts from the repo and commit the
   dashboard (.dash file) and any changes back to GitHub.

   Run after 00_create_user.sql, as an admin user (ACCOUNTADMIN for the
   API integration). Pick ONE authentication option:
     Option A  OAuth with the Snowflake GitHub App  (recommended, no token to manage)
     Option B  Personal access token (PAT) stored in a Snowflake secret
   A public repo can also be connected without authentication, but then
   you can only pull: committing and pushing from the workspace needs A or B.

   The workspace itself is created in the Snowsight UI (step 3). The docs
   describe no SQL command for creating a Git workspace.

   Docs: https://docs.snowflake.com/en/user-guide/ui-snowsight/workspaces-git
         https://docs.snowflake.com/en/developer-guide/git/git-setting-up-public
         https://docs.snowflake.com/en/sql-reference/sql/create-api-integration

   Status: NOT YET RUN by Daan.
   ===================================================================== */


/* ---------------------------------------------------------------------
   1A. OPTION A: OAuth via the Snowflake GitHub App
       In step 3 you sign in to GitHub and authorize "Snowflake Computing"
       for this repository (read metadata, read and write code).
   --------------------------------------------------------------------- */
USE ROLE ACCOUNTADMIN;

CREATE OR REPLACE API INTEGRATION DASH_DEMO_GIT_OAUTH
  API_PROVIDER = git_https_api
  API_ALLOWED_PREFIXES = ('https://github.com/daanalytics/snowflake-dashboards-demo')
  API_USER_AUTHENTICATION = (TYPE = SNOWFLAKE_GITHUB_APP)
  ENABLED = TRUE
  COMMENT = 'Git workspace for the Snowflake Dashboards demo (OAuth, Snowflake GitHub App)';

GRANT USAGE ON INTEGRATION DASH_DEMO_GIT_OAUTH TO ROLE DASH_DEMO_ROLE;


/* ---------------------------------------------------------------------
   1B. OPTION B: personal access token
       Create a fine-grained PAT on GitHub (Settings > Developer settings >
       Fine-grained tokens): repository access = only snowflake-dashboards-demo,
       permissions Contents = Read and write, Metadata = Read-only.
       Short expiry is fine: it's a demo.
   --------------------------------------------------------------------- */
-- USE ROLE DASH_DEMO_ROLE;
-- CREATE SCHEMA IF NOT EXISTS DASH_DEMO_DB.GIT COMMENT = 'Git credentials for the demo workspace';
--
-- CREATE OR REPLACE SECRET DASH_DEMO_DB.GIT.GITHUB_PAT
--   TYPE = PASSWORD
--   USERNAME = 'daanalytics'
--   PASSWORD = '<fine_grained_personal_access_token>'
--   COMMENT = 'GitHub PAT for daanalytics/snowflake-dashboards-demo';
--
-- USE ROLE ACCOUNTADMIN;
-- CREATE OR REPLACE API INTEGRATION DASH_DEMO_GIT_PAT
--   API_PROVIDER = git_https_api
--   API_ALLOWED_PREFIXES = ('https://github.com/daanalytics/snowflake-dashboards-demo')
--   ALLOWED_AUTHENTICATION_SECRETS = (DASH_DEMO_DB.GIT.GITHUB_PAT)
--   ENABLED = TRUE
--   COMMENT = 'Git workspace for the Snowflake Dashboards demo (PAT)';
--
-- GRANT USAGE ON INTEGRATION DASH_DEMO_GIT_PAT TO ROLE DASH_DEMO_ROLE;


/* ---------------------------------------------------------------------
   2. Check
   --------------------------------------------------------------------- */
SHOW API INTEGRATIONS LIKE 'DASH_DEMO_GIT%';
SHOW GRANTS ON INTEGRATION DASH_DEMO_GIT_OAUTH;


/* ---------------------------------------------------------------------
   3. Create the Git workspace (Snowsight UI, as the demo user)
   ---------------------------------------------------------------------
   Log in as AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO with role DASH_DEMO_ROLE
   (your current role decides which integrations and secrets you can pick).

   a) Projects > Workspaces > Workspaces menu > From Git repository
   b) Repository URL : https://github.com/daanalytics/snowflake-dashboards-demo
      Workspace name : snowflake-dashboards-demo
      API integration: DASH_DEMO_GIT_OAUTH   (or DASH_DEMO_GIT_PAT)
      Authentication : OAuth2 > Sign in > Authorize "Snowflake Computing"
                       (or Personal access token > DASH_DEMO_DB.GIT.GITHUB_PAT)
   c) Create

   Or open this pre-filled link (replace <organization>/<account>):

   OAuth:
   https://app.snowflake.com/<organization>/<account>/#/workspaces?action=create_workspace_from_git_repo&remoteUrl=https%3A%2F%2Fgithub.com%2Fdaanalytics%2Fsnowflake-dashboards-demo&workspaceName=snowflake-dashboards-demo&apiIntegration=DASH_DEMO_GIT_OAUTH&authType=OAUTH

   PAT:
   https://app.snowflake.com/<organization>/<account>/#/workspaces?action=create_workspace_from_git_repo&remoteUrl=https%3A%2F%2Fgithub.com%2Fdaanalytics%2Fsnowflake-dashboards-demo&workspaceName=snowflake-dashboards-demo&apiIntegration=DASH_DEMO_GIT_PAT&authType=PAT&secretDatabase=DASH_DEMO_DB&secretSchema=GIT&secretName=GITHUB_PAT

   Notes
   - The repository must have at least one branch (main is fine).
   - A Git workspace belongs to the user who creates it and can't be shared.
   - Build the dashboard in this workspace, so the .dash file is versioned
     in Git. Don't rename or move it after publishing: that breaks the
     shared artifact's link to its source file.
   --------------------------------------------------------------------- */


/* ---------- Cleanup when the blog is done ----------
USE ROLE ACCOUNTADMIN;
DROP API INTEGRATION IF EXISTS DASH_DEMO_GIT_OAUTH;
DROP API INTEGRATION IF EXISTS DASH_DEMO_GIT_PAT;
-- The PAT secret is dropped with DASH_DEMO_DB (cleanup in 00_create_user.sql).
-- Also revoke the PAT or the GitHub App authorization on GitHub.
------------------------------------------------------ */

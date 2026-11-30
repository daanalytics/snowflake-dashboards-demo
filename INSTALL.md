# DaAnalytics Snowflake Dashboards demo: installation

Demo environment for a blog post about Snowflake Dashboards: a sales star schema with geo data (about 8 million order lines), a semantic view, optional map shapes (Europe and the Netherlands) and Cortex Code (CoCo) prompts to build the dashboard.

Status: the scripts have not been run yet. Ask Cortex Code to review each script before you run it.

## Files

| File | Required? | What it does |
|---|---|---|
| `00_create_user.sql` | Yes | Creates demo user `AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO`, role `DASH_DEMO_ROLE`, warehouse `DASH_DEMO_WH`, database `DASH_DEMO_DB` and schema `SALES`, plus Cortex Code access |
| `00_setup_git_workspace.sql` | Recommended | API integration (OAuth or PAT secret) to open the GitHub repo as a Git workspace in Snowsight |
| `01_setup_demo_data.sql` | Yes | Creates the star schema (~8M order lines), the empty map-shape tables and `V_SALES` |
| `02_validate.sql` | Yes | Reference numbers and checks for the five built-in sales stories |
| `03_semantic_view.sql` | Yes | Semantic view `SV_SALES` with metrics, YoY, AI instructions, plus test and reconciliation queries |
| `05_country_shapes_optional.sql` | Optional | Country outlines from Overture Maps (Marketplace) for the Europe maps |
| `06_nl_cbs_boundaries_optional.sql` | Optional | Dutch provinces, municipalities and coastline from CBS/PDOK, and customer-to-municipality mapping |
| `04_viewer_roles_optional.sql` | Optional | Viewer roles plus a Benelux row access policy (caller's-rights demo) |
| `COCO_PROMPTS.md` | Yes | Prompts 0–10 and 6b to paste into Cortex Code |
| `INSTALL.md` | – | This file |
| `README.md`, `LICENSE`, `.gitignore` | – | Repo files (MIT licence) |

## Before you start

- An admin user with USERADMIN, SYSADMIN, SECURITYADMIN and ACCOUNTADMIN for `00_create_user.sql`, and ACCOUNTADMIN once more for the PDOK integration in 06 (and the Marketplace grant in 05).
- All other scripts run as `DASH_DEMO_ROLE`: log in as the demo user, or use your admin user (SYSADMIN inherits `DASH_DEMO_ROLE`).
- Snowflake Dashboards, Cortex Code and CoWork enabled in your account (Dashboards is in preview).
- Script 04 needs Enterprise Edition or higher (row access policies).

## Installation

1. **Create the demo user.** As your admin user, replace `<initial_password>` in `00_create_user.sql` and run it. Log in once as `AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO` to set a new password (and enrol in MFA if your account requires it).
2. **Open the repo as a Git workspace.** As your admin user, run `00_setup_git_workspace.sql` (option A OAuth, or option B personal access token). Then log in as the demo user and create the workspace: Projects > Workspaces > From Git repository, URL `https://github.com/daanalytics/snowflake-dashboards-demo`, integration `DASH_DEMO_GIT_OAUTH` (or `DASH_DEMO_GIT_PAT`). The script also has a pre-filled link. Without a Git workspace you can still upload the files to a private workspace.
3. **Run the setup script.** As the demo user, open `01_setup_demo_data.sql` in the workspace and run all of it. It takes a few minutes on the MEDIUM warehouse, then sizes it down to SMALL.
4. **Run `02_validate.sql`.** Save the results, because you'll paste them into Prompt 8.
5. **Run `03_semantic_view.sql`.** Test query 6 at the end must show a difference of 0 for every region.
6. **Optional, Europe maps: `05_country_shapes_optional.sql`.**
   - First get the free CARTO "Overture Maps Divisions" listing from the Snowflake Marketplace.
   - As ACCOUNTADMIN, grant `IMPORTED PRIVILEGES` on that database to `DASH_DEMO_ROLE` (step 0 in the script).
   - Then replace the `<OVERTURE_DIVISIONS_DB>` placeholder with the real database name.
7. **Optional, Netherlands maps: `06_nl_cbs_boundaries_optional.sql`.** Run section by section, not all at once:
   - **Path A (GeoPackage):** download the CBS Wijk- en buurtkaart and upload the `.gpkg` to stage `GEO_STAGE`. Snowsight accepts up to 250 MB per file; for larger files use the Snowflake CLI:
     ```
     snow sql -q "PUT file:///path/to/wijkenbuurten_2025.gpkg @DASH_DEMO_DB.SALES.GEO_STAGE AUTO_COMPRESS=FALSE OVERWRITE=TRUE"
     ```
     Run CALL A1 to list the layers, then A2 and A3.
   - **Path B (PDOK API):** run B1 as your admin user (switches to ACCOUNTADMIN for the integration and grants it to `DASH_DEMO_ROLE`), then B2 to B4.
   - Then set `NL_SOURCE` to the source you loaded (`CBS_GPKG`, `PDOK_API` or `PDOK_API_WB`) and run steps C, D and E.
   - Step F (polygon ring fix) is only needed if a map tile fills the whole canvas instead of the area.
8. **Optional, roles: `04_viewer_roles_optional.sql`.** Run it as your admin user and replace `<your_user>` with your own user name. Run it last, because re-running 01 recreates `FACT_SALES` and `V_SALES`, which removes the row access policy and the grants.
9. **Build the dashboard with CoCo.** Logged in as the demo user, in the Git workspace, choose Create > Dashboard (or type `/dashboard`). Paste the prompts from `COCO_PROMPTS.md` one at a time and check each result before the next. Run Prompt 6 before 6b, so you already know whether Vega-Lite maps render. Commit and push the `.dash` file from the workspace to keep the dashboard versioned; don't rename or move it after publishing, because that breaks the shared artifact's link.

## Re-running the setup script

If you run `01_setup_demo_data.sql` again later, also run 03, then steps C and D of 06 (and 05 if used), and 04 again afterwards. The shape tables survive a re-run, but the view, the semantic view's base tables, the row access policy and the grants don't.

## Things to check before running

- `05`: the Overture listing's database, table and column names are placeholders.
- `06`: the PDOK collection `provincie_gegeneraliseerd` is assumed; check the list at https://api.pdok.nl/cbs/gebiedsindelingen/ogc/v1/collections. GeoPackage layer names come from list mode (CALL A1).
- `06` Path A only: the Wijk- en buurtkaart has no province layer, so load provinces via the PDOK call or the CBS gebiedsindelingen GeoPackage.

## Attribution

- CBS boundaries via PDOK: CC-BY 4.0. Credit "Bron: CBS / PDOK" under map tiles and in the blog.
- Overture Maps data: check the licence and attribution requirements of the Divisions theme at https://docs.overturemaps.org.

## Cleanup

When the blog is done, first run the cleanup block at the bottom of `04_viewer_roles_optional.sql` (policy and viewer roles), then the one in `00_create_user.sql` (database, warehouse, demo user and `DASH_DEMO_ROLE`). The PDOK integration has its own drop statement at the bottom of `06_nl_cbs_boundaries_optional.sql`, the Git integrations at the bottom of `00_setup_git_workspace.sql` (also revoke the PAT or GitHub App authorization on GitHub).

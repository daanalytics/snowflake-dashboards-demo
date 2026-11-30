# Snowflake Dashboards demo

Demo environment for a [DaAnalytics](https://daanalytics.nl) blog post about [Snowflake Dashboards](https://docs.snowflake.com/en/user-guide/snowflake-dashboards): a sales star schema with geo data (about 8 million order lines across 79 European cities), a semantic view, optional map shapes for Europe and the Netherlands, and Cortex Code (CoCo) prompts to build the dashboard.

All sales data is synthetic. Brands and stores are invented.

## Contents

| File | What it does |
|---|---|
| `00_create_user.sql` | Demo user, `DASH_DEMO_ROLE`, `DASH_DEMO_WH`, `DASH_DEMO_DB.SALES` |
| `00_setup_git_workspace.sql` | API integration (and optional PAT secret) to open this repo as a Git workspace in Snowsight |
| `01_setup_demo_data.sql` | Star schema, ~8M order lines, `V_SALES` |
| `02_validate.sql` | Reference numbers and story checks |
| `03_semantic_view.sql` | Semantic view `SV_SALES` |
| `04_viewer_roles_optional.sql` | Viewer roles and a row access policy (caller's rights demo) |
| `05_country_shapes_optional.sql` | Country outlines from Overture Maps (Snowflake Marketplace) |
| `06_nl_cbs_boundaries_optional.sql` | Dutch provinces and municipalities from CBS/PDOK (GeoPackage or API) |
| `COCO_PROMPTS.md` | Prompts to build the dashboard with Cortex Code |
| `INSTALL.md` | Step-by-step installation |

## Quick start

See [INSTALL.md](INSTALL.md). In short: run `00_create_user.sql` and `00_setup_git_workspace.sql` as an admin, open this repo as a Git workspace in Snowsight as the demo user, run `01` to `03`, then build the dashboard with the prompts in `COCO_PROMPTS.md`.

Snowflake Dashboards is in preview. The scripts are a demo, not production code. Review them (or ask Cortex Code to) before running.

## Attribution

- Dutch boundaries: CBS via PDOK, [CC-BY 4.0](https://creativecommons.org/licenses/by/4.0/deed.nl).
- Country boundaries: [Overture Maps Foundation](https://docs.overturemaps.org), via CARTO on the Snowflake Marketplace.

## License

[MIT](LICENSE). I'm a Snowflake Data Superhero. Opinions are my own.

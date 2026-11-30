# Cortex Code prompts: DaAnalytics Sales Explorer (Snowflake Dashboards)

Feed these to Cortex Code (CoCo) in Snowsight Workspaces, **one prompt at a time**, and check the result before the next one. That follows the approach of Snowflake's own Dashboards quickstart: small steps, validate each step, and ask CoCo to check support before building something.

**Before you start**

- `01_setup_demo_data.sql`, `02_validate.sql` and `03_semantic_view.sql` have run, for map levels B and C also `05_country_shapes_optional.sql`, and for Prompt 6b `06_nl_cbs_boundaries_optional.sql`. Keep the results of `02_validate.sql` at hand.
- `SV_SALES` is the semantic view: it holds the metric definitions. `V_SALES` is the physical view the tiles query.
- Log in as `AWS_USW_DAANALYTICS_BLOG_DASHBOARD_DEMO` and run CoCo with role `DASH_DEMO_ROLE` and warehouse `DASH_DEMO_WH` (the user's defaults).
- Start in Workspaces with **Create > Dashboard**, or type `/dashboard` in CoCo.

**Two facts from the docs that shape these prompts**

1. Chart actions (cross-filtering) only work between tiles that query the **same table or view**. So every tile uses `DASH_DEMO_DB.SALES.V_SALES`.
2. The docs say geospatial **map chart types are not supported**. But the charts are Vega-Lite, which has its own map features (projection, geoshape). Prompt 6 tests whether those render in a tile, using only data inside Snowflake.

---

## Prompt 0: context check (no building yet)

```
/dashboard
I want to build a sales dashboard. Do not create anything yet.
The business definitions live in the semantic view DASH_DEMO_DB.SALES.SV_SALES.
The tiles will query DASH_DEMO_DB.SALES.V_SALES (one wide view, so chart actions work).
First explore both and tell me:
- the grain of V_SALES
- the metrics in SV_SALES and how each one translates to SQL on V_SALES columns
  (net_revenue, gross_margin_pct, orders, avg_order_value, return_rate_pct,
  avg_discount_pct, yoy_net_revenue_pct)
- the hierarchies you see (geography, product, time)
- which columns hold latitude/longitude
Every tile must calculate a metric exactly as SV_SALES defines it.
Data runs from 2024-01-01 to 2026-10-31. All amounts are EUR.
```

## Prompt 1: dashboard, tabs and filters

```
Create a dashboard called "DaAnalytics Sales Explorer" with four tabs:
Overview, Geography, Products, Customers & Channels. Overview is the default tab.

All tiles must query DASH_DEMO_DB.SALES.V_SALES so chart actions work across tiles.

Add these dashboard filters and wire them into every tile with {{ filter('...') }}:
- order_date: date range on ORDER_DATE, default 2025-11-01 to 2026-10-31
- location: cascading filter SALES_REGION > COUNTRY_NAME > CITY
- category: multi-select on CATEGORY
- channel: multi-select on CHANNEL
- segment: multi-select on SEGMENT
Show me the filter definitions, then validate the dashboard file.
```

## Prompt 2: Overview tab

```
On the Overview tab add:
1. A row of scorecards: Net revenue, Gross margin %, Orders, Average order value, Return rate %.
2. A line chart "Net revenue by month" on MONTH_START, with the same months of the previous
   year as a second, lighter line so seasonality and growth are visible.
3. A bar chart "Net revenue by sales region", sorted descending.
4. A heatmap "Net revenue by weekday and month" (DAY_NAME ordered by DAY_OF_WEEK_ISO, YEAR_MONTH).
5. A small markdown tile at the top explaining in two sentences what the dashboard shows
   and that bars can be clicked to filter and drill.
Validate the file and run every tile once.
```

## Prompt 3: drill-down hierarchies

```
Add three dashboard hierarchies:
- geo: SALES_REGION > COUNTRY_NAME > PROVINCE > CITY
- product: CATEGORY > SUBCATEGORY > BRAND > PRODUCT_NAME
- time: YEAR_NUM > YEAR_QUARTER > YEAR_MONTH

Then:
- Change "Net revenue by sales region" on Overview into a drill-down bar chart on the geo hierarchy.
- On the Products tab add a drill-down bar chart "Net revenue and margin % by product" on the
  product hierarchy, and a hierarchy table on the same hierarchy with Net revenue, Gross margin %,
  Average discount %, Return rate % and Orders.
- On the Overview tab add a drill-down bar chart "Net revenue by period" on the time hierarchy.

Every tile that uses {{ hierarchy_key('x') }} must also use {{ hierarchy_rows('x') }} and
return LEVEL_KEY and LEVEL_LABEL. Validate, then check that the totals at each level of the
geo hierarchy add up to the same number.
```

## Prompt 4: chart actions (cross-filtering)

```
First tell me which of these chart actions are supported in this dashboard. Do not substitute
custom JavaScript for anything that is not supported; just tell me.
1. Clicking a bar in "Net revenue by sales region" filters all other tiles on that region.
2. Brushing a range of months on "Net revenue by month" filters the other tiles to those months.
3. Clicking a cell in the weekday x month heatmap filters on that weekday and month.
4. Clicking a category bar on the Products tab highlights (not filters) that category in the
   other Products tiles.
Then implement the supported ones. The source chart must stay fully visible after a click.
```

## Prompt 5: Geography tab (without a map)

```
On the Geography tab add:
1. A drill-down bar chart on the geo hierarchy with Net revenue and Gross margin % (as a
   second measure or colour).
2. A heatmap "Net revenue growth by country and quarter": COUNTRY_NAME vs YEAR_QUARTER,
   colour = Net revenue.
3. A table "Top 25 cities" with SALES_REGION, COUNTRY_NAME, CITY, Net revenue, YoY growth %,
   Gross margin %, Orders, Return rate %.
4. A bar chart "Store vs online by country": Net revenue per COUNTRY_NAME split by CHANNEL (stacked).
```

## Prompt 6: maps with plain Vega-Lite

Dashboard charts are Vega-Lite specs, and Vega-Lite can draw maps itself: a `projection` plus `longitude`/`latitude` encodings for points, and the `geoshape` mark for areas. The docs say map chart *types* are not supported, which most likely refers to the built-in chart types in the tile editor. Whether a custom Vega-Lite spec with a projection renders is exactly what this prompt tests.

Three levels, from most to least likely to work. Level A needs no extra data. Levels B and C need `05_country_shapes_optional.sql` (country outlines from Overture Maps via the Snowflake Marketplace, exposed as `V_SALES.COUNTRY_GEOJSON`).

```
Dashboard charts are Vega-Lite. I want to test whether Vega-Lite map features work in a
chart tile. Rules: all data comes from DASH_DEMO_DB.SALES.V_SALES (no external URLs, no
vega-datasets TopoJSON, no custom JavaScript), and every map tile keeps the dashboard
filters. Before building, tell me whether a custom Vega-Lite spec with a "projection" is
accepted in a chart tile. Then build these on the Geography tab, one at a time, and tell
me after each whether it rendered:

A. "Where we sell: revenue by city" - point map.
   One row per CITY: CITY_LONGITUDE, CITY_LATITUDE, Net revenue, Gross margin %.
   Vega-Lite: mark circle, projection type mercator (fitted to the data),
   encoding longitude = CITY_LONGITUDE, latitude = CITY_LATITUDE,
   size = Net revenue, color = Gross margin % (diverging, 0 in the middle),
   tooltip = CITY, COUNTRY_NAME, Net revenue, Gross margin %.

B. "Net revenue by country" - choropleth.
   One row per COUNTRY_CODE with ANY_VALUE(COUNTRY_GEOJSON), Net revenue and YoY %.
   Vega-Lite: mark geoshape, shape = {"field": "COUNTRY_GEOJSON", "type": "geojson"},
   color = Net revenue, same projection as A, tooltip = COUNTRY_NAME, Net revenue, YoY %.
   If the OBJECT column arrives as a string and does not render, try COUNTRY_GEOJSON_TEXT
   and tell me how the tile passes OBJECT columns to Vega-Lite.

C. "Revenue map" - layered: B's country shapes in light grey as the base layer, A's city
   bubbles on top. One SQL query: UNION ALL of country rows and city rows with a ROW_TYPE
   column ('country' / 'city'), and a filter transform per layer. Shared projection.

For every level that renders, check:
- do the order_date, location, category, channel and segment filters update the map?
- can clicking a bubble or country act as a chart action (filter the other Geography tiles
  on CITY or COUNTRY_NAME)?
- does the geo hierarchy drill-down work on it, or not (say so)?
If something is not supported, stop and report it instead of working around it.
```

## Prompt 6b: Netherlands map with CBS boundaries

Needs `06_nl_cbs_boundaries_optional.sql` (CBS provinces and municipalities via GeoPackage upload or the PDOK API). `V_SALES` then has `NL_PROVINCIE_*` and `NL_GEMEENTE_*` columns, including GeoJSON shapes in WGS84. Run it after Prompt 6, so you already know whether `geoshape` renders.

```
Add a tab "Nederland". All tiles query DASH_DEMO_DB.SALES.V_SALES with COUNTRY_CODE = 'NL'
and keep the dashboard filters (order_date, category, channel, segment).
Rules as before: no external URLs, no custom JavaScript, report what is not supported.
Add the source line "Bron grenzen: CBS / PDOK (CC-BY 4.0)" as a markdown tile under the maps.

1. Add a hierarchy nl_geo: NL_PROVINCIE_NAAM > NL_GEMEENTE_NAAM
   (keys NL_PROVINCIE_CODE and NL_GEMEENTE_CODE).

2. "Omzet per provincie" - choropleth.
   One row per NL_PROVINCIE_CODE with NL_PROVINCIE_NAAM, ANY_VALUE(NL_PROVINCIE_GEOJSON),
   Net revenue, Gross margin %, YoY %.
   Vega-Lite: mark geoshape, shape = {"field": "NL_PROVINCIE_GEOJSON", "type": "geojson"},
   color = Net revenue (sequential), projection mercator fitted to the Netherlands,
   tooltip = province, Net revenue, Gross margin %, YoY %.

3. "Omzet per gemeente" - choropleth on NL_GEMEENTE_GEOJSON, same encodings.
   Clicking a province in tile 2 should filter this tile to that province (chart action).
   If chart actions are supported on map tiles, also try the nl_geo drill-down instead.

4. Customers only live around 16 cities, so most municipalities have no sales. Try a
   background layer with ALL municipalities in light grey, from
   DASH_DEMO_DB.SALES.NL_AREA_SHAPE (LEVEL = 'gemeente'), under the revenue layer of tile 3.
   Tell me whether a tile that also reads NL_AREA_SHAPE can still take part in chart actions.
   If not, keep tile 3 without background and tell me.

5. A table "Top 20 gemeenten": NL_PROVINCIE_NAAM, NL_GEMEENTE_NAAM, Net revenue, YoY %,
   Orders, Average order value, Return rate %, cross-filtered by tiles 2 and 3.

Checks after each map tile:
- Does it render at all? If the shape fills the whole canvas instead of the area, the
  polygon ring orientation is wrong for d3-geo: tell me, I will run STEP F of
  06_nl_cbs_boundaries_optional.sql and you test again.
- Does the coastline look right (no IJsselmeer or Wadden Sea filled in)? That depends on
  which source I loaded; just report what you see.
- How long does the tile take to load? Report the size of the GeoJSON per tile.
- Does the sum of the municipality tile equal the province tile and the NL total in Overview?
```

## Prompt 7: customers and channels

```
On the Customers & Channels tab add:
1. Stacked bar "Net revenue by channel per month" (CHANNEL, MONTH_START).
2. Bar chart "Average order value by segment and loyalty tier".
3. Heatmap "Return rate % by category and channel".
4. Bar chart "Net revenue by age band".
Wire the filters and make tiles 1 and 3 cross-filter each other on CHANNEL if supported.
```

## Prompt 8: validate against reference numbers and publish

```
Validate the whole dashboard. Compare the tile values for the default period with these
reference numbers from my own SQL and list any differences:
<paste the results of query 3 (last 12 months) and query 2 (per year) from 02_validate.sql>

Then check that these stories are findable by drilling and clicking, and tell me the click path:
- Germany > Electronics dips in May and June 2026
- Nordics has the highest YoY growth in 2025
- Spain's gross margin drops from 2026-Q3 onward
- Benelux Electronics margin is negative in Black Friday week 2025

Finally create an artifact for the dashboard and share it with roles DASH_DEMO_VIEWER and
DASH_DEMO_BENELUX.
```

---

## Prompt 9 (experiment): tiles on the semantic view

The docs say CoCo can write tile SQL against a semantic view. What they don't say is whether filters, hierarchies and chart actions behave the same on `SV_SALES` as on `V_SALES`. Test it on a separate tab, it's good blog material either way.

```
Add a tab "Semantic view test". Build the same three tiles as on Overview
(scorecards for net_revenue, gross_margin_pct, orders, avg_order_value; the monthly
net revenue line; net revenue by sales region), but query DASH_DEMO_DB.SALES.SV_SALES
instead of V_SALES, using SEMANTIC_VIEW(...) or the FROM SV_SALES ... AGG() form.
Also add a line chart of net_revenue and net_revenue_ly by month with yoy_net_revenue_pct
in the tooltip.
Then tell me:
1. Do the order_date, location, category and segment filters work on these tiles?
2. Does the geo hierarchy drill-down work on them?
3. Can these tiles take part in chart actions, with each other and with the V_SALES tiles?
4. Do the numbers match the Overview tab?
Do not substitute custom JavaScript for anything unsupported; just report it.
```

## Prompt 10 (CoWork): follow-up questions

After sharing, open the artifact in CoWork as `DASH_DEMO_VIEWER` and ask, for example:

- "Which country had the highest YoY revenue growth in 2025?"
- "Why did Electronics revenue in Germany drop in May 2026?"
- "Show gross margin % per region for Black Friday week 2025."

Then repeat one question as `DASH_DEMO_BENELUX`. Note whether CoWork uses `SV_SALES`, and whether the answer respects the row access policy.

## What to capture for the blog

- Screenshot after Prompt 2 (first version) and after Prompt 4 (cross-filter banner visible).
- GIF of a drill path: Overview region bar > DACH > Germany, then Products > Electronics.
- Result of Prompt 6: screenshots of each map level that rendered, and the exact Vega-Lite spec CoCo used (blog code sample).
- Prompt 6b: province and municipality maps, GPKG vs PDOK API (coastline with/without water split), load times.
- Same artifact opened as `DASH_DEMO_VIEWER` and as `DASH_DEMO_BENELUX` (caller's rights).
- Number of prompts and corrections CoCo needed, and anything it got wrong in Prompt 8.
- Prompt 9 results: what works on a semantic view versus the wide view.

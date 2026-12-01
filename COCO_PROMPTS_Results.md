# Building "DaAnalytics Sales Explorer" with Cortex Code: what worked and what didn't

A log of building a Snowflake dashboard (`DaAnalytics_Sales_Explorer.dash`) prompt by prompt with Cortex Code (CoCo) in Snowsight Workspaces, written as blog source material.
Data: fictional European retailer, 2024-01-01 to 2026-10-31, EUR.
Sources:
- `DASH_DEMO_DB.SALES.V_SALES`: one wide view that every tile queries.
- `DASH_DEMO_DB.SALES.SV_SALES`: the semantic view, used as the source of the metric definitions.

Legend: ✅ worked · ⚠️ worked with a caveat or workaround · ❌ did not work / not supported

---

## End result

- **4 tabs, 29 tiles:** Overview, Geography, Products, Customers & Channels.
- **Data source:** every tile queries `V_SALES`. Every metric uses the exact `SV_SALES` formula.
- **Filters (5 dashboard filters + 2 chart-only filters):**
  - `order_date`, a date range with default 2025-11-01 to 2026-10-31.
  - `location`, a cascading filter: Sales Region > Country > City.
  - `category`, `channel` and `segment`, all multi-select.
  - Two chart-only filters that chart clicks and drags set.
- **Hierarchies:** `geo`, `product`, `time`, plus the hierarchy behind the cascading filter.
- **Drill-down charts:** period (year > quarter > month), product, geography.
- **Expandable table:** product.
- **Validation:** passes `cortex dashboard validate --strict`.
- **Numbers:** they match the reference queries in `02_validate.sql` exactly: per-year KPIs and the last-12-months KPIs.

---

## 1. Exploration and metric definitions ✅

**Prompt:** explore `V_SALES` and `SV_SALES`. Report the grain, how each metric translates to SQL, the hierarchies, and the lat/long columns. Don't build anything yet.

**What worked:**
- **Inspection:** CoCo ran `DESCRIBE VIEW` and `DESCRIBE SEMANTIC VIEW`, plus one sanity query.
- **Grain:** one row per order line. `SALES_LINE_ID` is unique; there are about 2.1 lines per order.
- **Totals check:** V_SALES totals equal SV_SALES totals: net revenue €1,162,918,633 and 3,697,455 orders.
- **Metric translation:** every SV metric was translated to plain SQL on V_SALES:

  | Metric | SQL on V_SALES |
  |---|---|
  | net_revenue | `SUM(NET_AMOUNT)` |
  | gross_margin_pct | `DIV0(SUM(MARGIN_AMOUNT), SUM(NET_AMOUNT)) * 100` |
  | orders | `COUNT(DISTINCT ORDER_ID)` |
  | avg_order_value | `DIV0(SUM(NET_AMOUNT), COUNT(DISTINCT ORDER_ID))` |
  | return_rate_pct | `DIV0(SUM(RETURNED_AMOUNT), SUM(NET_AMOUNT)) * 100` |
  | avg_discount_pct | `DIV0(SUM(DISCOUNT_AMOUNT), SUM(GROSS_AMOUNT)) * 100`, weighted (not `AVG(DISCOUNT_PCT)`) |
  | yoy_net_revenue_pct | Last year = rows where `DATEADD(year, 1, ORDER_DATE)` falls in the current period, the same shift SV_SALES uses through `V_FACT_SALES_LY` |

- **Rules carried over from SV_SALES's instructions:**
  - 2026 is a partial year.
  - YoY must not be split by CHANNEL.
  - Percentages are already ×100.

**Blog takeaway:** keeping the semantic view as the *definition source* and a wide view as the *query source* worked well. CoCo stuck to the formulas in every later prompt.

---

## 2. Tabs and filters ✅

**Prompt:** four tabs, Overview as the default, and five dashboard filters wired into every tile.

**What worked:**
- **Filters:**
  - Date range: `range` filter with a fixed default `["2025-11-01","2026-10-31"]`.
  - Category, channel, segment: `multi_select` with static values, read from the data first.
  - Location: a cascading group. It uses a hierarchy, a member datasource with `hierarchy_key` / `hierarchy_rows`, and `{{ filter('location') }}` in every tile.
- **Starter tiles:** CoCo proposed a starter set per tab, because the prompt didn't list tiles.
- **Validation:** passed on the first try.

**Notes:**
- **Plan Mode:** CoCo first presented a plan for approval before writing anything. This happened on every bigger change and is useful for a blog walkthrough.
- **Dropdown values:** they were read from the data before being put into static filter options.

---

## 3. Overview tab: scorecards, prior-year line, region bar, heatmap, intro ✅ / ⚠️

**What worked:**
- **Scorecards:** five of them. CoCo removed its earlier "Avg discount %" card to match the requested list, and said so.
- **"Net revenue by month" with a lighter previous-year line:** one query with `UNION ALL`. The previous year uses the two-argument filter form `{{ filter('order_date', 'DATEADD(year, 1, ORDER_DATE)') }}`, which is exactly the SV_SALES last-year definition.
- **Heatmap:** weekday × month, with `DAY_NAME` sorted by `DAY_OF_WEEK_ISO`.
- **Intro text:** a markdown tile.
- **Query check:** every tile query was run once against Snowflake (row counts reported).

⚠️ **Caveat:** "bars can be clicked to filter and drill" was first built as a drill on the region bar, where follower tiles narrow with the drill. This later conflicted with a pure click-to-filter; see §5.

---

## 4. Hierarchies and drill-downs ✅ / ⚠️

**Prompt:** add the `geo`, `product` and `time` hierarchies, drill-down bars, and a hierarchy table.

**What worked:**
- **Hierarchies:**
  - `geo`: SALES_REGION > COUNTRY_NAME > PROVINCE > CITY.
  - `product`: CATEGORY > SUBCATEGORY > BRAND > PRODUCT_NAME.
  - `time`: YEAR_NUM > YEAR_QUARTER > YEAR_MONTH.
- **Drill charts:** drillable bar charts (`drill_down`, `drill_up`, `set_hierarchy_level`), plus an expandable product table with a `LEVEL_LABEL` column.
- **Geo totals:** they add up exactly at every level: region = country = province = city = €465,496,788.18 (default period).

**Problems found and how they were solved:**
- ⚠️ **Name clash:** the cascading location filter already used a hierarchy with id `geo`.
  - **Fix:** rename that 3-level hierarchy to `location_levels`. The filter ids stay the same, and the new 4-level `geo` is used for drills.
- ⚠️ **BRAND isn't unique:** there are 8 brands but 148 subcategory+brand pairs. Keyed on the name alone, a brand would merge across subcategories.
  - **Fix:** key the brand level on `SUBCATEGORY || ' | ' || BRAND` and display `BRAND`.
- **Time keys:** `YEAR_QUARTER` / `YEAR_MONTH` were checked to be unique across years (`2025-Q1`, `2025-11`), so they are safe as keys.

---

## 5. Chart actions (cross-filter, brush, highlight) ✅ / ⚠️ / ❌

**Prompt:** four chart actions, with the rule that the source chart stays fully visible after a click.

| Action | Result |
|---|---|
| Click a region bar → filter **all** tiles on all tabs | ✅ after a trade-off (below) |
| Brush months on the line chart → filter other tiles | ✅ chart-only `range` DATE filter on `MONTH_START` |
| Click a heatmap cell → filter on weekday **and** month | ✅ chart-only **composite** filter (`DAY_NAME`, `YEAR_MONTH`), so the pair stays together |
| Click a category → **highlight** (not filter) in other Products tiles | ⚠️ `set_selection` only works where the target returns a `CATEGORY` column. It worked on the subcategory chart, but not on the drill chart or product tree, which only return `LEVEL_KEY` / `LEVEL_LABEL` |

**Trade-off: drill and click-to-filter on one chart**
- **Problem:** on a drillable bar, every click also drills, so the source chart changes and isn't "fully visible".
- **Choice given:** keep the drill, or make the bar plain with a cross-filter.
- **Chosen (option A):** the region bar became a plain bar again.
  - A click sets the Sales Region level of the location filter on the root scope, so every tile on every tab responds.
  - The source excludes its own region level from its own SQL, so it never filters itself.

**Scope design that worked:** a chain of scopes: month brush > heatmap cell > followers.
- Each source writes to a scope it is *not* in, so the clicked chart stays fully visible.

**Blog takeaway:** "filter vs. highlight vs. drill" is a real design choice per chart. CoCo flagged the conflict instead of quietly picking one.

---

## 6. Geography tab ✅ / ⚠️

**What worked:**
- **Geo drill:** a drill bar where the bar is net revenue and the colour is gross margin %.
- **Stacked channel-by-country bar.**
- **Country × quarter heatmap.**
- **"Top 25 cities" table with YoY %:**
  - Computed as current period vs. last year with two CTEs.
  - Cross-checked against `SEMANTIC_VIEW(... yoy_net_revenue_pct ...)` for all 25 cities: zero difference.

**Flagged by CoCo:**
- ⚠️ **Heatmap title vs. colour:** the heatmap was titled "growth" but coloured by net revenue, as requested. CoCo built it as specified and offered QoQ/YoY colouring.
- ⚠️ **SV_SALES rule:** YoY may not be split by CHANNEL. With the Channel filter set, both years use only that channel. This is documented in the tile description.

---

## 7. Maps in Vega-Lite ⚠️ / ❌ (the most interesting part for the blog)

Dashboard chart tiles are Vega-Lite specs. The question was whether Vega-Lite's own map features work in a custom spec.

### Level A: point map (projection + longitude/latitude) ✅ renders
- **Spec:** `mark: circle`, `projection: {type: mercator}`, `longitude` / `latitude` encodings, size = net revenue, colour = gross margin %.
- **Guidance vs. result:** the dashboard authoring guidance lists projections as unsupported, but the validator accepted the spec and **the tile rendered**. Europe's shape was recognisable from the city bubbles, with no basemap.
- ⚠️ **Side note:** a diverging colour scale with `domainMid: 0` made every bubble the same colour. Margins only range from 34.7% to 37.6%, so the scale needs a data-driven domain.
- CoCo stopped before building further and asked for a screenshot. It has no way to observe rendering itself.

### Level B / 6b: choropleth (`geoshape` + GeoJSON from SQL) ❌ does not render
- **Test:** the Netherlands province map `Omzet per provincie`, using CBS/PDOK province shapes from `NL_PROVINCIE_GEOJSON`.
- **Data checks first:**
  - 11 provinces and about 135 KB of GeoJSON.
  - Valid Polygon / MultiPolygon in WGS84.
  - No areas implausible enough to suggest wrong ring orientation.
- **Attempt 1: GeoJSON as an `OBJECT` column.** Only the colour legend rendered, with the correct revenue range (so the data arrived). No shapes.
- **Attempt 2: GeoJSON as text** (`TO_JSON(...)`, column type VARCHAR). Same result: legend only.
- **Diagnosis:**
  - It is **not** a ring-orientation problem: wrong winding fills the whole canvas, but here nothing was drawn.
  - The shape field likely isn't received as a GeoJSON object. A Vega-Lite spec can't parse a JSON string into an object without custom code, and custom JavaScript was out of scope.
- **Conclusion:** `geoshape` with SQL-sourced GeoJSON does not work in a dashboard chart tile.
  - Level C (layered country + city map) was not built.
  - The municipality map, grey background layer and chart actions on map tiles were not built.
- **What did work:** the province figures added up to the NL total in Overview (€96,546,690.57).
- **Clean-up:** both test map tiles and the Nederland tab were removed before publishing.

**Blog takeaway:** point maps work; area maps don't. The validator accepting a spec does **not** mean it renders. Always look at the preview.

---

## 8. Customers & Channels tab ✅ / ❌ → ⚠️

**What worked:** four new tiles:
- A stacked net revenue bar by channel per month.
- A grouped AOV bar by segment × loyalty tier (`xOffset`).
- A return-rate heatmap by category × channel.
- A net revenue bar by age band.

**What broke the whole dashboard ❌:**
- **The setup:** a **two-way** CHANNEL cross-filter between the stacked bar and the heatmap. Each tile sat in the scope the other wrote to, which makes a loop.
- **The result:** the validator accepted it, but Snowsight showed **"This dashboard failed to render"** for the whole dashboard, not just the two tiles.
- **How it was found:**
  1. Remove only the interactions and scopes, keeping the tiles → it renders. So the two-way loop was the cause.
  2. Add **one direction** only (stacked bar → heatmap) → it renders and works.
- **Final state:** one-way cross-filter.

**Blog takeaway:** two tiles filtering each other on the same filter (mutual cross-filter) broke rendering for the whole dashboard. One-way chains are fine. Build interactions step by step and preview after each one.

---

## 9. Final validation against reference SQL ✅

`02_validate.sql` queries 2 (per year) and 3 (last 12 months) versus the tile formulas:

| Period | Net revenue | Orders | GM % | AOV | Return % | Match |
|---|---|---|---|---|---|---|
| L12M | 465,496,788 | 1,480,651 | 36.9 | 314.39 | 6.5 | ✅ |
| 2024 | 382,387,302 | 1,204,726 | 37.0 | 317.41 | 6.6 | ✅ |
| 2025 | 437,022,482 | 1,376,737 | 36.9 | 317.43 | 6.5 | ✅ |
| 2026 | 343,508,849 | 1,115,992 | 37.5 | 307.81 | 6.5 | ✅ |

---

## 10. Story findability (drill and click paths)

| Story | In data | Findable on the dashboard | Click path |
|---|---|---|---|
| Germany > Electronics dips in May–Jun 2026 | ✅ €2.6M/month → €1.36M / €1.31M | ✅ | Category = Electronics. Click **DACH** on the Overview region bar. Country = Germany (filter bar). The monthly line drops below the previous-year line, or drill the period bar 2026 > Q2 |
| Nordics has the highest YoY growth in 2025 | ✅ +100.1% vs ~+11% elsewhere | ⚠️ partly | Order Date = 2025. Click **Nordics**. The line is about 2× the previous-year line. There is no ranked YoY-by-region tile, so "highest" means clicking each region |
| Spain's gross margin drops from 2026-Q3 | ✅ 36–39% → 29.0% (Q3), 31.8% (Q4) | ⚠️ manual | Country = Spain. Compare the GM % scorecard for Q2 vs Q3 via the date filter. No tile shows margin over time |
| Benelux Electronics margin negative in Black Friday week 2025 | ✅ −€112,256 (all other regions positive) | ✅ | Order Date = 2025-11-24 to 2025-12-01, Category = Electronics, click **Benelux**. The GM % scorecard is negative |

**Gaps to fix for the blog demo:**
- A region YoY % bar.
- A gross margin % by quarter line, or margin as a second measure in the period drill.
- No click can select a week: brush and heatmap work at month level.

---

## 11. Publishing ⚠️

- **Not from CoCo:** CoCo cannot publish a **dashboard** artifact. Its publish tool is for HTML reports only.
- **Snowflake docs:** dashboard artifacts are published and shared from Workspaces: **Publish artifact** > add roles > Can view > Create.
- **Roles:** `DASH_DEMO_VIEWER` and `DASH_DEMO_BENELUX`.
- **Requirements:**
  - The publishing role needs `MANAGE ACCESS ON DASHBOARD ARTIFACTS`.
  - Viewer roles need SELECT on the source data.

---

## Summary: lessons for the blog

1. **A semantic view as the definition source, a wide view as the query source.** Exact metric parity is checked against `SEMANTIC_VIEW(...)` and reference SQL.
2. **Plan first, then build.** Every bigger change was presented as a plan and approved before any file was touched.
3. **The validator is necessary but not sufficient.** Three things passed validation but failed in the preview: the geoshape map (twice) and the mutual cross-filter.
4. **One gesture, one purpose.** A drillable chart can't also be a non-moving click-to-filter source.
5. **Highlight needs the column.** `set_selection` only dims marks in targets that return the selected column.
6. **Maps:** points with a projection ✅; `geoshape` choropleths with SQL GeoJSON ❌.
7. **Interactions:** one-way chains ✅; two tiles that filter each other ❌, which broke the entire dashboard.
8. **Data quality checks before modelling:** for example, non-unique brand names and the `geo` id clash. Both were caught and handled before they caused wrong numbers.

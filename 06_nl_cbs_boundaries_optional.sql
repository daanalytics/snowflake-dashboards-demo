/* =====================================================================
   DaAnalytics | Snowflake Dashboards demo: Dutch CBS boundaries (optional)
   ---------------------------------------------------------------------
   Adds provinces, municipalities (gemeenten) and the Dutch land outline
   (coastline) from CBS, maps Dutch customers to their municipality by
   point-in-polygon, and exposes everything in V_SALES:
     NL_PROVINCIE_CODE/NAAM, NL_GEMEENTE_CODE/NAAM,
     NL_PROVINCIE_GEOJSON, NL_GEMEENTE_GEOJSON(_TEXT)

   Two ways to load. Use one or both (each is tagged in NL_AREA.SOURCE):

   PATH A  GeoPackage upload
           CBS Wijk- en buurtkaart (or CBS gebiedsindelingen) GeoPackage,
           uploaded to a stage, read by a Python procedure (GeoPackage is a
           SQLite file, so only the standard library is needed).
           Coordinates are RD New (EPSG:28992) -> ST_TRANSFORM to 4326.
           Has the WATER attribute (JA/NEE), so you get a real coastline.

   PATH B  PDOK OGC API Features
           https://api.pdok.nl/cbs/gebiedsindelingen/ogc/v1
           Python procedure with an External Access Integration, pages through
           the API. GeoJSON comes back in lon/lat (CRS84), no transform needed.
           The "gegeneraliseerd" collections are already simplified.

   Run the PATH A and/or PATH B sections, not both blindly: a CALL fails if
   its file or table is missing. Then STEP C builds the shapes, STEP D maps
   customers, STEP E checks, STEP F fixes ring orientation if a map is inverted.

   Licence: CBS data via PDOK is CC-BY 4.0. Credit "Bron: CBS / PDOK" under
   every map tile and in the blog post.

   Requirements: run 01 first (it creates NL_AREA_SHAPE and NL_CUSTOMER_AREA
   empty). Path B needs ACCOUNTADMIN once for the integration.

   Status: NOT YET RUN by Daan. Layer and property names from the GeoPackage
   are listed by the procedure itself (list mode); check them before loading.
   ===================================================================== */

USE ROLE DASH_DEMO_ROLE;
USE WAREHOUSE DASH_DEMO_WH;
USE SCHEMA DASH_DEMO_DB.SALES;

-- Boundary year. 2025 = definitive boundaries. The current year's boundaries
-- are provisional until CBS updates them around 1 July.
SET NL_YEAR = 2025;

-- All loaded areas, one row per source feature (land and water parts separate)
CREATE TABLE IF NOT EXISTS NL_AREA (
  SOURCE    VARCHAR,
  LEVEL     VARCHAR,
  CODE      VARCHAR,
  NAME      VARCHAR,
  YEAR      NUMBER(4,0),
  IS_WATER  BOOLEAN,
  GEOG      GEOGRAPHY,
  PROPS     VARIANT,
  LOADED_AT TIMESTAMP_LTZ DEFAULT CURRENT_TIMESTAMP()
)
COMMENT = 'Raw CBS areas in WGS84, from GeoPackage (CBS_GPKG) or PDOK API (PDOK_API, PDOK_API_WB).';


/* =====================================================================
   PATH A: GeoPackage upload
   ---------------------------------------------------------------------
   1. Download from CBS: "Wijk- en buurtkaart <year>" (GeoPackage, inside a zip).
      https://www.cbs.nl/nl-nl/dossier/nederland-regionaal/geografische-data/wijk-en-buurtkaart
      Unzip it. The gemeenten/wijken/buurten in this file are NOT generalised.
   2. Upload the .gpkg to stage GEO_STAGE:
      - Snowsight: Data > Databases > DASH_DEMO_DB > SALES > Stages > GEO_STAGE > + Files
        (max 250 MB per file), or
      - Snowflake CLI for larger files (no compression, so the file stays a .gpkg):
          snow sql -q "PUT file:///path/to/wijkenbuurten_2025.gpkg @DASH_DEMO_DB.SALES.GEO_STAGE AUTO_COMPRESS=FALSE OVERWRITE=TRUE"
   ===================================================================== */

CREATE STAGE IF NOT EXISTS GEO_STAGE
  DIRECTORY  = (ENABLE = TRUE)
  ENCRYPTION = (TYPE = 'SNOWFLAKE_SSE')
  COMMENT    = 'Uploaded GeoPackages (CBS)';

CREATE OR REPLACE PROCEDURE LOAD_GPKG_LAYER(STAGE_FILE VARCHAR, LAYER VARCHAR, TARGET_TABLE VARCHAR)
  RETURNS VARCHAR
  LANGUAGE PYTHON
  RUNTIME_VERSION = '3.11'
  PACKAGES = ('snowflake-snowpark-python', 'pandas')
  HANDLER = 'run'
  COMMENT = 'Reads one layer of a staged GeoPackage into a table (PROPS JSON + WKB hex). LAYER NULL = list layers.'
AS
$$
import gzip, json, os, shutil, sqlite3
import pandas as pd

ENVELOPE_BYTES = {0: 0, 1: 32, 2: 48, 3: 48, 4: 64}

def gpkg_to_wkb_hex(blob):
    """GeoPackage geometry = 'GP' header (+ optional envelope) + standard WKB."""
    if blob is None:
        return None
    b = bytes(blob)
    if b[:2] != b"GP":
        return b.hex()                      # already plain WKB
    flags = b[3]
    if flags & 0b00010000:                  # empty geometry flag
        return None
    env = (flags >> 1) & 0b111
    return b[8 + ENVELOPE_BYTES.get(env, 0):].hex()

def run(session, stage_file, layer, target_table):
    local_dir = "/tmp/gpkg"
    os.makedirs(local_dir, exist_ok=True)
    session.file.get(stage_file, local_dir)
    path = os.path.join(local_dir, os.path.basename(stage_file))
    if path.endswith(".gz"):                # PUT with AUTO_COMPRESS=TRUE
        with gzip.open(path, "rb") as src, open(path[:-3], "wb") as dst:
            shutil.copyfileobj(src, dst)
        path = path[:-3]

    con = sqlite3.connect(path)
    cur = con.cursor()

    if not layer:                           # list mode
        rows = cur.execute("""
            SELECT c.table_name, c.data_type, g.column_name, g.geometry_type_name, g.srs_id
            FROM gpkg_contents c
            LEFT JOIN gpkg_geometry_columns g ON g.table_name = c.table_name
            ORDER BY c.table_name""").fetchall()
        out = []
        for t, dtype, gcol, gtype, srs in rows:
            cols = [r[1] for r in cur.execute(f'PRAGMA table_info("{t}")').fetchall()]
            n = cur.execute(f'SELECT COUNT(*) FROM "{t}"').fetchone()[0]
            out.append({"layer": t, "type": dtype, "geometry_column": gcol,
                        "geometry_type": gtype, "srs_id": srs, "rows": n, "columns": cols})
        return json.dumps(out, indent=1)

    gcol, srs = cur.execute(
        "SELECT column_name, srs_id FROM gpkg_geometry_columns WHERE table_name = ?", (layer,)
    ).fetchone()
    cur.execute(f'SELECT * FROM "{layer}"')
    cols = [d[0] for d in cur.description]
    records = []
    for rec in cur:
        d = dict(zip(cols, rec))
        geom = d.pop(gcol)
        props = {k.lower(): v for k, v in d.items() if not isinstance(v, (bytes, memoryview))}
        records.append({"LAYER": layer, "SRS_ID": srs,
                        "PROPS": json.dumps(props, default=str),
                        "WKB_HEX": gpkg_to_wkb_hex(geom)})
    con.close()
    session.write_pandas(pd.DataFrame(records), target_table.upper(),
                         database="DASH_DEMO_DB", schema="SALES",
                         auto_create_table=True, overwrite=True, table_type="transient")
    return f"{len(records)} features from layer {layer} (SRS {srs}) into {target_table.upper()}"
$$;

LIST @DASH_DEMO_DB.SALES.GEO_STAGE;

-- A1. List the layers, their columns and SRS (expect 28992 for CBS)
CALL LOAD_GPKG_LAYER('@DASH_DEMO_DB.SALES.GEO_STAGE/wijkenbuurten_2025_v1.gpkg', NULL, NULL);

-- A2. Load the municipality layer (name from A1; "gemeenten" in recent Wijk- en buurtkaarten)
CALL LOAD_GPKG_LAYER('@DASH_DEMO_DB.SALES.GEO_STAGE/wijkenbuurten_2025_v1.gpkg', 'gemeenten', 'NL_RAW_GPKG_GEMEENTEN');
-- Optional, for a neighbourhood drill (about 14k features, not generalised):
-- CALL LOAD_GPKG_LAYER('@DASH_DEMO_DB.SALES.GEO_STAGE/wijkenbuurten_2025_v1.gpkg', 'buurten', 'NL_RAW_GPKG_BUURTEN');

-- A3. RD New -> WGS84 -> GEOGRAPHY. ST_TRANSFORM uses static datum parameters
--     (no RDNAPTRANS grid), which is accurate enough for maps, not for surveying.
DELETE FROM NL_AREA WHERE SOURCE = 'CBS_GPKG';

INSERT INTO NL_AREA (SOURCE, LEVEL, CODE, NAME, YEAR, IS_WATER, GEOG, PROPS)
SELECT 'CBS_GPKG',
       'gemeente',
       COALESCE(p:gemeentecode, p:statcode)::VARCHAR,
       COALESCE(p:gemeentenaam, p:statnaam)::VARCHAR,
       COALESCE(TRY_TO_NUMBER(p:jaarcode::VARCHAR), $NL_YEAR),
       COALESCE(p:water::VARCHAR = 'JA', FALSE),
       TO_GEOGRAPHY(ST_TRANSFORM(TO_GEOMETRY(WKB_HEX, 28992, TRUE), 4326), TRUE),
       p
FROM (SELECT PARSE_JSON(PROPS) AS p, WKB_HEX FROM NL_RAW_GPKG_GEMEENTEN)
WHERE WKB_HEX IS NOT NULL
  AND COALESCE(p:water::VARCHAR, 'NEE') <> 'B';      -- 'B' = Belgian territory (Baarle)


/* =====================================================================
   PATH B: PDOK OGC API Features
   ===================================================================== */

-- B1. Network rule + External Access Integration (integration needs ACCOUNTADMIN)
CREATE OR REPLACE NETWORK RULE NR_PDOK
  MODE = EGRESS
  TYPE = HOST_PORT
  VALUE_LIST = ('api.pdok.nl')
  COMMENT = 'PDOK OGC API (CBS boundaries)';

USE ROLE ACCOUNTADMIN;
CREATE OR REPLACE EXTERNAL ACCESS INTEGRATION EAI_PDOK
  ALLOWED_NETWORK_RULES = (DASH_DEMO_DB.SALES.NR_PDOK)
  ENABLED = TRUE
  COMMENT = 'DaAnalytics Dashboards demo: read CBS boundaries from PDOK';
GRANT USAGE ON INTEGRATION EAI_PDOK TO ROLE DASH_DEMO_ROLE;
USE ROLE DASH_DEMO_ROLE;

-- B2. Procedure that pages through an OGC API Features collection
CREATE OR REPLACE PROCEDURE LOAD_PDOK_COLLECTION(API_BASE VARCHAR, COLLECTION VARCHAR, QUERY_JSON VARCHAR, TARGET_TABLE VARCHAR)
  RETURNS VARCHAR
  LANGUAGE PYTHON
  RUNTIME_VERSION = '3.11'
  PACKAGES = ('snowflake-snowpark-python', 'pandas', 'requests')
  EXTERNAL_ACCESS_INTEGRATIONS = (EAI_PDOK)
  HANDLER = 'run'
  COMMENT = 'Loads all features of a PDOK OGC API collection (GeoJSON, CRS84) into a table.'
AS
$$
import json
import pandas as pd
import requests

def run(session, api_base, collection, query_json, target_table):
    url = f"{api_base.rstrip('/')}/collections/{collection}/items"
    params = {"f": "json", "limit": 1000}
    if query_json:
        params.update(json.loads(query_json))
    rows, pages = [], 0
    with requests.Session() as http:
        while url:
            r = http.get(url, params=params, timeout=120,
                         headers={"Accept": "application/geo+json"})
            if r.status_code == 400 and params and params.get("limit", 0) > 100:
                params["limit"] = 100          # server maximum lower than 1000: retry smaller
                continue
            r.raise_for_status()
            data = r.json()
            for f in data.get("features", []):
                rows.append({"COLLECTION": collection,
                             "FEATURE_ID": str(f.get("id")),
                             "PROPS": json.dumps(f.get("properties") or {}),
                             "GEOJSON": json.dumps(f.get("geometry"))})
            nxt = [l["href"] for l in data.get("links", []) if l.get("rel") == "next"]
            url, params = (nxt[0], None) if nxt else (None, None)   # next href carries all params
            pages += 1
    if not rows:
        return f"0 features returned from {collection} with {query_json}"
    session.write_pandas(pd.DataFrame(rows), target_table.upper(),
                         database="DASH_DEMO_DB", schema="SALES",
                         auto_create_table=True, overwrite=True, table_type="transient")
    return f"{len(rows)} features in {pages} pages from {collection} into {target_table.upper()}"
$$;

-- B3. Load provinces and municipalities (generalised, one year)
CALL LOAD_PDOK_COLLECTION('https://api.pdok.nl/cbs/gebiedsindelingen/ogc/v1',
     'provincie_gegeneraliseerd', '{"jaarcode": 2025}', 'NL_RAW_PDOK_PROVINCIE');
CALL LOAD_PDOK_COLLECTION('https://api.pdok.nl/cbs/gebiedsindelingen/ogc/v1',
     'gemeente_gegeneraliseerd',  '{"jaarcode": 2025}', 'NL_RAW_PDOK_GEMEENTE');
-- Note: if 'provincie_gegeneraliseerd' does not exist, list the collections at
-- https://api.pdok.nl/cbs/gebiedsindelingen/ogc/v1/collections and adjust.

-- Optional: municipalities WITH land/water split (Wijken en Buurten, not generalised),
-- the API route to a real coastline:
 CALL LOAD_PDOK_COLLECTION('https://api.pdok.nl/cbs/wijken-en-buurten-2025/ogc/v1',
      'gemeenten', NULL, 'NL_RAW_PDOK_WB_GEMEENTEN');

-- B4. GeoJSON (lon/lat) -> GEOGRAPHY
DELETE FROM NL_AREA WHERE SOURCE IN ('PDOK_API', 'PDOK_API_WB');

INSERT INTO NL_AREA (SOURCE, LEVEL, CODE, NAME, YEAR, IS_WATER, GEOG, PROPS)
SELECT 'PDOK_API', 'provincie', p:statcode::VARCHAR, p:statnaam::VARCHAR,
       p:jaarcode::NUMBER, FALSE, TRY_TO_GEOGRAPHY(GEOJSON, TRUE), p
FROM (SELECT PARSE_JSON(PROPS) AS p, GEOJSON FROM NL_RAW_PDOK_PROVINCIE)
UNION ALL
SELECT 'PDOK_API', 'gemeente', p:statcode::VARCHAR, p:statnaam::VARCHAR,
       p:jaarcode::NUMBER, FALSE, TRY_TO_GEOGRAPHY(GEOJSON, TRUE), p
FROM (SELECT PARSE_JSON(PROPS) AS p, GEOJSON FROM NL_RAW_PDOK_GEMEENTE);

--Only if you loaded the optional Wijken en Buurten collection:
 INSERT INTO NL_AREA (SOURCE, LEVEL, CODE, NAME, YEAR, IS_WATER, GEOG, PROPS)
 SELECT 'PDOK_API_WB', 'gemeente', p:gemeentecode::VARCHAR, p:gemeentenaam::VARCHAR,
        $NL_YEAR, COALESCE(p:water::VARCHAR = 'JA', FALSE), TRY_TO_GEOGRAPHY(GEOJSON, TRUE), p
 FROM (SELECT PARSE_JSON(PROPS) AS p, GEOJSON FROM NL_RAW_PDOK_WB_GEMEENTEN)
 WHERE COALESCE(p:water::VARCHAR, 'NEE') <> 'B';

-- Compare what you loaded
SELECT SOURCE, LEVEL, COUNT(DISTINCT CODE) AS AREAS, COUNT(*) AS FEATURES,
       COUNT_IF(IS_WATER) AS WATER_PARTS, COUNT_IF(GEOG IS NULL) AS INVALID
FROM NL_AREA GROUP BY 1, 2 ORDER BY 1, 2;


/* =====================================================================
   STEP C: build the map shapes (provinces, municipalities, land outline)
   ===================================================================== */

-- Which source to use for municipalities: CBS_GPKG, PDOK_API or PDOK_API_WB
SET NL_SOURCE = 'PDOK_API';

-- Municipalities, dissolved per code: all parts (for point-in-polygon) and land only (for the map)
CREATE OR REPLACE TRANSIENT TABLE WRK_NL_GM AS
WITH gm AS (
  SELECT CODE, ANY_VALUE(NAME) AS NAME, ANY_VALUE(YEAR) AS YEAR,
         ST_UNION_AGG(GEOG)                               AS GEOG_ALL,
         ST_UNION_AGG(IFF(IS_WATER, NULL, GEOG))          AS GEOG_LAND
  FROM NL_AREA
  WHERE SOURCE = $NL_SOURCE AND LEVEL = 'gemeente' AND GEOG IS NOT NULL
  GROUP BY CODE
),
pv AS (   -- provinces: from the PDOK API (B3). The Wijk- en buurtkaart has no province layer;
          -- with Path A only, load provinces via B3 or from the CBS gebiedsindelingen
          -- GeoPackage (layer name via A1) into NL_AREA with LEVEL = 'provincie'.
  SELECT CODE, ANY_VALUE(NAME) AS NAME, ST_UNION_AGG(GEOG) AS GEOG
  FROM NL_AREA
  WHERE LEVEL = 'provincie' AND GEOG IS NOT NULL
  GROUP BY CODE
)
SELECT gm.CODE AS GM_CODE, gm.NAME AS GM_NAME, gm.YEAR,
       pv.CODE AS PV_CODE, pv.NAME AS PV_NAME,
       gm.GEOG_ALL, COALESCE(gm.GEOG_LAND, gm.GEOG_ALL) AS GEOG_LAND
FROM gm
LEFT JOIN pv ON ST_INTERSECTS(gm.GEOG_ALL, pv.GEOG)
-- a municipality belongs to the province it overlaps most
QUALIFY ROW_NUMBER() OVER (PARTITION BY gm.CODE
                           ORDER BY ST_AREA(ST_INTERSECTION(gm.GEOG_ALL, pv.GEOG)) DESC NULLS LAST) = 1;

-- Refresh NL_AREA_SHAPE (DELETE + INSERT keeps V_SALES valid)
-- ST_SIMPLIFY tolerance in metres: small enough to look right, small enough for a tile.
DELETE FROM NL_AREA_SHAPE;

INSERT INTO NL_AREA_SHAPE (LEVEL, CODE, NAME, PARENT_CODE, YEAR, SOURCE, GEOJSON, GEOJSON_TEXT)
-- municipalities (land only when the source has a water split)
SELECT 'gemeente', GM_CODE, GM_NAME, PV_CODE, YEAR, $NL_SOURCE,
       ST_ASGEOJSON(ST_SIMPLIFY(GEOG_LAND, 100)),
       TO_JSON(ST_ASGEOJSON(ST_SIMPLIFY(GEOG_LAND, 100)))
FROM WRK_NL_GM
UNION ALL
-- provinces, dissolved from the land parts of their municipalities (consistent coastline)
SELECT 'provincie', PV_CODE, ANY_VALUE(PV_NAME), NULL, ANY_VALUE(YEAR), $NL_SOURCE,
       ST_ASGEOJSON(ST_SIMPLIFY(ST_UNION_AGG(GEOG_LAND), 250)),
       TO_JSON(ST_ASGEOJSON(ST_SIMPLIFY(ST_UNION_AGG(GEOG_LAND), 250)))
FROM WRK_NL_GM
WHERE PV_CODE IS NOT NULL
GROUP BY PV_CODE
UNION ALL
-- the Netherlands land outline (= coastline + borders when the source has a water split)
SELECT 'land', 'NL', 'Nederland', NULL, ANY_VALUE(YEAR), $NL_SOURCE,
       ST_ASGEOJSON(ST_SIMPLIFY(ST_UNION_AGG(GEOG_LAND), 500)),
       TO_JSON(ST_ASGEOJSON(ST_SIMPLIFY(ST_UNION_AGG(GEOG_LAND), 500)))
FROM WRK_NL_GM;


/* =====================================================================
   STEP D: map Dutch customers to municipality and province
   ---------------------------------------------------------------------
   Customer locations are jittered around 16 Dutch cities, so some fall in
   the sea or just across the border. Inside = ST_CONTAINS on all parts
   (incl. water); the rest go to the nearest municipality within 25 km.
   ===================================================================== */
CREATE OR REPLACE TRANSIENT TABLE WRK_NL_CUST AS
SELECT c.CUSTOMER_ID, ST_MAKEPOINT(c.LONGITUDE, c.LATITUDE) AS PT
FROM DIM_CUSTOMER c
JOIN DIM_GEOGRAPHY g ON g.GEO_ID = c.GEO_ID
WHERE g.COUNTRY_CODE = 'NL';

DELETE FROM NL_CUSTOMER_AREA;

INSERT INTO NL_CUSTOMER_AREA (CUSTOMER_ID, GEMEENTE_CODE, GEMEENTE_NAAM, PROVINCIE_CODE, PROVINCIE_NAAM, MATCH_METHOD)
WITH inside AS (
  SELECT c.CUSTOMER_ID, m.GM_CODE, 'contains' AS MATCH_METHOD
  FROM WRK_NL_CUST c
  JOIN WRK_NL_GM m ON ST_CONTAINS(m.GEOG_ALL, c.PT)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY c.CUSTOMER_ID ORDER BY m.GM_CODE) = 1
),
nearest AS (
  SELECT c.CUSTOMER_ID, m.GM_CODE, 'nearest' AS MATCH_METHOD
  FROM WRK_NL_CUST c
  JOIN WRK_NL_GM m ON ST_DWITHIN(m.GEOG_ALL, c.PT, 25000)
  WHERE NOT EXISTS (SELECT 1 FROM inside i WHERE i.CUSTOMER_ID = c.CUSTOMER_ID)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY c.CUSTOMER_ID ORDER BY ST_DISTANCE(m.GEOG_ALL, c.PT)) = 1
),
matched AS (
  SELECT * FROM inside
  UNION ALL
  SELECT * FROM nearest
)
SELECT x.CUSTOMER_ID, m.GM_CODE, m.GM_NAME, m.PV_CODE, m.PV_NAME, x.MATCH_METHOD
FROM matched x
JOIN WRK_NL_GM m ON m.GM_CODE = x.GM_CODE;

DROP TABLE IF EXISTS WRK_NL_CUST;


/* =====================================================================
   STEP E: checks
   ===================================================================== */

-- Shapes: expect 12 provinces, ~340 municipalities, 1 land outline; sizes per level
SELECT LEVEL, COUNT(*) AS AREAS,
       ROUND(AVG(LENGTH(GEOJSON_TEXT)))  AS AVG_CHARS,
       MAX(LENGTH(GEOJSON_TEXT))         AS MAX_CHARS,
       SUM(LENGTH(GEOJSON_TEXT))         AS TOTAL_CHARS
FROM NL_AREA_SHAPE GROUP BY LEVEL ORDER BY LEVEL;

-- Municipalities without a province (must be 0)
SELECT COUNT(*) AS GM_WITHOUT_PROVINCE FROM NL_AREA_SHAPE WHERE LEVEL = 'gemeente' AND PARENT_CODE IS NULL;

-- Customers: how were they matched, and how many are left (must be 0 or close to 0)
SELECT MATCH_METHOD, COUNT(*) FROM NL_CUSTOMER_AREA GROUP BY 1
UNION ALL
SELECT 'unmatched', COUNT(*)
FROM DIM_CUSTOMER c JOIN DIM_GEOGRAPHY g ON g.GEO_ID = c.GEO_ID
WHERE g.COUNTRY_CODE = 'NL'
  AND NOT EXISTS (SELECT 1 FROM NL_CUSTOMER_AREA n WHERE n.CUSTOMER_ID = c.CUSTOMER_ID);

-- V_SALES: no fan-out, NL revenue fully allocated
SELECT (SELECT COUNT(*) FROM V_SALES) = (SELECT COUNT(*) FROM FACT_SALES) AS NO_FAN_OUT,
       ROUND(SUM(IFF(COUNTRY_CODE = 'NL', NET_AMOUNT, 0)))                               AS NL_REVENUE,
       ROUND(SUM(IFF(COUNTRY_CODE = 'NL' AND NL_GEMEENTE_CODE IS NULL, NET_AMOUNT, 0)))  AS NL_REVENUE_UNALLOCATED
FROM V_SALES;

-- Revenue per province (the first choropleth tile)
SELECT NL_PROVINCIE_NAAM, COUNT(DISTINCT NL_GEMEENTE_CODE) AS GEMEENTEN_WITH_SALES,
       ROUND(SUM(NET_AMOUNT)) AS NET_REVENUE
FROM V_SALES WHERE COUNTRY_CODE = 'NL'
GROUP BY 1 ORDER BY NET_REVENUE DESC;


/* =====================================================================
   STEP F (only if needed): fix polygon ring orientation for Vega-Lite
   ---------------------------------------------------------------------
   Vega-Lite draws with d3-geo, which treats polygon rings spherically: a ring
   in the "wrong" direction is drawn as the whole world minus the shape. If a
   map tile fills the full canvas, rewind the rings and test again.
   d3 expects exterior rings clockwise (the opposite of the GeoJSON RFC 7946).
   ===================================================================== */
CREATE OR REPLACE FUNCTION GEOJSON_REWIND(G OBJECT, CLOCKWISE BOOLEAN)
  RETURNS OBJECT
  LANGUAGE PYTHON
  RUNTIME_VERSION = '3.11'
  PACKAGES = ('shapely')
  HANDLER = 'rewind'
  COMMENT = 'Sets polygon ring orientation of a GeoJSON geometry (for d3-geo / Vega-Lite).'
AS
$$
import json
from shapely.geometry import shape, mapping, MultiPolygon
from shapely.geometry.polygon import orient

def rewind(g, clockwise):
    if g is None:
        return None
    geom = shape(g)
    sign = -1.0 if clockwise else 1.0
    if geom.geom_type == "Polygon":
        geom = orient(geom, sign)
    elif geom.geom_type == "MultiPolygon":
        geom = MultiPolygon([orient(p, sign) for p in geom.geoms])
    return json.loads(json.dumps(mapping(geom)))
$$;

-- Apply only after a tile showed the inverted-fill problem:
-- UPDATE NL_AREA_SHAPE
--    SET GEOJSON      = GEOJSON_REWIND(GEOJSON, TRUE),
--        GEOJSON_TEXT = TO_JSON(GEOJSON_REWIND(GEOJSON, TRUE));
-- UPDATE DIM_COUNTRY_SHAPE
--    SET COUNTRY_GEOJSON      = GEOJSON_REWIND(COUNTRY_GEOJSON, TRUE),
--        COUNTRY_GEOJSON_TEXT = TO_JSON(GEOJSON_REWIND(COUNTRY_GEOJSON, TRUE));


/* ---------- Cleanup of raw/working objects (keep NL_AREA_SHAPE, NL_CUSTOMER_AREA) ----------
DROP TABLE IF EXISTS NL_RAW_GPKG_GEMEENTEN;
DROP TABLE IF EXISTS NL_RAW_GPKG_BUURTEN;
DROP TABLE IF EXISTS NL_RAW_PDOK_PROVINCIE;
DROP TABLE IF EXISTS NL_RAW_PDOK_GEMEENTE;
DROP TABLE IF EXISTS NL_RAW_PDOK_WB_GEMEENTEN;
DROP TABLE IF EXISTS WRK_NL_GM;
USE ROLE ACCOUNTADMIN;
DROP INTEGRATION IF EXISTS EAI_PDOK;
--------------------------------------------------------------------------------------------- */

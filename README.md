# MTAANI

`MTAANI` (`mtaani`) is a standalone, self-hosted Ruby/Sinatra/SQLite3 reverse-geocoding microservice that resolves single `(latitude, longitude)` coordinates into structured, human-readable place names (`local`, `region`, `nation`), ranked nearby geophysical/landmark features, and administrative divisions for LAN clients such as `GALLERY`.

---

## Quick Start

### Prerequisites
* Ruby `3.3.11` with RVM gemset `mtaani`
* System `sqlite3` package (`rake packages` to verify)

### Setup & Run
```bash
cp .env.example .env
bundle install
rake packages
bundle exec puma -C config/puma.rb
```

### Verify Liveness
```bash
curl -i [http://127.0.0.1:9292/up](http://127.0.0.1:9292/up)
```

---

## Project MTAANI — Architecture & Objectives Agreement (Draft v2.0)

### 1. Executive Summary

`MTAANI` decouples global spatial gazetteer storage and reverse-geocoding logic from client applications (`GALLERY`, CLI utilities, and future local tools). Rather than querying rate-limited external web APIs or embedding multi-gigabyte spatial datasets inside consumer applications, `MTAANI` indexes the public-domain GeoNames dataset (`allCountries.txt` and supporting administrative/country tables) into a local SQLite3 database backed by SQLite's native R\*Tree spatial index. Clients send single-point HTTP requests (`GET /locate`) over the local network on `uwanda` (or `127.0.0.1` in development) and receive deterministic, nested JSON payloads (`200 OK` with `"matched": true` or `"matched": false`) tailored by granularity, noise-filtering tier, coordinate rounding precision, and code/full-name formatting options.

### 2. Engineering & Architectural Principles

1. **Rapid Prototyping with Incremental Stability:** Maintain a runnable, testable service from the initial minimal vertical slice onward; validate against small country extracts (`--countries=BB,TZ,US`) before executing full `allCountries.txt` builds.
2. **Object-Oriented Design & Single Responsibility:** Decompose domain responsibilities into focused classes and modules operating on a single core domain currency (`Mtaani::LocationData`), keeping methods concise (typically 5–25 lines) at a single level of abstraction.
3. **DRY & Explicit Value Objects:** Encapsulate request parameters, candidate matches, and resolved location structures in explicit value objects (`LocationData`) with a single canonical `#is_match?(target)` predicate shared by both cache and dataset lookup layers.
4. **Zero Magic Numbers or Literals:** Centralize all constants, file paths, default search radii, `precision` defaults, noise-tier mappings, feature preference weights, cache capacity `N`, and network settings inside `Mtaani::Environ` (backed by `.env` and YAML configuration).
5. **Zero External Runtime Dependencies:** `MTAANI` operates completely offline once GeoNames reference data is imported—no external cloud geocoding calls, no PostGIS, and no Elasticsearch.
6. **Atomic Reference Data Updates:** Build refreshed GeoNames SQLite databases in staging and swap atomically via `File.rename`, disconnecting active connection pools and clearing runtime cache state so running workers transition cleanly to the updated database file.
7. **Metric Units Throughout:** Express all spatial radii, bounding-box deltas, and calculated distances strictly in kilometers (`km`).
8. **Deterministic Verification:** Validate every implementation phase using standalone Ruby test scripts (`script/test_*.rb`) against disposable `/tmp` SQLite fixtures that guarantee zero residual test artifacts via `ensure` cleanup blocks.

### 3. Core Project Objectives

1. **Standalone Microservice:** Build `mtaani` as an independent Ruby 3.3 / Sinatra / Puma service deployable on Linux Mint 22.x (`jabari`, `akili`, and `uwanda`).
2. **Full Global Coverage:** Ingest the complete GeoNames dataset (`allCountries.txt`, roughly 11–13 million features) plus hierarchical lookup tables (`countryInfo.txt`, `admin1CodesASCII.txt`, `admin2Codes.txt`, `featureCodes_en.txt`), while supporting `--countries=...` subsets for fast prototyping and testing.
3. **Sub-Millisecond Spatial Lookup:** Leverage SQLite3's native R\*Tree virtual table (`places_rtree`) for 2D bounding-box candidate selection combined with exact Haversine distance calculation in kilometers.
4. **Caller-Controlled Resolution, Rounding & Noise Filtering:** Provide caller-controlled parameters (with sensible server defaults) for:
   * **Server-Side Coordinate Rounding (`precision`):** Round incoming coordinates on the server (defaulting to `3` decimal places, approximately `110 m`) before cache lookup and spatial query execution.
   * **Granularity / Priority:** `population` vs. `landmark` primary resolution.
   * **Noise Filtering:** Five-tier feature filtering (`0` = `none` through `4` = `major`) to exclude minor infrastructure noise without hardcoding client-specific exclusions into the engine.
   * **Ranked Feature Preferences:** Prioritize prominent parks/forests and major geologic/hydrographic landmarks ahead of minor features within the search radius.
   * **Administrative Divisions & Neighborhoods (`P.PPLX`):** Return administrative divisions (`ADM2` counties/districts) as structured data and allow toggling neighborhood/ward (`P.PPLX`) granularity.
   * **Output Formatting:** Switch between short ISO/admin codes (`"US"`, `"CA"`) and full names (`"United States"`, `"California"`).
5. **Server-Side LRU Location Cache:** Maintain a thread-safe, in-memory cache (`LocationCache` persisted via `SessionState`) of the last `N` (default `10`) resolved rounded locations so bursts of photos from the same shooting spot resolve from memory without repeated SQLite queries.
6. **Seamless `GALLERY` Integration (Downstream Consumer):** Enable `GALLERY` to query `MTAANI` via `Net::HTTP` (`GET /locate`) during catalog ingest/backfill to populate `location_local`, `location_region`, and `location_nation` on `Photo` records alongside manual/gang location assignment.

### 4. External Gems, Tools & Reference Data Sources

#### Runtime & System Stack
* **Language & Web Framework:** Ruby 3.3+, `sinatra`, `puma`, `rack`
* **ORM & Database Engine:** Standalone `activerecord`, system `sqlite3` (compiled with R\*Tree support enabled) + `sqlite3` Ruby gem
* **Standard Library:** `net/http`, `json`, `uri`, `yaml`, `logger`, `fileutils`

#### Reference Datasets (GeoNames — CC BY 4.0)
Downloaded from `https://download.geonames.org/export/dump/`:
* `allCountries.zip` (`allCountries.txt`): Global feature records (`geonameid`, `name`, `asciiname`, `latitude`, `longitude`, `feature_class`, `feature_code`, `country_code`, `admin1_code`, `admin2_code`, `population`, `elevation`).
* `countryInfo.txt`: Maps ISO `country_code` to canonical country name (`nation`).
* `admin1CodesASCII.txt`: Maps `country_code.admin1_code` to state/province/*mkoa*/prefecture name (`region`).
* `admin2Codes.txt`: Maps `country_code.admin1_code.admin2_code` to county/district name (`admin`).
* `featureCodes_en.txt`: Human-readable descriptions for GeoNames `feature_class.feature_code` pairs.

### 5. System Architecture & Data Design

#### 5.1 Reference Database Layout (`data/geonames.sqlite3`)
* `countries`: `code` (PK), `name`
* `admin1_regions`: `code` (PK, e.g., `"US.CA"`, `"TZ.25"`), `name`
* `admin2_divisions`: `code` (PK, e.g., `"US.CA.017"`), `name`
* `feature_codes`: `code` (PK, e.g., `"P.PPL"`), `name`, `noise_tier` (`0..4`), `priority_weight`
* `places`: `geonameid` (PK), `name`, `feature_class`, `feature_code`, `noise_tier`, `priority_weight`, `country_code`, `admin1_code`, `admin2_code`, `population`, `latitude`, `longitude`
* `places_rtree`: Virtual R\*Tree table (`id`, `min_lat`, `max_lat`, `min_lon`, `max_lon`) indexed on `geonameid`

#### 5.2 Resolution Pipeline
1. **Request Normalization & Rounding:** Incoming query parameters are validated and coerced into a target `Mtaani::LocationData` (`matched: false`), applying `precision` rounding to `(lat, lon)`.
2. **LRU Cache Check (`LocationCache`):** `FindLocation` checks `LocationCache#locate_in_cache(target)` using `entry.is_match?(target)`. On hit, a copy marked `cached: true` is returned immediately.
3. **Spatial Bounding-Box Scan (`LocationDataset`):** Search radii (`local_radius_km`, `feature_radius_km`) are converted into latitude/longitude degree deltas and queried against `places_rtree`.
4. **Noise-Tier & Option Filtering (`NoiseFilter`):** Candidate `Place` records are pruned according to the requested `noise_filter` tier (`0..4`) and `include_pplx` flag.
5. **Candidate Selection & Feature Ranking (`FeatureRanker`):**
   * `local` is selected from the nearest qualifying populated place (`feature_class = 'P'`), using `population` as a proximity tie-breaker.
   * `features` (up to `max_features`) are selected from qualifying geophysical/landmark features (`H`, `L`, `T`, `S`), ranked by combining category preference hierarchy with Haversine distance (`km`).
   * `granularity` (`:population` vs. `:landmark`) selects the primary anchor record used to resolve `nation`, `region`, and `admins` (`ADM2`) deterministically from hierarchical codes (`country_code`, `admin1_code`, `admin2_code`).
6. **Cache Update & Return:** If a qualifying match is assembled (`candidate.is_match?(target)`), `FindLocation` stores the resolved `LocationData` (`matched: true`) in `LocationCache` and returns it; otherwise it returns the unmatched `target` (`matched: false`).

#### 5.3 Five-Tier Noise Filter Classification
* **`0` (`none`):** All GeoNames records unfiltered.
* **`1` (`minimal`):** Excludes micro-infrastructure noise (culverts, wells, ditches, minor junctions, individual homesteads).
* **`2` (`standard` — Default):** Keeps populated places (`P.*`), parks/forests/reserves (`L.*`), hydrographic features (`H.*`), topographic features (`T.*`), and notable landmarks/monuments/lodges/historic sites (`S.MNMT`, `S.HTL`, `S.RUIN`, `S.CH`, `S.MSQE`, `S.MUS`, etc.).
* **`3` (`notable`):** Restricts to established towns/cities and significant natural or historic features (drops minor streams, small hills, abandoned localities).
* **`4` (`major`):** Restricts to major cities/administrative capitals (`P.PPLA*`, `P.PPLC`), national parks/forests, major peaks, and major water bodies.

#### 5.4 Ranked Feature Preferences
Within `feature_radius_km`, `FeatureRanker` scores geophysical and park features using configurable preference weights in `Mtaani::Environ` combined with distance (`km`):
* **Protected Lands & Parks:** National Parks / National Forests (`L.PRK`, `L.RESF`) > State / Regional Parks & Reserves (`L.RES`, `L.RGNE`) > Municipal / City Parks.
* **Geologic, Hydrographic & Landmark Features:** Prominent Landmarks / Viewpoints / Monuments (`S.MNMT`, `S.RUIN`, `S.HTL`) > Major Water Bodies & Peaks (`H.LK`, `H.BAY`, `H.FLLS`, `T.MT`, `T.PK`) > Rivers / Streams (`H.STM`) > Infrastructure / Roads (`R.*`).

### 6. Reference Data Ingestion & Atomic Refresh

1. **CLI Entrypoint (`bin/mtaani-import`):**
   * Supports `--refresh` (downloads fresh GeoNames archives from `download.geonames.org`), `--countries=BB,TZ,US` (subset filter for rapid prototyping/testing; defaults to all countries when omitted), `--staging-dir`, and `--db-path`.
2. **Staged Transactional Build:**
   * `Mtaani::Importer` creates a fresh staging database (`geonames.sqlite3.new`) using `Mtaani::Schema`.
   * Parses `countryInfo.txt`, `admin1CodesASCII.txt`, `admin2Codes.txt`, `featureCodes_en.txt`, and `allCountries.txt` using explicit column-index constants (zero bare numeric offsets).
   * Bulk-inserts rows inside a single SQLite transaction with `PRAGMA synchronous = OFF` and `PRAGMA journal_mode = WAL` during build, then creates B-tree indexes and populates `places_rtree` post-insert.
3. **Integrity Gates & Atomic Swap:**
   * Verifies non-zero row counts across `countries`, `admin1_regions`, `places`, and `places_rtree` plus SQLite `PRAGMA integrity_check`.
   * Atomically replaces the active database file via `File.rename("geonames.sqlite3.new", "geonames.sqlite3")`.
4. **Live Reload (`POST /admin/reload` / `SIGHUP`):**
   * Disconnects `ActiveRecord::Base.connection_pool` so Puma threads release the unlinked SQLite inode, clears `LocationCache` via `SessionState`, and records the new database metadata.

### 7. HTTP API Specification

#### 7.1 `GET /locate` (Single-Point Reverse Geocode)
**Query Parameters:**

| Parameter | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `lat` | Float (required) | — | Latitude in decimal degrees (`-90.0..90.0`) |
| `lon` | Float (required) | — | Longitude in decimal degrees (`-180.0..180.0`) |
| `precision` | Integer | `3` | Decimal places for server-side coordinate rounding (`0..6`; `3` approx. `110 m`) |
| `granularity` | String | `"population"` | Primary anchor mode: `"population"` or `"landmark"` |
| `format` | String | `"full"` | Output naming mode: `"full"` (canonical names) or `"short"` (ISO/admin codes) |
| `noise_filter` | Integer / String | `2` (`"standard"`) | Noise filter level `0..4` (`none`, `minimal`, `standard`, `notable`, `major`) |
| `include_pplx` | Boolean | `true` | Include urban neighborhoods/wards (`P.PPLX`) in `local` candidates |
| `local_radius_km` | Float | `15.0` | Maximum search radius (`km`) for `local` populated places |
| `feature_radius_km` | Float | `5.0` | Maximum search radius (`km`) for nearby geophysical/landmark `features` |
| `max_features` | Integer | `3` | Maximum number of nearby `features` returned (`0..10`) |

**Response (`200 OK` — Matched Payload):**
```json
{
  "matched": true,
  "cached": false,
  "query": {
    "raw_lat": 38.77442,
    "raw_lon": -120.29614,
    "lat": 38.774,
    "lon": -120.296,
    "precision": 3,
    "granularity": "population",
    "format": "full",
    "noise_filter": 2
  },
  "resolved": {
    "local": "Kyburz",
    "region": "California",
    "nation": "United States"
  },
  "nation": { "code": "US", "name": "United States" },
  "region": { "code": "CA", "name": "California" },
  "admins": [
    { "level": "ADM2", "code": "017", "name": "El Dorado County" }
  ],
  "local": {
    "source": "geonames",
    "geonameid": 5364049,
    "name": "Kyburz",
    "feature_class": "P",
    "feature_code": "PPL",
    "distance_km": 0.42
  },
  "features": [
    {
      "source": "geonames",
      "geonameid": 5345746,
      "name": "Eldorado National Forest",
      "feature_class": "L",
      "feature_code": "RESF",
      "distance_km": 1.18
    },
    {
      "source": "geonames",
      "geonameid": 5397765,
      "name": "South Fork American River",
      "feature_class": "H",
      "feature_code": "STM",
      "distance_km": 0.31
    }
  ]
}
```

**Response (`200 OK` — Unmatched Payload):**
```json
{
  "matched": false,
  "cached": false,
  "query": {
    "raw_lat": 0.0,
    "raw_lon": -160.0,
    "lat": 0.0,
    "lon": -160.0,
    "precision": 3,
    "granularity": "population",
    "format": "full",
    "noise_filter": 2
  },
  "resolved": null,
  "nation": null,
  "region": null,
  "admins": [],
  "local": null,
  "features": []
}
```

**Error Status Codes:**
* **`400 Bad Request` / `422 Unprocessable Content`:** Missing or out-of-range `lat`/`lon` or invalid query parameter values.
* **`404 Not Found`:** Undefined HTTP route only.

#### 7.2 Operational Endpoints
* **`GET /up`:** Lightweight liveness probe returning `200 OK` when the Sinatra/Puma process is running.
* **`GET /health`:** Returns `200 OK` with database connection status, GeoNames build timestamp/row counts, and `SessionState` cache hit/miss telemetry.
* **`POST /admin/reload`:** Disconnects `ActiveRecord::Base.connection_pool`, clears `LocationCache`, and reloads database metadata after an atomic swap.

### 8. Core Class Architecture & Conceptual Responsibilities

`MTAANI` is structured around a single core domain currency—**`Mtaani::LocationData`**—so incoming requests, cached entries, and database lookup results share one uniform object interface across the engine. The architecture is organized into six distinct layers under the `Mtaani` namespace, with explicit structural guardrails to preserve Single Responsibility, DRYness, and thread-safe atomic updates.

#### 8.1 Core Domain Currency (Value Object)
* **`Mtaani::LocationData`:** The unified value object circulating through `FindLocation`, `LocationCache`, and `LocationDataset`.
  * **Dual Role (Target vs. Resolved):** An incoming request is constructed as a target `LocationData` carrying validated/rounded coordinates and query constraints (`precision`, `granularity`, `format`, `noise_filter`, `include_pplx`, `local_radius_km`, `feature_radius_km`, `max_features`) with `matched: false` and empty place fields. A resolved result is a populated `LocationData` carrying `matched: true`, `nation`, `region`, `admins`, `local`, `features`, and `cached`.
  * **Architectural Guardrails (`LocationData` Scope & `#is_match?`):**
    * HTTP query-string parsing and type coercion live in a dedicated factory/coercion helper (`LocationData.from_params` backed by concise private coercers), while `ActiveRecord`-to-`LocationData` assembly stays inside `LocationDataset` builders. `LocationData` itself stays focused on state, `#is_match?(target)`, and `#to_h` / `#to_json`.
    * `#is_match?(target)` serves both cache equivalence checks (matching rounded coordinates and exact option parity) and dataset candidate qualification (confirming distances fall within `target.local_radius_km` / `target.feature_radius_km` and satisfy option filters). `#is_match?(target)` delegates to explicit predicate helpers: `coordinates_match?(target)`, `options_match?(target)`, and `within_radii?(target)`.

#### 8.2 Environment, Session & Cache Layer (`lib/mtaani/environ.rb` + `lib/mtaani/environ/*`)
* **`Mtaani::Environ` (Singleton):** Central configuration and environment registry modeled on `Gallery::Environ`. Loads `.env` and YAML defaults, centralizes all system constants (`EARTH_RADIUS_KM = 6371.0`, default radii in `km`, `precision`, noise-tier mappings, feature preference weights, cache capacity `N`, bind address/port), initializes ANSI logging, and manages database/staging paths.
* **`Mtaani::Environ::SessionState`:** Persists and maintains the active `Mtaani::LocationCache` instance across sessions/requests alongside runtime telemetry (cache hit/miss counts, active database build metadata), coordinating state reset when reference data reloads.
* **`Mtaani::Environ::Dictionaries`:** Centralizes immutable enumerations and lookup tables (`GRANULARITY_MODES`, `FORMAT_MODES`, `NOISE_TIERS`, `FEATURE_PRIORITY_WEIGHTS`).
* **`Mtaani::LocationCache`:** Bounded, fixed-capacity array (`N` entries, default `10`) of resolved `Mtaani::LocationData` objects maintained by `SessionState`. Exposes `locate_in_cache(target)` (`entries.find { |entry| entry.is_match?(target) }`), `add_to_cache(location_data)`, `remove_from_cache(target)`, and `clear_cache`.
  * **Concurrency Guardrail:** All reads, evictions, insertions, and clears on the underlying array are synchronized via an internal `Mutex` so concurrent Puma worker threads or reload events cannot race on cache state.

#### 8.3 Lookup Coordinator
* **`Mtaani::FindLocation`:** Core domain orchestrator operating exclusively on `Mtaani::LocationData`:
  1. Queries `LocationCache#locate_in_cache(target)`; on hit, returns a copy marked `cached: true`.
  2. Otherwise queries `LocationDataset#locate_in_dataset(target)`; if matched, stores the result via `LocationCache#add_to_cache` and returns it.
  3. If neither produces a match, returns `target` (`matched: false`).

#### 8.4 Dataset Query, Filtering & Matching Layer
* **`Mtaani::LocationDataset`:** Domain query and assembly engine sitting over the persistence models. Queries `Mtaani::Place` (via R\*Tree spatial bounding boxes) and administrative lookup models (`Country`, `Admin1Region`, `Admin2Division`, `FeatureCode`), delegates candidate pruning and scoring to `Mtaani::NoiseFilter` and `Mtaani::FeatureRanker`, builds candidate `Mtaani::LocationData` objects via small single-purpose builder methods, and confirms qualification through `candidate.is_match?(target)`.
* **`Mtaani::NoiseFilter` & `Mtaani::FeatureRanker`:** Generic, reusable policy collaborators used by `LocationDataset`—pruning candidates by `noise_filter` tier (`0..4`) and `include_pplx`, and ranking geophysical/landmark features (`H`, `L`, `T`, `S`) by category preference hierarchy and geodesic distance (`km`).

#### 8.5 Shared Schema, Persistence Models & ETL
* **`Mtaani::Schema`:** Single authoritative DDL definition for tables, B-tree indexes, and the SQLite `VIRTUAL TABLE places_rtree USING rtree(...)` virtual spatial table. Shared by both `Mtaani::Importer` and test-suite database setup so production imports and disposable `/tmp` test fixtures stay structurally identical without relying on Rails' `schema.rb` dumper.
* **`Mtaani::Place`:** `ActiveRecord::Base` model backed by `places` and `places_rtree`, providing spatial bounding-box scopes, Haversine distance calculation (`distance_km_to` using `Environ::EARTH_RADIUS_KM`), and row-level conversion helpers.
* **`Mtaani::Country`, `Mtaani::Admin1Region`, `Mtaani::Admin2Division`, `Mtaani::FeatureCode`:** `ActiveRecord::Base` models resolving hierarchical administrative codes (`nation`, `region`, `admins`) and feature descriptions.
* **`Mtaani::Importer`:** Standalone ETL orchestrator invoked by `bin/mtaani-import`. Parses GeoNames TSV files (`allCountries.txt` or `--countries=...` subsets, `countryInfo.txt`, `admin1CodesASCII.txt`, `admin2Codes.txt`, `featureCodes_en.txt`), builds a staged `geonames.sqlite3.new` inside a single transaction using `Mtaani::Schema` (creating indexes and `places_rtree` post-insert), verifies row-count integrity gates, and performs an atomic `File.rename` swap.
  * **Parser & Reload Guardrails:** `Importer` defines explicit column-index constants (or `Data.define` row structs) for every GeoNames TSV format rather than bare integer offsets. Following an atomic database swap, `POST /admin/reload` and `SIGHUP` explicitly invoke `ActiveRecord::Base.connection_pool.disconnect!` alongside `LocationCache#clear_cache` so Puma threads release the unlinked SQLite inode and open fresh connections to the new file.

#### 8.6 HTTP Transport
* **`Mtaani::Application` (`Sinatra::Base`):** Thin HTTP interface exposing `GET /locate`, `GET /up`, `GET /health`, and `POST /admin/reload`. Converts HTTP query strings into a target `Mtaani::LocationData` via `LocationData.from_params`, invokes `Mtaani::FindLocation`, and renders `LocationData#to_json` (`200 OK` for valid matched or unmatched requests, `400`/`422` for invalid inputs).

#### 8.7 High-Level Single-Currency Flow
```text
GET /locate ─► Mtaani::Application ─► LocationData.from_params (target, matched: false)
                                              │
                                              ▼
                                     Mtaani::FindLocation
                                        │            │
                            (1. hit?)   ▼            ▼  (2. miss -> query)
                       Mtaani::LocationCache   Mtaani::LocationDataset
                       [LocationData, ...]       ├──► NoiseFilter / FeatureRanker
                       (Mutex-guarded)           └──► ActiveRecord Models ◄── Mtaani::Schema
                         │                            (Place, Country, Admin1,
                         │                             Admin2, FeatureCode)
                         │                                   │
                         └──────────────┬────────────────────┘
                                        ▼
                                resolved LocationData (or target if unmatched)
                                        │
                                        ▼
                                  JSON (200 OK)
```

### 9. Client / Server Roles & Network Boundary

* **Server (`MTAANI`):**
  * Binds strictly to `127.0.0.1` and `uwanda`'s LAN IP (no public internet exposure).
  * Executes single-point queries against read-only `geonames.sqlite3`, applying server-side `precision` rounding and LRU caching in `LocationCache`.
* **Client (`GALLERY` & Other LAN Clients):**
  * `GALLERY` configures `MTAANI_URL` in `.env` / `Gallery::Environ` (e.g., `http://uwanda:9292` or `http://127.0.0.1:9292`).
  * `GALLERY` sends raw `(latitude, longitude)` coordinates via `Net::HTTP` `GET /locate` without implementing duplicate client-side rounding or caching logic.
  * `GALLERY` stores `location_local`, `location_region`, and `location_nation` on `Photo`, preserves manually entered or gang-assigned values on re-ingest, and formats `location_display` in `Photo#placard_attributes`.

### 10. Out of Scope for v1 (Deferred to v2)

* Custom location classification persistence (`custom_places.sqlite3`, `POST /classify`, `GET / PATCH / DELETE /classify/:id`).
* Selective OpenStreetMap (`.osm.pbf` via Geofabrik + `osmium`) POI/viewpoint ingestion into `geonames.sqlite3` (`"source": "osm"`).
* Multi-point batch resolution endpoints (`POST /locate/batch`).
* Public internet exposure or external authentication gateways.

---

## Project MTAANI Initial Implementation Strategy

1. **Slice 1 — Bare Sinatra/Puma Shell (`GET /up`):**
   * Adapt Ruby/Sinatra/Puma template into `mtaani`.
   * Minimal `Mtaani::Environ` skeleton (`lib/mtaani/environ.rb`), `config.ru`, and `Mtaani::Application` responding only to `GET /up` (`200 OK`), verified with a basic test script.
2. **Slice 2 — Stubbed Endpoints & Empty `FindLocation`:**
   * Add stub `GET /health` (`200 OK`) and parameterless `GET /locate` (`200 OK`).
   * Introduce an empty `Mtaani::FindLocation#locate(target)` returning `true` wired into `GET /locate`.
3. **Slice 3 — `Mtaani::Environ` & `Dictionaries`:**
   * Populate `lib/mtaani/environ.rb` and `lib/mtaani/environ/dictionaries.rb` with `.env`/YAML loading, constants (`EARTH_RADIUS_KM`, default radii, `precision`, cache size, port/bind), and enum dictionaries, exposed via `GET /health`.
4. **Slice 4 — `Mtaani::LocationData` (Input Validation, Rounding & JSON Shape):**
   * Implement `Mtaani::LocationData.from_params(params)` (validating `lat`/`lon`, applying `precision` rounding, normalizing options, returning `400`/`422` on bad inputs) and `#to_json` for unmatched (`"matched": false`) responses.
   * Wire `GET /locate` -> `LocationData.from_params` -> `FindLocation#locate(target)` -> `LocationData#to_json`.
5. **Slice 5 — `LocationData#is_match?`, `LocationCache` & `SessionState`:**
   * Implement `LocationData#is_match?(target)` predicate helpers (`coordinates_match?`, `options_match?`, `within_radii?`).
   * Add `Mtaani::LocationCache` (Mutex-guarded bounded array) and `Mtaani::Environ::SessionState`, wired into `FindLocation`.
6. **Slice 6 — `Mtaani::Schema` & Standalone `ActiveRecord` Models:**
   * Define `Mtaani::Schema` (including `places_rtree` virtual table) and `ActiveRecord` models (`Place`, `Country`, `Admin1Region`, `Admin2Division`, `FeatureCode`) connected to SQLite3.
7. **Slice 7 — `Mtaani::Importer` (Subset Mode `--countries=...`):**
   * Build `Mtaani::Importer` and `bin/mtaani-import` supporting `--countries=BB,TZ,US` (and `--refresh` download) to populate a real local test database (`geonames.sqlite3`) in seconds.
8. **Slice 8 — Baseline `Mtaani::LocationDataset` (R\*Tree Spatial Query & Admin Resolution):**
   * Replace the stubbed `LocationDataset` with live `places_rtree` bounding-box queries, Haversine distance (`km`), `local` + `features` retrieval, and hierarchical `Country` / `Admin1Region` / `Admin2Division` code resolution.
9. **Slice 9 — `Mtaani::NoiseFilter` & `Mtaani::FeatureRanker`:**
   * Add five-tier noise filtering (`0..4`), `include_pplx` toggling, `granularity` (`population` vs. `landmark`) anchor selection, and weighted category ranking for `features`.
10. **Slice 10 — Atomic Database Swap & `POST /admin/reload` / `SIGHUP`:**
    * Add staging build (`geonames.sqlite3.new`), integrity verification gates, atomic `File.rename` swap, and `POST /admin/reload` / `SIGHUP` (`ActiveRecord::Base.connection_pool.disconnect!` + `LocationCache#clear_cache`), followed by full `allCountries.txt` import on `uwanda`.




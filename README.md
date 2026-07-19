# PostgreSQL 實作規格

## 已實作 migration

- `migrations/001_init.sql`：完整 schema、constraint、index、`pg_trgm` 與 World Gym source seed
- `migrations/002_session_display_snapshots.sql`：session 課程、老師、教室顯示快照
- `migrations/003_seed_categories.sql`：World Gym 官方 category reference data

首次啟動 PostgreSQL container 時會自動執行：

```bash
docker compose up -d database
```

## pgAdmin 4 本機連線

在 pgAdmin 4 選擇 **Register > Server**：

- General / Name：`WorldGym Local`（可自訂）
- Connection / Host name/address：`localhost`
- Port：`5432`
- Maintenance database：`worldgym`
- Username：`worldgym`
- Password：`worldgym`
- Save password：依本機安全需求選擇

若 pgAdmin 也在同一個 Docker Compose network，Host 改用 service name `database`；從 Windows 安裝的 pgAdmin Desktop 連線則使用 `localhost`。

目前 `worldgym/worldgym` 是 local development administrator credential。正式環境不可沿用，且不應對外公開 PostgreSQL port。

## 基本設定

- PostgreSQL 16+
- database encoding：`UTF8`
- timezone：database session 明確設為 `Asia/Taipei`；稽核時間仍用 `timestamptz`
- migration：Flyway 或 Liquibase，由 backend 統一執行；crawler 不可自行改 schema
- 中文排序：優先建立 ICU `zh-Hant-TW` collation，部署環境不支援時採 deterministic fallback 並記錄差異
- extension：`pg_trgm`；若採 UUID database 生成再啟用相應 extension

## 資料表

### `data_sources`

- `id smallint generated always as identity primary key`
- `code varchar(50) not null unique`，例如 `WORLD_GYM_TW`
- `display_name varchar(100) not null`
- `base_url text not null`
- `active boolean not null default true`
- `created_at timestamptz not null default now()`

`data_sources` 一列只代表一個來源系統，例如 World Gym Taiwan，內容是 code、名稱及 base URL。它不保存 course、city、club 等 entity 的外部 key。

所有 crawler 管理的主檔都在自己的 table 使用 `(source_id, source_key)` 表示外部 identity；本系統關聯一律使用各表自己的 `id`。因此 World Gym 的 course key `2` 與 city key `2` 可以同時存在，因為 unique constraint 分別位於 `courses` 與 `cities`。

### `cities`

- `id bigint generated always as identity primary key`
- `source_id smallint not null references data_sources(id)`
- `source_key varchar(300) not null`
- `display_name varchar(100) not null`
- `normalized_name varchar(100) not null`
- `active boolean not null default true`
- `created_at timestamptz not null default now()`
- `updated_at timestamptz not null default now()`
- unique `(source_id, source_key)`

### `clubs`

- `id bigint generated always as identity primary key`
- `city_id bigint not null references cities(id)`
- `source_id smallint not null references data_sources(id)`
- `source_key varchar(300) not null`
- `slug varchar(250) not null`
- `display_name varchar(150) not null`
- `normalized_name varchar(150) not null`
- `source_url text not null`
- `active boolean not null default true`
- `created_at timestamptz not null default now()`
- `updated_at timestamptz not null default now()`
- unique `(source_id, source_key)`
- unique `(source_id, slug)`
- unique `(city_id, normalized_name)`

### `categories`

- `id bigint generated always as identity primary key`
- `source_id smallint not null references data_sources(id)`
- `source_key varchar(300) not null`
- `display_name varchar(150) not null`
- `normalized_name varchar(150) not null`
- unique `(source_id, source_key)`

### `courses`

- `id bigint generated always as identity primary key`
- `source_id smallint not null references data_sources(id)`
- `source_key varchar(300) not null`
- `display_name varchar(200) not null`
- `normalized_name varchar(200) not null`
- `category_id bigint null references categories(id)`
- `description text null`
- `source_url text null`
- `active boolean not null default true`
- unique `(source_id, source_key)`
- unique `(normalized_name, category_id)`，NULL uniqueness 必須以 PostgreSQL 15+ `NULLS NOT DISTINCT` 或 expression index 正確處理

這是課程主檔，例如 `id=1, display_name='BODYCOMBAT®'`。前端顯示 `display_name`，查詢 API 傳送 `courseId=1`，不以可能改名或含特殊字元的課名作為查詢 key。

### `classrooms`

- `id bigint generated always as identity primary key`
- `club_id bigint not null references clubs(id)`
- `source_id smallint not null references data_sources(id)`
- `source_key varchar(300) not null`
- `display_name varchar(150) not null`
- `normalized_name varchar(150) not null`
- `active boolean not null default true`
- unique `(source_id, source_key)`
- unique `(club_id, normalized_name)`

教室屬於分店；不同分店即使都有「團體有氧教室」，仍是不同 `classroom.id`。

### `instructors`

- `id bigint generated always as identity primary key`
- `source_id smallint not null references data_sources(id)`
- `source_key varchar(300) not null`
- `display_name varchar(150) not null`
- `normalized_name varchar(150) not null`
- unique `(source_id, source_key)`
- 不只以名字判定老師唯一；若官方無穩定 key，衍生 key 至少納入必要來源 scope

### Identity 範例

```text
data_sources
id=1, code=WORLD_GYM_TW

courses
id=1, source_id=1, source_key=2, display_name=BODYCOMBAT®
```

`courses.id=1` 是本系統 key；World Gym 的 `2` 只是外部 key。`sessions.course_id`、API 的 `courseId` 及 frontend option value 都使用 `1`。

Crawler 更新 BODYCOMBAT® 時只查詢 `courses`：

```sql
select id
from courses
where source_id = 1
  and source_key = '2';
```

若存在則更新該 course row；不存在才新增。即使 `cities` 也有 `source_id=1, source_key='2'`，上述 SQL 不會更新 city，因為 entity type 已由 table 明確區隔。

### 為何不建立 `course_sources`、`city_sources` 等 mapping tables

目前正式資料來源只有 World Gym Taiwan，而且一個 entity 只需要對應一個官方 identity。將 `source_id`、`source_key` 直接放在各 entity table，查詢與 constraint 最簡單，也能精確更新。

只有出現以下需求時，才升級為各 entity 專屬 mapping table，例如 `course_source_mappings`、`city_source_mappings`：

- 同一個本地 course 要同時對應多個外部來源。
- 同一來源的舊 key 與新 key 都要保留為 alias。
- 需要為每個 mapping 保存獨立 raw payload、first seen、last seen 或 mapping status。

不要建立一張 polymorphic generic mapping table，以 `entity_type + entity_id` 同時指向多種 table；PostgreSQL 無法用一般 foreign key 完整保證這類 polymorphic reference。若未來需要多來源 mapping，應為每種 entity 建立有真實 foreign key 的 mapping table。

### 為何保留 `data_sources`

若把 `WORLD_GYM_TW`、來源名稱與 base URL 重複寫在每一筆 city、club、course，會造成重複資料及更新異常。`data_sources` 集中保存來源系統 metadata；各 entity table 仍直接保存自己的 `source_key`，兩者責任不同。

### `crawl_runs`

- `id uuid primary key`
- `trigger_type varchar(20) not null`：`SCHEDULED`、`MANUAL`、`RETRY`
- `requested_start_date date not null`
- `requested_end_date date null`：自動探索未知終點時可為 NULL
- `requested_city_id bigint null references cities(id)`
- `requested_club_id bigint null references clubs(id)`
- `status varchar(20) not null`：`PENDING`、`RUNNING`、`PARTIAL`、`SUCCEEDED`、`FAILED`
- `discovered_end_date date null`
- `started_at timestamptz null`
- `finished_at timestamptz null`
- `created_at timestamptz not null default now()`
- check：結束日期不可早於開始日期

### `crawl_scopes`

- `id bigint generated always as identity primary key`
- `crawl_run_id uuid not null references crawl_runs(id)`
- `club_id bigint not null references clubs(id)`
- `schedule_date date not null`
- `status varchar(20) not null`：`PENDING`、`RUNNING`、`SUCCEEDED`、`FAILED`、`NOT_AVAILABLE`
- `source_url text not null`
- `attempt_count integer not null default 0 check (attempt_count >= 0)`
- `record_count integer null check (record_count >= 0)`
- `http_status integer null`
- `error_code varchar(100) null`
- `error_message text null`
- `fetched_at timestamptz null`
- unique `(crawl_run_id, club_id, schedule_date)`

### `sessions`

- `id bigint generated always as identity primary key`
- `club_id bigint not null references clubs(id)`
- `session_date date not null`
- `start_time time not null`
- `end_time time null`
- `course_id bigint not null references courses(id)`
- `course_display_name varchar(200) not null`，保存該場次來源顯示快照
- `instructor_id bigint null references instructors(id)`
- `instructor_display_name varchar(150) null`，保存該場次來源顯示快照
- `classroom_id bigint null references classrooms(id)`
- `classroom_display_name varchar(150) null`，保存該場次來源顯示快照
- `is_exclusive boolean not null default false`
- `is_paid boolean not null default false`
- `is_substitute boolean not null default false`
- `source_session_key varchar(300) null`
- `source_url text not null`
- `raw_payload jsonb null`
- `crawl_scope_id bigint not null references crawl_scopes(id)`
- `source_fetched_at timestamptz not null`
- `created_at timestamptz not null default now()`
- `updated_at timestamptz not null default now()`
- check：`end_time is null or end_time > start_time`

若官方未提供穩定 session key，應建立可重現的 fingerprint，但 fingerprint 只用於同一 response 去重，不取代「整個 club/date scope」的完整更新規則。

## 資料關聯與課表顯示

```mermaid
erDiagram
    DATA_SOURCES ||--o{ CITIES : identifies
    DATA_SOURCES ||--o{ CLUBS : identifies
    DATA_SOURCES ||--o{ CATEGORIES : identifies
    DATA_SOURCES ||--o{ COURSES : identifies
    DATA_SOURCES ||--o{ CLASSROOMS : identifies
    DATA_SOURCES ||--o{ INSTRUCTORS : identifies
    CITIES ||--o{ CLUBS : contains
    CLUBS ||--o{ CLASSROOMS : owns
    CATEGORIES ||--o{ COURSES : categorizes
    CLUBS ||--o{ SESSIONS : schedules
    COURSES ||--o{ SESSIONS : instantiates
    CLASSROOMS ||--o{ SESSIONS : hosts
    INSTRUCTORS ||--o{ SESSIONS : teaches
    CRAWL_SCOPES ||--o{ SESSIONS : imports
```

`courses` 是課程主檔，例如 BODYCOMBAT®；`sessions` 是可以顯示在某一天課表上的實際場次。例如同一個 BODYCOMBAT® 在不同日期、分店、教室或由不同老師授課，會共用一筆 `courses`，但各自有不同的 `sessions`。

Backend 顯示課表時使用類似以下查詢：

```sql
select
    session.id,
    session.session_date,
    session.start_time,
    session.end_time,
    city.id as city_id,
    city.display_name as city_name,
    club.id as club_id,
    club.display_name as club_name,
    course.id as course_id,
    course.display_name as course_name,
    category.id as category_id,
    category.display_name as category_name,
    classroom.id as classroom_id,
    classroom.display_name as classroom_name,
    instructor.id as instructor_id,
    instructor.display_name as instructor_name,
    session.is_exclusive,
    session.is_paid,
    session.is_substitute
from sessions session
join clubs club on club.id = session.club_id
join cities city on city.id = club.city_id
join courses course on course.id = session.course_id
left join categories category on category.id = course.category_id
left join classrooms classroom on classroom.id = session.classroom_id
left join instructors instructor on instructor.id = session.instructor_id;
```

實際 API 查詢再依傳入的日期、星期、城市、分店、分類、課程、教室及老師 ID 動態加入 `where`，並加入穩定排序與分頁。

## 原子取代 transaction

對每個已完整驗證的 `(club_id, schedule_date)`：

1. 取得以 club/date 計算的 advisory transaction lock。
2. 再確認 crawl scope 狀態允許更新。
3. 刪除該 club/date 的全部 `sessions`。
4. 批次寫入新集合。
5. 將 scope 設為 `SUCCEEDED`、寫入筆數與 fetched time。
6. commit。

任一步驟失敗全部 rollback。`FAILED` 或 `NOT_AVAILABLE` scope 永遠不可執行 delete。

## 查詢索引

- `sessions (session_date, start_time)`
- `sessions (club_id, session_date, start_time)`
- `sessions (course_id, session_date)`
- `sessions (instructor_id, session_date)`
- `sessions (classroom_id, session_date)`
- `clubs (city_id, active)`
- `gin (classrooms.normalized_name gin_trgm_ops)`
- `gin (courses.normalized_name gin_trgm_ops)`
- `gin (cities.normalized_name gin_trgm_ops)`
- 視實際 query plan 增加 ISO weekday expression index，不預先過度索引

所有 index 必須由實際 API 查詢及 `EXPLAIN ANALYZE` 驗證。中文 partial match 不依賴英文導向的 stemming；以 normalized text + trigram／精確 ID 查詢為主。

## Migration 與驗收

- migration 可在空資料庫完整建立，也可從前一版本升級。
- constraint status 值應用 PostgreSQL enum 或 check；選定後全專案一致。
- migration test 驗證 upgrade；rollback 以明確 runbook 處理，不假設所有 DDL 可安全 down migration。
- repository integration test 驗證 UTF-8、NFC、中文排序、全形字、`®`、emoji 及 JSONB。
- transaction test 驗證完整取代、空集合取代、rollback 及 concurrent lock。
- 查詢測試覆蓋城市、課程及教室 ID 多選。

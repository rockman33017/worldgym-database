# World Gym 資料庫介紹

## 目的

此 PostgreSQL 資料庫負責保存 World Gym Taiwan 的來源主檔、實際課程場次及爬取稽核紀錄，並提供 backend 穩定且可索引的查詢結構。

設計原則：

- 本系統主鍵 `id` 與 World Gym 的 `source_key` 分開保存。
- 繁體中文顯示值與正規化搜尋值分開，避免改壞原始名稱。
- `courses` 保存課程主檔；`sessions` 保存特定分店、日期與時間的實際課程場次。
- 同一分店及日期的課表由 crawler 在交易中完整取代。
- 原始 JSON、爬取工作及每日結果均可追蹤。

## 資料關聯

```mermaid
erDiagram
    DATA_SOURCES ||--o{ CITIES : "提供來源識別"
    DATA_SOURCES ||--o{ CLUBS : "提供來源識別"
    DATA_SOURCES ||--o{ CATEGORIES : "提供來源識別"
    DATA_SOURCES ||--o{ COURSES : "提供來源識別"
    DATA_SOURCES ||--o{ CLASSROOMS : "提供來源識別"
    DATA_SOURCES ||--o{ INSTRUCTORS : "提供來源識別"
    CITIES ||--o{ CLUBS : "包含"
    CATEGORIES ||--o{ COURSES : "分類"
    CLUBS ||--o{ CLASSROOMS : "擁有"
    CLUBS ||--o{ SESSIONS : "安排"
    COURSES ||--o{ SESSIONS : "產生場次"
    CLASSROOMS ||--o{ SESSIONS : "舉辦"
    INSTRUCTORS ||--o{ SESSIONS : "授課"
    CRAWL_RUNS ||--o{ CRAWL_SCOPES : "拆分"
    CRAWL_SCOPES ||--o{ SESSIONS : "匯入"
```

## 各資料表說明

### `data_sources`

保存外部資料來源本身，例如 `WORLD_GYM_TW`、顯示名稱與官方 base URL。目的為避免每筆縣市、分店或課程重複保存來源系統資訊。它不保存各 entity 的來源 ID。

### `cities`

保存縣市主檔。`source_id + source_key` 唯一識別 World Gym 的縣市；`id` 是本系統供 API 與關聯使用的主鍵。`display_name` 保存繁中原文，`normalized_name` 供搜尋，`active` 表示目前是否仍有效。

### `clubs`

保存分店主檔及其所屬縣市、網址 slug、官方課表網址與啟用狀態。Crawler 依 `source_id + source_key` 精確更新分店；backend 依 `city_id` 篩選分店。

### `categories`

保存官方課程分類，例如心肺肌力、舞動舞蹈及 Les Mills。分類來源鍵與名稱由 migration 建立，crawler 只查詢資料庫，不在 Python 硬編碼名稱。

### `courses`

保存可重複出現在不同日期及分店的課程主檔，例如 BODYCOMBAT®。`category_id` 指向課程分類。前端選項及 API `courseId` 使用本表 `id`，World Gym `class_uid` 則保存於 `source_key`，不會混用。

### `classrooms`

保存分店內的教室。教室以 `club_id` 限定範圍，因此不同分店的同名教室仍是不同資料。Crawler 會新增或更新教室，backend 可依城市及分店縮小教室選項。

### `instructors`

保存教練主檔。優先以官方員工編號建立 `source_key`，不可只用姓名判斷同一人。代課顯示名稱需要獨立識別，避免覆蓋正式教練名稱。

### `crawl_runs`

保存一次完整爬取工作的稽核資料，包括手動、排程或重試來源、要求日期、探索到的最遠日期、狀態、開始及結束時間。它回答「這次爬蟲整體是否成功」。

### `crawl_scopes`

將一次爬取拆成「分店＋日期」的處理單位，保存嘗試次數、筆數、HTTP 狀態與錯誤。`NOT_AVAILABLE` 表示官方尚未發布，不能被當成已發布的零堂課，也不會刪除舊資料。

### `sessions`

保存真正顯示在課表上的課程場次，包括日期、開始與結束時間、分店、課程、教室、教練、獨家／收費／代課標記及來源網址。

除了外鍵之外，也保存課程、教室與教練的當次顯示快照，避免主檔後續改名時歷史課表失去原始顯示內容。`raw_payload` 保存官方 JSON 供稽核；`source_session_key` 用於同一次回應去重。

## Migration 說明

- `001_init.sql`：啟用 `pg_trgm`、建立全部資料表、constraint、索引與基本來源／類別資料。
- `002_session_display_snapshots.sql`：為既有資料庫補上場次顯示快照並回填內容。
- `003_seed_categories.sql`：可重複執行地新增或更新 World Gym 官方課程分類。

PostgreSQL 官方 image 只會在 volume 首次建立且資料目錄為空時執行 `/docker-entrypoint-initdb.d`。既有環境新增 migration 時，應使用 Flyway、Liquibase 或明確執行 SQL，不可假設重啟容器會再次套用。

## 關鍵 constraint 與索引

- 各主檔的 `(source_id, source_key)` 防止同一來源 entity 重複。
- `sessions (club_id, session_date, source_session_key)` 防止同一日場次重複。
- 場次結束時間必須晚於開始時間。
- 日期、分店、課程、教室與教練索引支援 backend 查詢。
- 中文名稱使用 `pg_trgm` GIN index 支援未來的部分文字搜尋。

## 啟動與連線

```bash
docker compose up -d database
```

本機 pgAdmin 4：

- Host：`localhost`
- Port：`5432`
- Database：`worldgym`
- Username：`worldgym`
- Password：未提供 `.env` 時為 `worldgym`

正式環境必須以 `.env` 覆蓋密碼，並避免公開 PostgreSQL port。


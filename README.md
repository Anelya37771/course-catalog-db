# course-catalog-db

PostgreSQL schema for the course catalog (Lab 6, "Advanced Web Technologies").

The catalog moves from Python lists in memory (`data.py`, `ENROLLMENTS` in Labs 4–5) into a database of three tables — `courses`, `students`, `enrollments` — with keys, constraints, a foreign-key index, and SQL for every API route.

```
course-catalog-db/
├── schema.sql                # tables, keys, constraints, the index
├── seed.sql                  # initial data: 6 courses, 3 students, 6 enrollments
├── queries.sql               # queries for the API routes (+ bonus queries 7–8)
├── experiments/
│   ├── violations.sql        # step 5: the ten constraint violations in one file
│   ├── idx_data.sql          # step 6: 500 courses, 20,000 students, 50,000 enrollments
│   ├── norm_demo.sql         # bonus 1: the flat registrations table
│   └── normalize.sql         # bonus 1: moving the flat table into the normalized schema
└── README.md
```

All outputs below were captured on **PostgreSQL 16.15** with `psql` 16.15.

## How to run

PostgreSQL 16 or newer is required. Once, as the `postgres` superuser:

```sql
CREATE ROLE catalog_app LOGIN PASSWORD 'change-me';
CREATE DATABASE course_catalog OWNER catalog_app;
-- throwaway databases for the experiments (step 6 and bonus task 1)
CREATE DATABASE idx_demo  OWNER catalog_app;
CREATE DATABASE norm_demo OWNER catalog_app;
```

Then, from the project folder (it stops at the first error):

```bash
psql -h localhost -U catalog_app -d course_catalog -v ON_ERROR_STOP=1 -f schema.sql
psql -h localhost -U catalog_app -d course_catalog -v ON_ERROR_STOP=1 -f seed.sql
psql -h localhost -U catalog_app -d course_catalog -v ON_ERROR_STOP=1 -f queries.sql
```

Expected: `schema.sql` prints `DROP TABLE`, three `CREATE TABLE`, `CREATE INDEX`; `seed.sql` prints `INSERT 0 6`, `INSERT 0 3`, `INSERT 0 6`; `queries.sql` prints only results, no `ERROR`.

Experiments (optional):

```bash
# step 5: every command must fail; the data stays 6 / 3 / 6
psql -h localhost -U catalog_app -d course_catalog -f experiments/violations.sql
# step 6: the index experiment in the throwaway database
psql -h localhost -U catalog_app -d idx_demo -f schema.sql -f experiments/idx_data.sql
# schema.sql already contains the index; drop it to see the "before" plan again
psql -h localhost -U catalog_app -d idx_demo -c "DROP INDEX enrollments_student_id_idx;"
# bonus 1: the flat table, then the normalized schema
psql -h localhost -U catalog_app -d norm_demo -f experiments/norm_demo.sql -f schema.sql -f experiments/normalize.sql
```

The password `change-me` is for teaching; real projects keep passwords out of git.

## Schema

```mermaid
erDiagram
    COURSES ||--o{ ENROLLMENTS : "course enrollments"
    STUDENTS ||--o{ ENROLLMENTS : "student enrollments"
    COURSES {
        text id PK "course slug"
        text title
        text description
        integer credits "CHECK credits > 0"
        boolean is_elective "DEFAULT false"
        integer likes "DEFAULT 0, CHECK likes >= 0"
    }
    STUDENTS {
        bigint id PK "GENERATED ALWAYS AS IDENTITY"
        text name "CHECK length >= 2"
        text email UK "must contain @"
    }
    ENROLLMENTS {
        bigint id PK "GENERATED ALWAYS AS IDENTITY"
        text course_id FK "ON DELETE RESTRICT"
        bigint student_id FK "ON DELETE CASCADE, indexed"
        timestamptz enrolled_at "DEFAULT now()"
    }
```

`courses` and `students` are independent entities; `enrollments` links them, and each of its rows says "this student is enrolled in this course". Both relationships are one-to-many: a course has many enrollments and a student has many enrollments, while every enrollment has exactly one course and one student. Together they form the **many-to-many** relationship between students and courses, and `UNIQUE (course_id, student_id)` guarantees that a pair appears only once.

## Design decisions

- **`courses.id` is a text slug, `students.id` is an automatic number.** The slug already exists in the domain: it is the course's address in the API and the frontend (`/courses/modern-frontend`), it is readable in logs and in `enrollments`, and it needs no extra lookup. The cons: the key is longer (more bytes in every foreign key and index), people have to invent it and keep it unique, and changing a slug later means updating every enrollment. Students have no natural, stable identifier (names repeat, an email can change), so the database issues a `bigint` identity: it is compact, guaranteed unique, and never needs to change. The cons: the number means nothing, has gaps after errors and rollbacks, and is only known after the insert (`RETURNING` or a lookup by email).
- **`RESTRICT` on `enrollments.course_id`, `CASCADE` on `enrollments.student_id`.** An enrollment is part of a student's data: when a student is removed (for example, they ask for their account to be deleted), their enrollments have no meaning left, so they go with the student. A course is catalog content shared by many students: deleting it by mistake would silently wipe out other people's enrollment history. `RESTRICT` forces an explicit decision first (archive the course, or move or delete its enrollments), and the API answers 409.
- **`timestamptz`, not `timestamp`; `text`, not `varchar(n)`.** `timestamptz` stores an absolute moment (internally in UTC) and shows it in the session's time zone, so enrollments made from different time zones, or before and after a time-zone change (Kazakhstan moved to a single UTC+5 zone in March 2024), compare correctly. `timestamp` is only a "wall clock" reading with no zone, and it becomes ambiguous. In PostgreSQL, `text` and `varchar(n)` are stored the same way and are equally fast; `n` would only add an arbitrary length limit that needs an `ALTER TABLE` to change. A real rule is expressed as a named `CHECK` instead (like `length(name) >= 2`).

## Constraint violation log

Commands were run with `\set VERBOSITY verbose` (all of them are in [`experiments/violations.sql`](experiments/violations.sql)).

| # | What we violate | SQLSTATE | Constraint | API response |
|---|-----------------|----------|------------|--------------|
| 1 | NULL in courses.title | 23502 `not_null_violation` | NOT NULL has no name: `COLUMN NAME: title` | 422 (Pydantic should reject it first; if NULL reached the database, it is a bug in the code → 500) |
| 2 | courses.credits = 0 | 23514 `check_violation` | `courses_credits_check` | 422 Unprocessable Entity |
| 3 | courses.likes = -1 | 23514 `check_violation` | `courses_likes_check` | 500: only our code changes the counter (`likes + 1`), so a negative value means a bug |
| 4 | a one-letter student name | 23514 `check_violation` | `students_name_check` | 422 Unprocessable Entity |
| 5 | a duplicate student email | 23505 `unique_violation` | `students_email_key` | 409 Conflict |
| 6 | a duplicate course id | 23505 `unique_violation` | `courses_pkey` | 409 Conflict |
| 7 | a repeated enrollment in a course | 23505 `unique_violation` | `enrollments_course_id_student_id_key` | 409 Conflict |
| 8 | enrolling in a nonexistent course | 23503 `foreign_key_violation` | `enrollments_course_id_fkey` | 404 Not Found: course not found |
| 9 | enrolling a nonexistent student | 23503 `foreign_key_violation` | `enrollments_student_id_fkey` | 404 Not Found: student not found (my choice; 422 also works) |
| 10 | deleting a course that has enrollments | 23503 on PostgreSQL 16 (23001 `restrict_violation` on 18) | `enrollments_course_id_fkey` | 409 Conflict: a course with enrollments can't be deleted |
| 11 | deleting a student | no error | `enrollments_student_id_fkey` (`ON DELETE CASCADE`) | 204: the enrollments were deleted by cascade, 6 → 3, 6 after `ROLLBACK` |
| extra | a manual `students.id` (GENERATED ALWAYS) | 428C9 `generic_cannot_insert_non_default` (not class 23) | column `id` | 500: the client never sends ids, so this is a bug in our code |

How the application tells them apart: every constraint error starts with class **23**, and the exact rule is in `CONSTRAINT NAME` (or `COLUMN NAME` for NOT NULL). The message text and even the code can change between versions (row 10), the constraint name does not. After all eleven commands the tables still hold 6, 3, and 6 rows: nothing was changed. Each failed insert still used up an identity number (`Failing row contains (4, A, ...)`), so the next student gets a later number: identity guarantees uniqueness, not the absence of gaps.

<details>
<summary>Raw psql output (LOCATION lines omitted)</summary>

```
psql:experiments/violations.sql:8: ERROR:  23502: null value in column "title" of relation "courses" violates not-null constraint
DETAIL:  Failing row contains (x-test, null, Test, 3, f, 0).
SCHEMA NAME:  public
TABLE NAME:  courses
COLUMN NAME:  title
psql:experiments/violations.sql:12: ERROR:  23514: new row for relation "courses" violates check constraint "courses_credits_check"
DETAIL:  Failing row contains (x-test, Test, Test, 0, f, 0).
SCHEMA NAME:  public
TABLE NAME:  courses
CONSTRAINT NAME:  courses_credits_check
psql:experiments/violations.sql:15: ERROR:  23514: new row for relation "courses" violates check constraint "courses_likes_check"
DETAIL:  Failing row contains (api-design, API Design: REST vs GraphQL, Comparing REST and GraphQL in one hands-on project., 4, t, -1).
SCHEMA NAME:  public
TABLE NAME:  courses
CONSTRAINT NAME:  courses_likes_check
psql:experiments/violations.sql:18: ERROR:  23514: new row for relation "students" violates check constraint "students_name_check"
DETAIL:  Failing row contains (4, A, a@example.com).
SCHEMA NAME:  public
TABLE NAME:  students
CONSTRAINT NAME:  students_name_check
psql:experiments/violations.sql:22: ERROR:  23505: duplicate key value violates unique constraint "students_email_key"
DETAIL:  Key (email)=(aigerim@example.com) already exists.
SCHEMA NAME:  public
TABLE NAME:  students
CONSTRAINT NAME:  students_email_key
psql:experiments/violations.sql:26: ERROR:  23505: duplicate key value violates unique constraint "courses_pkey"
DETAIL:  Key (id)=(api-design) already exists.
SCHEMA NAME:  public
TABLE NAME:  courses
CONSTRAINT NAME:  courses_pkey
psql:experiments/violations.sql:30: ERROR:  23505: duplicate key value violates unique constraint "enrollments_course_id_student_id_key"
DETAIL:  Key (course_id, student_id)=(modern-frontend, 1) already exists.
SCHEMA NAME:  public
TABLE NAME:  enrollments
CONSTRAINT NAME:  enrollments_course_id_student_id_key
psql:experiments/violations.sql:34: ERROR:  23503: insert or update on table "enrollments" violates foreign key constraint "enrollments_course_id_fkey"
DETAIL:  Key (course_id)=(no-such-course) is not present in table "courses".
SCHEMA NAME:  public
TABLE NAME:  enrollments
CONSTRAINT NAME:  enrollments_course_id_fkey
psql:experiments/violations.sql:38: ERROR:  23503: insert or update on table "enrollments" violates foreign key constraint "enrollments_student_id_fkey"
DETAIL:  Key (student_id)=(999) is not present in table "students".
SCHEMA NAME:  public
TABLE NAME:  enrollments
CONSTRAINT NAME:  enrollments_student_id_fkey
psql:experiments/violations.sql:41: ERROR:  23503: update or delete on table "courses" violates foreign key constraint "enrollments_course_id_fkey" on table "enrollments"
DETAIL:  Key (id)=(modern-frontend) is still referenced from table "enrollments".
SCHEMA NAME:  public
TABLE NAME:  enrollments
CONSTRAINT NAME:  enrollments_course_id_fkey
psql:experiments/violations.sql:45: ERROR:  428C9: cannot insert a non-DEFAULT value into column "id"
DETAIL:  Column "id" is an identity column defined as GENERATED ALWAYS.
HINT:  Use OVERRIDING SYSTEM VALUE to override.
 courses | students | enrollments
---------+----------+-------------
       6 |        3 |           6
(1 row)
```

Cascade (row 11), inside a transaction that is rolled back:

```
course_catalog=> BEGIN;
course_catalog=*> SELECT count(*) AS enrollments FROM enrollments;   -- 6
course_catalog=*> DELETE FROM students WHERE email = 'daniyar@example.com';
DELETE 1
course_catalog=*> SELECT count(*) AS enrollments FROM enrollments;   -- 3
course_catalog=*> ROLLBACK;
course_catalog=> SELECT count(*) AS enrollments FROM enrollments;    -- 6
```
</details>

**Why check in the database if Pydantic already checks `min_length=2`?** Our API is not the only thing that writes to the database: an admin in psql, seed and migration scripts, a future version of the API, or another service can all insert rows without passing through Pydantic. The database is the single source of truth, so its rules protect the data itself, while Pydantic protects only one entry point (and gives the user a friendly 422 early). Some rules can only be guaranteed by the database: two parallel requests can both pass a "check, then insert" test in code, but `UNIQUE` and foreign keys stay correct under concurrency.

## Index: EXPLAIN before and after

Query: `SELECT * FROM enrollments WHERE student_id = 777;`

Database idx_demo: 500 courses, 20,000 students, 50,000 enrollments. The "before" plan was taken while `schema.sql` had no `CREATE INDEX`; to repeat it with the final `schema.sql`, run `DROP INDEX enrollments_student_id_idx;` in idx_demo first.

| | Before the index | After the index |
|---|------------------|-----------------|
| Access method | `Seq Scan on enrollments` | `Bitmap Index Scan on enrollments_student_id_idx` → `Bitmap Heap Scan` |
| cost | 0.00..1042.00 | 4.31..15.59 |
| Rows Removed by Filter | 49,997 (of 50,000) | — (no filter: only the 3 needed rows are read, `Heap Blocks: exact=3`) |
| Execution Time (best of 3) | 2.328 ms | 0.099 ms (≈ 23× faster) |
| Size | table 3336 kB | + index 896 kB (≈ ¼ of the table) |

Before:

```
                          QUERY PLAN
---------------------------------------------------------------
 Seq Scan on enrollments  (cost=0.00..1042.00 rows=3 width=34) (actual time=0.049..2.298 rows=3 loops=1)
   Filter: (student_id = 777)
   Rows Removed by Filter: 49997
 Planning Time: 0.220 ms
 Execution Time: 2.328 ms
```

After `CREATE INDEX enrollments_student_id_idx ON enrollments (student_id);`:

```
                          QUERY PLAN
-----------------------------------------------------------------------------------------
 Bitmap Heap Scan on enrollments  (cost=4.31..15.59 rows=3 width=34) (actual time=0.035..0.045 rows=3 loops=1)
   Recheck Cond: (student_id = 777)
   Heap Blocks: exact=3
   ->  Bitmap Index Scan on enrollments_student_id_idx  (cost=0.00..4.31 rows=3 width=0) (actual time=0.026..0.027 rows=3 loops=1)
         Index Cond: (student_id = 777)
 Planning Time: 0.372 ms
 Execution Time: 0.099 ms
```

The other two queries already had indexes before the experiment:

| Query | Plan | Where the index comes from |
|-------|------|----------------------------|
| `students WHERE email = 'student777@example.com'` | `Index Scan using students_email_key` (cost 0.29..8.30) | `UNIQUE (email)` creates an index by itself |
| `enrollments WHERE course_id = 'course-7'` | `Bitmap Index Scan on enrollments_course_id_student_id_key` (cost 5.19..241.01) | `course_id` is the first column of the unique pair's index |
| `enrollments WHERE student_id = 777` | `Seq Scan on enrollments` (cost 0.00..1042.00) | no index: `student_id` is a foreign key and the second column of the pair |

Answers to the questions:

1. **Why didn't PostgreSQL create an index on `enrollments.student_id`, although there are indexes on `email` and `course_id`?** PostgreSQL creates an index automatically only for `PRIMARY KEY` and `UNIQUE`, because it needs one to check uniqueness on every insert. `email` is `UNIQUE`, and `course_id` is the first column of the `UNIQUE (course_id, student_id)` index. A `FOREIGN KEY` doesn't need an index on the referencing column to be enforced (the check looks up the parent's primary key), so the index is left to the designer. `student_id` is the second column of the composite index: the B-tree is sorted by `course_id` first, so it can't jump to one `student_id`.
2. **Why does a primary-key lookup on `courses` (six rows) use `Seq Scan`, while on `enrollments` (50 thousand rows) it goes through an index?** The planner compares costs, not "is there an index". Six courses fit on one 8 kB page: reading it costs 1.07, cheaper than reading an index page plus the table page. `enrollments` is 3336 kB (about 417 pages): a sequential scan costs 1042, while the primary-key index finds the row for about 8.3 (`Index Scan using enrollments_pkey`, cost 0.29..8.31 for `id = 777`).
3. **Two operations the index on `student_id` speeds up.** (a) Reading one student's enrollments (`WHERE student_id = ?`, a "my courses" page) and joins from a student to their enrollments. (b) Deleting a student: `ON DELETE CASCADE` has to find all of that student's enrollments, and without the index every `DELETE FROM students` would scan the whole `enrollments` table.

The cost of the index: 896 kB of extra space, and every `INSERT`/`UPDATE`/`DELETE` on `enrollments` has to update it too. In the main database the same query on `courses` (`WHERE id = 'api-design'`) stays `Seq Scan on courses (cost=0.00..1.07)` even though `courses_pkey` exists.

## Transaction

Scenario: enroll a new student in a course — two inserts in one transaction.

- **The second insert failed.** Inside `BEGIN`, the student `Madina Ospanova` was inserted (`INSERT 0 1`), then the enrollment into `no-such-course` failed with `violates foreign key constraint "enrollments_course_id_fkey"`. The prompt changed to `course_catalog=!>`: the transaction was aborted, and even a harmless `SELECT count(*) FROM students` was rejected with `current transaction is aborted, commands ignored until end of transaction block`. After `ROLLBACK`, `SELECT count(*) FROM students WHERE email = 'madina@example.com'` returned **0**: the first insert was rolled back too, although it was correct on its own.
- **Window B saw 0 before COMMIT and 1 after COMMIT.** In window A both inserts (`web-security`) succeeded inside an open transaction (`=*>`). Window B, a separate connection, counted Madina: **0**. After `COMMIT` in window A, the same query in window B returned **1**, and both rows appeared at once. The tables then held 4 students and 7 enrollments. The isolation level is `read committed` (`SHOW default_transaction_isolation`): another client only ever sees committed data.
- **Without a transaction**, every `INSERT` would commit on its own (autocommit). After the failed second insert the database would keep Madina **without an enrollment**, half an operation. Worse, if the client retried the request, the student insert would now fail with `23505 students_email_key` (409), so the user could never finish enrolling without manual cleanup.

<details>
<summary>psql output</summary>

```
course_catalog=> BEGIN;
BEGIN
course_catalog=*> INSERT INTO students (name, email) VALUES ('Madina Ospanova', 'madina@example.com');
INSERT 0 1
course_catalog=*> INSERT INTO enrollments (course_id, student_id)
course_catalog-*> SELECT 'no-such-course', id FROM students WHERE email = 'madina@example.com';
ERROR:  insert or update on table "enrollments" violates foreign key constraint "enrollments_course_id_fkey"
DETAIL:  Key (course_id)=(no-such-course) is not present in table "courses".
course_catalog=!> SELECT count(*) FROM students;
ERROR:  current transaction is aborted, commands ignored until end of transaction block
course_catalog=!> ROLLBACK;
ROLLBACK
course_catalog=> SELECT count(*) FROM students WHERE email = 'madina@example.com';
 count
-------
     0

-- window A                                   -- window B
BEGIN;
INSERT INTO students ... 'Madina Ospanova' ;  
INSERT 0 1
INSERT INTO enrollments ... 'web-security' ;
INSERT 0 1
                                               SELECT count(*) FROM students WHERE email = 'madina@example.com';  -- 0
COMMIT;
                                               SELECT count(*) FROM students WHERE email = 'madina@example.com';  -- 1

course_catalog=> SELECT s.name, c.title FROM enrollments e JOIN students s ON s.id = e.student_id
                 JOIN courses c ON c.id = e.course_id WHERE s.email = 'madina@example.com';
      name       |          title
-----------------+-------------------------
 Madina Ospanova | Web Security Essentials
-- students 4, enrollments 7; default_transaction_isolation = read committed
```
</details>

After the experiment the clean state was restored with `schema.sql` + `seed.sql` (6 / 3 / 6).

## Self-review against the checklist

| What to check | Result |
|---------------|--------|
| Keys | **Yes.** Every table has a primary key (`courses.id` slug, `students.id` and `enrollments.id` identity). Both relationships have a foreign key: `enrollments.course_id → courses.id`, `enrollments.student_id → students.id`. |
| Types | **Yes.** Identifiers are `bigint` identity (the slug is `text`), the moment of enrollment is `timestamptz`, counters are `integer`, the flag is `boolean`. There is no money column; a price would be `numeric(10,2)`, never `float`. |
| Required values | **Yes.** All columns are `NOT NULL`: every field is required by the domain, and `description` is shown by the API. Optional values would need a reason; there are none, so NULL is allowed nowhere. |
| Constraints | **Yes.** `CHECK (credits > 0)`, `CHECK (likes >= 0)`, `CHECK (length(name) >= 2)`, `students_email_format` (bonus 5), `UNIQUE (email)`, `UNIQUE (course_id, student_id)`. They match the API: `students_name_check` mirrors Pydantic's `Field(min_length=2)`. |
| Deletion | **Yes, deliberate.** `ON DELETE RESTRICT` for courses (409 if enrollments exist), `ON DELETE CASCADE` for students (their enrollments go with them); both verified in the violation log, rows 10 and 11. |
| Normalization | **Yes.** Each fact is stored once: a title only in `courses`, a name and email only in `students`; `enrollments` holds only keys and the date. There are no lists in a cell: a student's courses are rows in `enrollments`, not an array. Bonus 1 shows the anomalies of the flat alternative. |
| Indexes and names | **Yes.** Indexes come automatically from the PKs and UNIQUEs; `enrollments_student_id_idx` was added for the foreign key. `course_id` is already covered by the unique pair's index (first column), so a separate index would be unneeded. Names are snake_case, tables plural (`courses`), foreign keys `<entity>_id`, constraints use PostgreSQL's default `<table>_<column>_<type>` scheme plus one explicit name, `students_email_format`. |

## Bonus

### Task 1. Normalization: three anomalies of a flat table

The flat table [`experiments/norm_demo.sql`](experiments/norm_demo.sql) repeats the student's name and email and the course's title and credits in every registration. Each experiment ran inside `BEGIN ... ROLLBACK` in the `norm_demo` database:

| Anomaly | What we did | What happened |
|---------|-------------|---------------|
| **Update** | renamed `modern-frontend` in Daniyar's row only | `SELECT DISTINCT` showed **two titles** for one course: "Modern Frontend: React & Next.js" and "Modern Frontend: React 19 & Next.js 16" |
| **Delete** | deleted the only registration in `backend-fastapi` | the **course itself disappeared** (0 rows): its title and credits lived only inside that registration |
| **Insert** | added the course `web-security`, which nobody has taken | we had to insert a row with an **empty student**: there is nowhere to keep a course without a registration |

How splitting into tables removes each one: the title is stored once, in `courses`, so renaming is a single `UPDATE` and there can't be two versions. Deleting an enrollment removes only the link row, and the course stays in `courses`. A new course is inserted into `courses` on its own, without a fake student. [`experiments/normalize.sql`](experiments/normalize.sql) moves the data with three `INSERT ... SELECT` (`GROUP BY` for students, `DISTINCT` for courses, `JOIN ... ON s.email = r.student_email` for enrollments). The result was 3 courses, 3 students, 6 enrollments, and the same six "name — title" pairs. Only three courses came across, because the three courses without registrations never existed in the flat table: that is the insert anomaly in action.

### Task 2. A lost update and a row lock

| Scheme | Window A | Window B | Result |
|--------|----------|----------|--------|
| read → compute in the program → write back | read 11, wrote `likes = 12` | read 11, wrote `likes = 12` | **12**: two likes, but one was lost |
| `SET likes = likes + 1` | `RETURNING` 12 | `RETURNING` 13 | **13**: both likes counted |
| `BEGIN; ... likes + 1` in A, not committed | returned 12, holds the row lock | the same `UPDATE` **waited** (still waiting after 3 s) | right after A's `COMMIT`, B answered **13** |

When the program reads the number, adds one, and writes it back, two requests that read at the same time both write the same value: a **lost update**. `likes = likes + 1` is computed by the database at the moment of writing, under a row lock: the second `UPDATE` waits until the first transaction ends, then re-reads the latest committed value (12) and writes 13. That's why the like route uses a single `UPDATE ... RETURNING` (if the program really must read first, it should use `SELECT ... FOR UPDATE`). The likes were reset to 11 afterwards.

### Task 3. Parameters instead of concatenation: SQL injection

The input `x' OR '1'='1` glued into the query text turns `WHERE id = 'x' OR '1'='1'` into a condition that is true for every row: the query returned **all 6 courses**. With `PREPARE by_id (text) AS SELECT id, title FROM courses WHERE id = $1;` the same string returned **0 rows**, and `EXECUTE by_id('api-design')` returned one course.

**Why the second variant is safe:** the query's structure is fixed when it is prepared, and the parameter is sent separately from the SQL text. The database always treats `$1` as one value of type `text`, never as SQL code, so quotes and `OR` inside it are just characters to compare with `id`. With concatenation, user input becomes part of the program. The drivers in week 7 (SQLAlchemy/psycopg) pass values the same way.

### Task 4. Two more queries

Added to `queries.sql` as queries 7 and 8:

```
-- 7. courses nobody is enrolled in        -- 8. students with more than one course
          id                                      name       | courses
----------------------                       ------------------+---------
 api-design                                   Daniyar Bekov    |       3
 databases-postgresql                         Aigerim Sadykova |       2
 web-security                                (2 rows)
(3 rows)
```

Query 7 uses `LEFT JOIN ... WHERE e.id IS NULL`, which keeps the courses with no matching enrollment (an anti-join). Query 8 uses `GROUP BY s.id ... HAVING count(*) > 1`: `WHERE` filters rows before grouping, `HAVING` filters the groups after.

### Task 5. A new rule for a live table: ALTER TABLE

```
course_catalog=> ALTER TABLE students
course_catalog->     ADD CONSTRAINT students_email_format CHECK (position('@' IN email) > 1);
ALTER TABLE
course_catalog=> INSERT INTO students (name, email) VALUES ('Test User', 'no-at-sign');
ERROR:  new row for relation "students" violates check constraint "students_email_format"
DETAIL:  Failing row contains (4, Test User, no-at-sign).
course_catalog=> INSERT INTO students (name, email) VALUES ('Test User', '@example.com');
ERROR:  new row for relation "students" violates check constraint "students_email_format"
DETAIL:  Failing row contains (5, Test User, @example.com).
```

`ALTER TABLE` first checked the three existing emails (all valid) and then applied the rule without recreating the table. `position('@' IN email) > 1` requires an `@` that is not the first character, so `@example.com` is rejected too. The same named constraint was added to `CREATE TABLE students` in `schema.sql`, so the repository matches the database. In a real project this would be an Alembic migration (week 7).

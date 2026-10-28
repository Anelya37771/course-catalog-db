# course-catalog-db

PostgreSQL schema for the course catalog (Lab 6, "Advanced Web Technologies").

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

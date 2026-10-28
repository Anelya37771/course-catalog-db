-- violations.sql: step 5 — every command below must fail with an error.
-- Run in psql:  \i experiments/violations.sql
-- Each command runs on its own (outside a transaction), so the data never changes.
\set VERBOSITY verbose

-- 1. NULL in a required column
INSERT INTO courses (id, title, description, credits)
VALUES ('x-test', NULL, 'Test', 3);

-- 2. zero credits
INSERT INTO courses (id, title, description, credits)
VALUES ('x-test', 'Test', 'Test', 0);

-- 3. a negative number of likes
UPDATE courses SET likes = -1 WHERE id = 'api-design';

-- 4. a too-short student name
INSERT INTO students (name, email) VALUES ('A', 'a@example.com');

-- 5. a duplicate email
INSERT INTO students (name, email)
VALUES ('Dup Student', 'aigerim@example.com');

-- 6. a duplicate course id
INSERT INTO courses (id, title, description, credits)
VALUES ('api-design', 'x', 'y', 1);

-- 7. enrolling a student in the same course again
INSERT INTO enrollments (course_id, student_id)
VALUES ('modern-frontend', 1);

-- 8. enrolling in a nonexistent course
INSERT INTO enrollments (course_id, student_id)
VALUES ('no-such-course', 1);

-- 9. enrolling a nonexistent student
INSERT INTO enrollments (course_id, student_id)
VALUES ('web-security', 999);

-- 10. deleting a course that has enrollments
DELETE FROM courses WHERE id = 'modern-frontend';

-- extra: a manual number in a GENERATED ALWAYS column (code 428C9, not class 23)
INSERT INTO students (id, name, email)
VALUES (100, 'Test Student', 'test@example.com');

\set VERBOSITY default

-- the data must be unchanged: 6, 3, 6
SELECT (SELECT count(*) FROM courses)     AS courses,
       (SELECT count(*) FROM students)    AS students,
       (SELECT count(*) FROM enrollments) AS enrollments;

-- normalize.sql: bonus task 1 — move the flat registrations table into
-- the normalized schema. Run in the norm_demo database, after norm_demo.sql
-- and schema.sql:  \i experiments/norm_demo.sql  \i schema.sql  \i experiments/normalize.sql

-- one row per student; numbers follow the order of the first registration
INSERT INTO students (name, email)
SELECT student_name, student_email FROM registrations
GROUP BY student_name, student_email
ORDER BY min(id);

-- one row per course; the flat table has no descriptions, so '' (still NOT NULL)
INSERT INTO courses (id, title, description, credits)
SELECT DISTINCT course_id, course_title, '', credits FROM registrations;

-- enrollments: find each student's new number by email
INSERT INTO enrollments (course_id, student_id)
SELECT r.course_id, s.id
FROM registrations r
JOIN students s ON s.email = r.student_email
ORDER BY r.id;

SELECT s.name, c.title
FROM enrollments e
JOIN students s ON s.id = e.student_id
JOIN courses  c ON c.id = e.course_id
ORDER BY e.id;

SELECT (SELECT count(*) FROM courses)     AS courses,
       (SELECT count(*) FROM students)    AS students,
       (SELECT count(*) FROM enrollments) AS enrollments;

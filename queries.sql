-- queries.sql: queries for the API routes (values are filled in as examples)
-- Queries that change data are wrapped in a transaction that rolls back,
-- so the file can be run as many times as you like.

-- 1. GET /courses?is_elective=false&sort=popular&page=1&page_size=3
--    OFFSET = (page - 1) * page_size = (1 - 1) * 3 = 0
SELECT id, title, credits, likes
FROM courses
WHERE is_elective = false
ORDER BY likes DESC, id      -- id breaks ties, so pages never overlap
LIMIT 3 OFFSET 0;

-- 1b. the same, page 2: OFFSET = (2 - 1) * 3 = 3
SELECT id, title, credits, likes
FROM courses
WHERE is_elective = false
ORDER BY likes DESC, id
LIMIT 3 OFFSET 3;

-- 2. GET /courses/{course_id}
SELECT id, title, credits, is_elective, likes
FROM courses
WHERE id = 'api-design';

-- 2b. no such course: 0 rows, the API answers 404
SELECT id, title, credits, is_elective, likes
FROM courses
WHERE id = 'no-such-course';

-- 3. POST /courses/{course_id}/like
BEGIN;
-- the counter is increased inside the command itself (no lost updates)
UPDATE courses SET likes = likes + 1
WHERE id = 'api-design'
RETURNING id, likes;

-- 3b. no such course: UPDATE 0, the API answers 404
UPDATE courses SET likes = likes + 1
WHERE id = 'no-such-course'
RETURNING id, likes;
ROLLBACK;

-- 4. POST /enrollments
BEGIN;
-- id and enrolled_at are filled in by the database
INSERT INTO enrollments (course_id, student_id)
VALUES ('web-security', 3)
RETURNING id, course_id, student_id;
ROLLBACK;

-- 5. GET /enrollments
SELECT e.id, s.name AS student, c.title AS course
FROM enrollments e
JOIN students s ON s.id = e.student_id
JOIN courses  c ON c.id = e.course_id
ORDER BY e.id;

-- 6. statistics: enrollments per course, including courses with none
--    count(e.id), not count(*): with LEFT JOIN a course without enrollments
--    still produces one row whose e.* columns are NULL
SELECT c.id, count(e.id) AS enrolled
FROM courses c
LEFT JOIN enrollments e ON e.course_id = c.id
GROUP BY c.id
ORDER BY enrolled DESC, c.id;

-- 7. (bonus) courses nobody is enrolled in, alphabetically
--    LEFT JOIN + IS NULL keeps only the courses with no matching enrollment
SELECT c.id
FROM courses c
LEFT JOIN enrollments e ON e.course_id = c.id
WHERE e.id IS NULL
ORDER BY c.id;

-- 8. (bonus) students enrolled in more than one course, most courses first
--    WHERE filters rows before grouping, HAVING filters the groups
SELECT s.name, count(*) AS courses
FROM students s
JOIN enrollments e ON e.student_id = s.id
GROUP BY s.id
HAVING count(*) > 1
ORDER BY courses DESC, s.name;

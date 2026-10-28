-- schema.sql: the course catalog database schema
-- The file can be run repeatedly: it first drops the old tables.
-- A teaching shortcut: real projects manage the schema with migrations.
DROP TABLE IF EXISTS enrollments, students, courses;

CREATE TABLE courses (
    id          text PRIMARY KEY,                         -- the course slug, e.g. 'modern-frontend'
    title       text NOT NULL,
    description text NOT NULL,
    credits     integer NOT NULL CHECK (credits > 0),     -- strictly greater than zero
    is_elective boolean NOT NULL DEFAULT false,
    likes       integer NOT NULL DEFAULT 0 CHECK (likes >= 0)
);

CREATE TABLE students (
    id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,  -- the database issues the number
    name  text NOT NULL CHECK (length(name) >= 2),          -- at least two characters
    email text NOT NULL UNIQUE,                             -- no two students share one
    -- bonus 5: an email must contain @, and not as the first character
    CONSTRAINT students_email_format CHECK (position('@' IN email) > 1)
);

CREATE TABLE enrollments (
    id          bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    -- a course that has enrollments can't be deleted
    course_id   text NOT NULL REFERENCES courses (id) ON DELETE RESTRICT,
    -- when a student is deleted, their enrollments are deleted too
    student_id  bigint NOT NULL REFERENCES students (id) ON DELETE CASCADE,
    enrolled_at timestamptz NOT NULL DEFAULT now(),
    -- a student enrolls in a course only once
    UNIQUE (course_id, student_id)
);

-- Index on the foreign key student_id (step 6): PostgreSQL doesn't create one.
-- It speeds up "one student's enrollments" and the ON DELETE CASCADE lookup.
CREATE INDEX enrollments_student_id_idx ON enrollments (student_id);

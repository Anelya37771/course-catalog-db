-- seed.sql: initial data (the courses come from data.py in Labs 4 and 5)
-- Run it right after schema.sql: the student numbers 1, 2, 3 assume fresh tables.

INSERT INTO courses (id, title, description, credits, is_elective, likes) VALUES
    ('modern-frontend', 'Modern Frontend: React & Next.js',
     'React 19, Server Components, and the App Router.', 5, false, 24),
    ('backend-fastapi', 'Backend Foundations: FastAPI',
     'Async REST APIs in Python with FastAPI and Pydantic.', 5, false, 19),
    ('databases-postgresql', 'Relational Databases: PostgreSQL',
     'Schemas, SQLAlchemy, and migrations with Alembic.', 5, false, 15),
    ('api-design', 'API Design: REST vs GraphQL',
     'Comparing REST and GraphQL in one hands-on project.', 4, true, 11),
    ('web-security', 'Web Security Essentials',
     'JWT/OAuth2, XSS, CSRF, and SQL injection defense.', 4, false, 21),
    ('ai-integration', 'AI/LLM Integration',
     'LLM features in an app via the OpenAI API.', 5, true, 32);

-- Three students. The id column is not specified: the database issues 1, 2, 3.
INSERT INTO students (name, email) VALUES
    ('Aigerim Sadykova', 'aigerim@example.com'),  -- id 1
    ('Daniyar Bekov',    'daniyar@example.com'),  -- id 2
    ('Asel Omarova',     'asel@example.com');     -- id 3

-- Six enrollments: the course slug and the student's number.
INSERT INTO enrollments (course_id, student_id) VALUES
    ('modern-frontend', 1),  -- Aigerim
    ('ai-integration',  1),  -- Aigerim
    ('modern-frontend', 2),  -- Daniyar
    ('backend-fastapi', 2),  -- Daniyar
    ('ai-integration',  2),  -- Daniyar
    ('ai-integration',  3);  -- Asel

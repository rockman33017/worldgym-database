ALTER TABLE sessions
    ADD COLUMN IF NOT EXISTS course_display_name varchar(200),
    ADD COLUMN IF NOT EXISTS instructor_display_name varchar(150),
    ADD COLUMN IF NOT EXISTS classroom_display_name varchar(150);

UPDATE sessions s
SET course_display_name = c.display_name
FROM courses c
WHERE c.id = s.course_id
  AND s.course_display_name IS NULL;

UPDATE sessions s
SET instructor_display_name = i.display_name
FROM instructors i
WHERE i.id = s.instructor_id
  AND s.instructor_display_name IS NULL;

UPDATE sessions s
SET classroom_display_name = c.display_name
FROM classrooms c
WHERE c.id = s.classroom_id
  AND s.classroom_display_name IS NULL;

ALTER TABLE sessions
    ALTER COLUMN course_display_name SET NOT NULL;

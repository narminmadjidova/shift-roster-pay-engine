-- Fails the build if any package compiled with errors (SQL*Plus only warns).
DECLARE
    l_bad NUMBER;
BEGIN
    SELECT COUNT(*) INTO l_bad FROM user_objects
     WHERE object_name IN ('SR_ROSTER', 'SR_PAY') AND status <> 'VALID';
    IF l_bad > 0 THEN
        RAISE_APPLICATION_ERROR(-20099, 'Invalid package(s) - run SHOW ERRORS / query USER_ERRORS');
    END IF;
END;
/

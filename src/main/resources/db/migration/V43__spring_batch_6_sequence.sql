-- Spring Batch 6 names the job instance sequence BATCH_JOB_INSTANCE_SEQ (Batch 5 used BATCH_JOB_SEQ); same rename as
-- org/springframework/batch/core/migration/6.0/migration-postgresql.sql. Grants on the sequence (the runtime role's
-- USAGE, SELECT, UPDATE from infra/postgres/app-role.sql) and its current value are kept by the rename.

ALTER SEQUENCE BATCH_JOB_SEQ RENAME TO BATCH_JOB_INSTANCE_SEQ;

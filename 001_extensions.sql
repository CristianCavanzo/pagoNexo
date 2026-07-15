-- Se ejecuta automáticamente la primera vez que se crea el contenedor
-- (docker-entrypoint-initdb.d solo corre en un volumen vacío).

CREATE EXTENSION IF NOT EXISTS pg_stat_statements;

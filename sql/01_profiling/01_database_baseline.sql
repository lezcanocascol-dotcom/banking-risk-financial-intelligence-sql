/*
Project: Banking Risk & Financial Intelligence
Module: 01 - Database Profiling
File: 01_database_baseline.sql

Objective:
Establish the structural and volumetric baseline of the
PKDD'99 banking dataset before performing transformations,
analytics or query optimization.

Database:
MySQL 8.0.43
*/


-- Verificar que la importación quedó íntegra --

USE banking_financial_sql;

SELECT COUNT(*) AS total_transactions
FROM trans;


-- Medir correctamente físico e índices --

SELECT
    table_name,
    engine,
    table_rows,
    ROUND(data_length / 1024 / 1024, 2) AS data_mb,
    ROUND(index_length / 1024 / 1024, 2) AS index_mb,
    ROUND((data_length + index_length) / 1024 / 1024, 2) AS total_mb
FROM information_schema.tables
WHERE table_schema = 'banking_financial_sql'
ORDER BY total_mb DESC;

-- Inventario completo de columnas --

SELECT
    table_name,
    ordinal_position,
    column_name,
    column_type,
    is_nullable,
    column_key,
    extra
FROM information_schema.columns
WHERE table_schema = 'banking_financial_sql'
ORDER BY
    table_name,
    ordinal_position;
    
-- Identificar las relaciones físicas del modelo --

SELECT
    table_name,
    column_name,
    constraint_name,
    referenced_table_name,
    referenced_column_name
FROM information_schema.key_column_usage
WHERE table_schema = 'banking_financial_sql'
  AND referenced_table_name IS NOT NULL
ORDER BY
    table_name,
    column_name;

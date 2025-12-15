/* ==========================================================================
   EVALUACIÓN SUMATIVA - GESTIÓN DE BIBLIOTECA
   ASIGNATURA: CONSULTA DE BASE DE DATOS - DUOC UC
   ALUMNO: Cristian Olivares Sandia
   ========================================================================== */

/* ==========================================================================
   SECCIÓN 1: ADMINISTRACIÓN DE SEGURIDAD (Ejecutar con SYSTEM)
   ========================================================================== */
ALTER SESSION SET "_ORACLE_SCRIPT" = TRUE;

-- 1. Limpieza de entorno (Evita errores si se re-ejecuta)
BEGIN
    BEGIN EXECUTE IMMEDIATE 'DROP USER PRY2205_USER1 CASCADE'; EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN EXECUTE IMMEDIATE 'DROP USER PRY2205_USER2 CASCADE'; EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN EXECUTE IMMEDIATE 'DROP ROLE PRY2205_ROL_D'; EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN EXECUTE IMMEDIATE 'DROP ROLE PRY2205_ROL_P'; EXCEPTION WHEN OTHERS THEN NULL; END;
END;
/

-- 2. Creación de Roles
CREATE ROLE PRY2205_ROL_D; -- Rol Desarrollador (Dueño)
CREATE ROLE PRY2205_ROL_P; -- Rol Programador (Consultor)

-- 3. Creación de Usuarios
CREATE USER PRY2205_USER1 IDENTIFIED BY "Duoc2024" DEFAULT TABLESPACE USERS QUOTA UNLIMITED ON USERS;
CREATE USER PRY2205_USER2 IDENTIFIED BY "Duoc2024" DEFAULT TABLESPACE USERS QUOTA UNLIMITED ON USERS;

-- 4. Asignación de Privilegios
-- Rol Desarrollador: Privilegios específicos (Principio de menor privilegio)
-- NOTA: Al tener CREATE TABLE, el usuario ya puede crear índices en sus propias tablas.
GRANT CREATE SESSION, CREATE TABLE, CREATE VIEW, CREATE SYNONYM, CREATE PUBLIC SYNONYM, DROP PUBLIC SYNONYM, CREATE PROCEDURE, CREATE SEQUENCE, CREATE TRIGGER TO PRY2205_ROL_D;

-- Rol Consultor: Privilegios necesarios para reportes
GRANT CREATE SESSION, CREATE TABLE, CREATE SEQUENCE, CREATE TRIGGER TO PRY2205_ROL_P;

-- 5. Asignación de Roles a Usuarios
-- Los usuarios heredan los permisos del rol, sin duplicidad directa.
GRANT PRY2205_ROL_D TO PRY2205_USER1;
GRANT PRY2205_ROL_P TO PRY2205_USER2;

COMMIT;


/* ==========================================================================
   SECCIÓN 2: LÓGICA DE NEGOCIO Y OPTIMIZACIÓN (Ejecutar con PRY2205_USER1)
   ========================================================================== */

-- **************************************************************************
-- Se asume la ejecución previa del script "Crea_Pobla_Tablas.sql"
-- para la creación de tablas y carga de datos en este esquema.
-- **************************************************************************

-- 1. Sinónimos Privados (Uso interno del esquema)
CREATE OR REPLACE SYNONYM SYN_ALUMNO FOR ALUMNO;
CREATE OR REPLACE SYNONYM SYN_CARRERA FOR CARRERA;
CREATE OR REPLACE SYNONYM SYN_LIBRO FOR LIBRO;
CREATE OR REPLACE SYNONYM SYN_PRESTAMO FOR PRESTAMO;
CREATE OR REPLACE SYNONYM SYN_REBAJA FOR REBAJA_MULTA;
CREATE OR REPLACE SYNONYM SYN_EJEMPLAR FOR EJEMPLAR;

-- 2. Sinónimos Públicos (Transparencia de Ubicación)
-- Se definen con el MISMO NOMBRE de la tabla para abstracción total hacia el Usuario 2.
CREATE OR REPLACE PUBLIC SYNONYM ALUMNO FOR PRY2205_USER1.ALUMNO;
CREATE OR REPLACE PUBLIC SYNONYM CARRERA FOR PRY2205_USER1.CARRERA;
CREATE OR REPLACE PUBLIC SYNONYM LIBRO FOR PRY2205_USER1.LIBRO;
CREATE OR REPLACE PUBLIC SYNONYM PRESTAMO FOR PRY2205_USER1.PRESTAMO;
CREATE OR REPLACE PUBLIC SYNONYM EJEMPLAR FOR PRY2205_USER1.EJEMPLAR;

-- 3. Permisos de Lectura para el Rol Consultor
GRANT SELECT ON ALUMNO TO PRY2205_ROL_P;
GRANT SELECT ON CARRERA TO PRY2205_ROL_P;
GRANT SELECT ON LIBRO TO PRY2205_ROL_P;
GRANT SELECT ON PRESTAMO TO PRY2205_ROL_P;
GRANT SELECT ON EJEMPLAR TO PRY2205_ROL_P;

-- 4. Índice de Optimización
-- Optimiza la búsqueda por rango de fechas requerida en el caso de negocio.
BEGIN
  EXECUTE IMMEDIATE 'CREATE INDEX IDX_PRESTAMO_FECHAS_OPT ON PRESTAMO (fecha_termino, fecha_entrega)';
EXCEPTION WHEN OTHERS THEN NULL; END;
/

-- 5. Vista de Multas
CREATE OR REPLACE VIEW VW_DETALLE_MULTAS AS
SELECT /*+ INDEX(p IDX_PRESTAMO_FECHAS_OPT) */ 
    p.prestamoid AS "ID_PRESTAMO",
    UPPER(a.nombre || ' ' || a.apaterno || ' ' || a.amaterno) AS "NOMBRE_ALUMNO",
    UPPER(c.descripcion) AS "NOMBRE_CARRERA",
    l.libroid AS "ID_LIBRO",
    TO_CHAR(l.precio, '$999,999') AS "VALOR_LIBRO",
    TO_CHAR(p.fecha_termino, 'DD/MM/YYYY') AS "FECHA_TERMINO",
    TO_CHAR(p.fecha_entrega, 'DD/MM/YYYY') AS "FECHA_ENTREGA",
    (p.fecha_entrega - p.fecha_termino) AS "DIAS_ATRASO",
    TO_CHAR(ROUND((l.precio * 0.03) * (p.fecha_entrega - p.fecha_termino)), '$999,999') AS "VALOR_MULTA",
    TO_CHAR(NVL(rm.porc_rebaja_multa, 0)) || '%' AS "PORCENTAJE_REBAJA_MULTA",
    TO_CHAR(ROUND(((l.precio * 0.03) * (p.fecha_entrega - p.fecha_termino)) - NVL(((l.precio * 0.03) * (p.fecha_entrega - p.fecha_termino)) * (rm.porc_rebaja_multa / 100), 0)), '$999,999') AS "VALOR_REBAJADO"
FROM 
    SYN_PRESTAMO p
    JOIN SYN_ALUMNO a ON p.alumnoid = a.alumnoid
    JOIN SYN_CARRERA c ON a.carreraid = c.carreraid
    JOIN SYN_LIBRO l ON p.libroid = l.libroid
    LEFT JOIN SYN_REBAJA rm ON c.carreraid = rm.carreraid
WHERE 
    EXTRACT(YEAR FROM p.fecha_termino) = EXTRACT(YEAR FROM SYSDATE) - 2
    AND p.fecha_entrega > p.fecha_termino
ORDER BY 
    p.fecha_entrega DESC;


/* ==========================================================================
   SECCIÓN 3: INFORME DE STOCK (Ejecutar con PRY2205_USER2)
   ========================================================================== */

-- 1. Limpieza de objetos propios
BEGIN
    BEGIN EXECUTE IMMEDIATE 'DROP TABLE CONTROL_STOCK_LIBROS'; EXCEPTION WHEN OTHERS THEN NULL; END;
    BEGIN EXECUTE IMMEDIATE 'DROP SEQUENCE SEQ_CONTROL_STOCK'; EXCEPTION WHEN OTHERS THEN NULL; END;
END;
/

-- 2. Creación de Objetos para el Reporte
CREATE SEQUENCE SEQ_CONTROL_STOCK START WITH 1 INCREMENT BY 1 NOCACHE;

CREATE TABLE CONTROL_STOCK_LIBROS (
    ID_CONTROL          NUMBER PRIMARY KEY,
    ID_LIBRO            NUMBER,
    NOMBRE_LIBRO        VARCHAR2(100),
    TOTAL_EJEMPLARES    NUMBER,
    EN_PRESTAMO         NUMBER,
    DISPONIBLES         NUMBER,
    PORCENTAJE_PRESTAMO NUMBER,
    STOCK_CRITICO       CHAR(1) 
);

-- 3. Poblado con Lógica de Negocio
-- Se utiliza acceso directo a los nombres de tablas gracias a los Sinónimos Públicos.
INSERT INTO CONTROL_STOCK_LIBROS
SELECT 
    SEQ_CONTROL_STOCK.NEXTVAL AS ID_CONTROL,
    main.libroid,
    main.nombre_libro,
    main.total_stock,
    main.prestados,
    main.disponibles,
    ROUND( (main.prestados / NULLIF(main.total_stock, 0)) * 100 ) AS PORCENTAJE_PRESTAMO,
    
    -- LÓGICA AJUSTADA (Feedback Docente):
    -- Stock Crítico se define estrictamente menor a 2.
    -- Si disponibles < 2 (0 o 1) -> 'S' (Sí, es crítico).
    -- Si disponibles >= 2        -> 'N' (No, es suficiente).
    CASE 
        WHEN main.disponibles < 2 THEN 'S'
        ELSE 'N'
    END AS STOCK_CRITICO
FROM (
    SELECT 
        l.libroid,
        UPPER(l.nombre_libro) AS nombre_libro,
        (SELECT COUNT(*) FROM EJEMPLAR e WHERE e.libroid = l.libroid) AS total_stock,
        (SELECT COUNT(*) FROM PRESTAMO p_act WHERE p_act.libroid = l.libroid AND p_act.fecha_entrega IS NULL) AS prestados,
        (SELECT COUNT(*) FROM EJEMPLAR e WHERE e.libroid = l.libroid) - 
        (SELECT COUNT(*) FROM PRESTAMO p_act WHERE p_act.libroid = l.libroid AND p_act.fecha_entrega IS NULL) AS disponibles
    FROM 
        PRESTAMO p
        JOIN LIBRO l ON p.libroid = l.libroid
    WHERE 
        EXTRACT(YEAR FROM p.fecha_inicio) = EXTRACT(YEAR FROM SYSDATE) - 2
        AND p.empleadoid IN (150, 180, 190)
    GROUP BY 
        l.libroid, l.nombre_libro
) main;

COMMIT;

-- 4. Visualización del Reporte
SET LINESIZE 200;
COLUMN ID_CONTROL FORMAT 999999 HEADING 'ID_CONTROL';
COLUMN NOMBRE_LIBRO FORMAT A40 HEADING 'NOMBRE_LIBRO';
COLUMN STOCK_CRITICO FORMAT A13 HEADING 'STOCK_CRITICO';

SELECT * FROM CONTROL_STOCK_LIBROS ORDER BY ID_CONTROL;
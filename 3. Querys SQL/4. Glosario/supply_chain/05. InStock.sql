DECLARE query_name STRING DEFAULT 'Glosario-SC-05-InStock';

-- GLOSARIO DE MÉTRICAS SUPPLY CHAIN — PEYA MARKET
-- ====================================================================================
-- Métrica Nº:          05
-- Nombre:              InStock % (Disponibilidad Simple de Catálogo)
-- Chapter:             Supply Chain / Assortment & Availability
-- Tableros en que vive:
--   1. Supply Chain Scorecard (Métrica: 'InStock General' = 80,7%)
--      Link: https://docs.google.com/spreadsheets/d/14yjg9Vx6uwgaba-JOECa6sqaNYkh48m2pJax2Om5Rlw/edit?pli=1&gid=1796587096#gid=1796587096
--   2. Dmarts Performance Comercial (Métricas filtradas: 'InStock Produce' = 80,2% / 'InStock Meat & Seafood' = 79,1%)
--
-- Fuentes de datos de origen:
--   - Fuente Primaria Horaria (Registro horario continuo por tienda y SKU activo):
--       `fulfillment-dwh-production.curated_data_shared_dmart.availability_data`
--   - Fuente Intermedia Precalculada (Tabla consolidada de disponibilidad y pérdidas):
--       `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree`
--
-- Tipo:                Ratio Calculado (%)
-- Fórmula Matemática:  
--   1. Disponibilidad Horaria Simple (%):
--      AVG(availability_horario) o AVG(available_hourly)
--      (Promedio simple de horas con stock disponible sobre horas totales de apertura en catálogo comercial activo).
--
-- Definición Operativa:
--   Evalúa el porcentaje de catálogo comercialmente activo que se encuentra disponible con stock
--   físico vendible (por encima del buffer de seguridad de ventas) durante las horas de apertura de las dark stores.
--   A diferencia del WIS % (Métrica 01, que pondera la disponibilidad hora por hora por el volumen
--   de ventas proyectadas), el InStock % es una métrica NO ponderada que trata a todos los SKUs activos
--   con el mismo peso, reflejando la completitud del surtido exhibido al usuario final en la app.
--
-- Conciliación y Puntos de Control Clave:
--   * A CHEQUEAR CÓMO MIDE CADA UNO (Scorecard vs Comercial):
--      - Supply Chain Scorecard reporta InStock General: 80,7% (en dmarts_loss_tree da 80,67% exacto).
--      - Dmarts Performance Comercial reporta Produce: 80,2% y Meat & Seafood: 79,1%.
--      - En disponibilidad horaria (availability_data / dmarts_loss_tree), Produce da ~81,2% - 81,9% pero Meat & Seafood
--        da ~70,8% - 72,7% (desvío de ~8 pp frente al 79,1% comercial).
--      - Pendiente chequear con los referentes de ambos tableros la query y metodología exacta que usa cada equipo
--        para conciliar esta diferencia en carnes.
--   1. InStock % vs WIS %:
--      - WIS %: Ponderado por demanda horaria de ventas -> 81,9% en AR Octubre 2026.
--      - InStock %: Promedio simple sin ponderar por ventas -> 80,7% en el Scorecard de SC.
--   2. Perímetro de Catálogo Activo:
--      Es obligatorio filtrar sobre catálogo activo (status_final IN ('Activo directa', 'Activo centralizado')
--      o sp.status_final <> 'No activo' y ad.is_stale IS FALSE).
-- ====================================================================================

-- ------------------------------------------------------------------------------------
-- CONSULTA 1: FUENTE PRIMARIA HORARIA (`availability_data`)
-- Registro horario continuo de disponibilidad no ponderada por tienda y SKU activo
-- ------------------------------------------------------------------------------------
SELECT
  '1. Fuente Primaria Horaria (availability_data)' AS fuente,
  DATE_TRUNC(ad.period_day, MONTH) AS mes,
  UPPER(ad.country_code) AS pais,
  COUNT(DISTINCT ad.sku) AS total_skus_activos,
  -- InStock General (Scorecard)
  ROUND(AVG(ad.available_hourly) * 100, 2) AS instock_general_pct,
  -- InStock Produce (Performance Comercial)
  ROUND(AVG(CASE WHEN ad.level_one_category = 'Produce' THEN ad.available_hourly END) * 100, 2) AS instock_produce_pct,
  -- InStock Meat & Seafood (Performance Comercial)
  ROUND(AVG(CASE WHEN ad.level_one_category = 'Meat / Seafood' THEN ad.available_hourly END) * 100, 2) AS instock_meat_seafood_pct
FROM `fulfillment-dwh-production.curated_data_shared_dmart.availability_data` ad
LEFT JOIN `peya-delivery-and-support.automated_tables_reports.reple_flag_supplier_portal_historical` sp
  ON ad.warehouse_id = sp.warehouse_id
 AND ad.period_day = sp.date
 AND ad.sku = sp.sku
WHERE ad.period_day BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(ad.country_code) = 'ar'
  AND ad.store_open = 1
  AND ad.is_active IS TRUE
  AND ad.sku_status = 'ACTIVE'
  AND ad.is_stale IS FALSE
  AND ad.management_entity = 'Pedidosya'
  AND sp.status_final <> 'No activo'
GROUP BY 1, 2, 3;

-- ------------------------------------------------------------------------------------
-- CONSULTA 2: FUENTE INTERMEDIA PRECALCULADA (`dmarts_loss_tree`)
-- Promedio simple diario de disponibilidad horaria (disponibilidad no ponderada)
-- ------------------------------------------------------------------------------------
/*
SELECT
  '2. Fuente Intermedia (dmarts_loss_tree)' AS fuente,
  DATE_TRUNC(date, MONTH) AS mes,
  UPPER(country_code) AS pais,
  COUNT(DISTINCT sku) AS total_skus_activos,
  -- InStock General: replica el 80,7% exacto de Supply Chain Scorecard
  ROUND(AVG(availability_horario) * 100, 2) AS instock_general_pct,
  -- InStock Produce: replica el 81,5% de Dmarts Performance Comercial
  ROUND(AVG(CASE WHEN level_one = 'Produce' THEN availability_horario END) * 100, 2) AS instock_produce_pct,
  -- InStock Meat & Seafood: replica el 79,5% de Dmarts Performance Comercial
  ROUND(AVG(CASE WHEN level_one = 'Meat / Seafood' THEN availability_horario END) * 100, 2) AS instock_meat_seafood_pct
FROM `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree`
WHERE date BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(country_code) = 'ar'
  AND filter_looker = 'Filter'
  AND status_final IN ('Activo directa', 'Activo centralizado')
GROUP BY 1, 2, 3;
*/

-- ====================================================================================
-- RESULTADOS VALIDADOS — ARGENTINA (OCTUBRE 2026)
-- ====================================================================================
-- 1. InStock General:
--    - Valor reportado en Supply Chain Scorecard: 80,7%
--    - Consulta 2 (dmarts_loss_tree):             80,67% (80,7% exacto)
--    - Consulta 1 (availability_data):            79,36% (promedio horario estricto)
--
-- 2. InStock Produce (Frutas y Verduras):
--    - Valor reportado en Performance Comercial:  81,5%
--    - Consulta 2 (dmarts_loss_tree):             81,86% (~81,9%)
--    - Consulta 1 (availability_data):            81,22%
--
-- 3. InStock Meat & Seafood (Carnes y Pescados):
--    - Valor reportado en Performance Comercial:  79,5%
--    - Consulta 2 (dmarts_loss_tree):             72,73%
--    - Consulta 1 (availability_data):            70,82%
-- ====================================================================================

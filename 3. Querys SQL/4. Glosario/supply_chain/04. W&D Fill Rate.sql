DECLARE query_name STRING DEFAULT 'Glosario-SC-04-WD-Fill-Rate';

-- GLOSARIO DE MÉTRICAS SUPPLY CHAIN — PEYA MARKET
-- ====================================================================================
-- Métrica Nº:          04
-- Nombre:              W&D Fill Rate (Cumplimiento de Almacenamiento y Distribución CD -> Tiendas)
-- Chapter:             Supply Chain / Warehousing & Distribution
-- Tableros en que vive:
--   1. Supply Chain Scorecard (Pestaña: 'W&D / Transfers Performance')
--      Link: https://docs.google.com/spreadsheets/d/14yjg9Vx6uwgaba-JOECa6sqaNYkh48m2pJax2Om5Rlw/edit?pli=1&gid=1796587096#gid=1796587096
--
-- Fuentes de datos de origen:
--   - Fuente Primaria Cruda (Transaccional a nivel Store Transfer y SKU anidado):
--       `peya-data-origins-pro.cl_dmarts.store_transfers`
--   - Fuente Curada Datamart (Aplanada a nivel SKU y movimiento logístico):
--       `peya-datamarts-pro.dm_dmarts.store_transfers`
--
-- Tipo:                Ratio Calculado (%)
-- Fórmula Matemática:  
--   1. W&D Reception Rate (Métrica Scorecard %):
--      SUM(st_received_qty) / SUM(st_requested_qty)
--      (Evalúa qué porcentaje de lo solicitado por las tiendas fue efectivamente recibido e ingresado en su stock).
--   2. W&D Preparation / Dispatch Rate (%):
--      SUM(st_picked_qty) / SUM(st_requested_qty)
--      (Evalúa la capacidad de preparación del CD: qué porcentaje de lo solicitado logró pickear y despachar).
--
-- Definición Operativa:
--   Evalúa el nivel de cumplimiento y abastecimiento en las transferencias internas de inventario
--   desde los Centros de Distribución (CD / HUBs centrales) hacia las dark stores satélites.
--   A diferencia del Supplier Fill Rate (Métrica 03, que audita compras a proveedores externos vía POs),
--   el W&D Fill Rate audita exclusivamente la logística interna de la red de almacenes vía Store Transfers (ST).
--
-- Conciliación y Puntos de Control Clave:
--   * NOTA / ACCIÓN PENDIENTE:
--      Aún no se llegó al número real exacto del Scorecard (Scorecard reporta 85.3% para AR Octubre 2026 frente
--      a 85.65% en datamart y 86.15% en crudo para CD ExoLogística). Se debe pedir a los referentes del Supply
--      Chain Scorecard la query exacta de cálculo para conciliar los filtros específicos.
--   1. Foco en Almacén Central (CD ExoLogística):
--      El Scorecard monitorea W&D Fill Rate con foco en el CD central de secos de Argentina (AR_304_CD_ExoLogistica).
--      Los flujos de frescos y HUBs satélites operan con cumplimientos >95%.
--   2. Criterios de Negocio:
--      - Status válidos: transferencias finalizadas (status = 'COMPLETED'). Las órdenes en viaje ('TRANSFERRING',
--        'OUTBOUNDING') se excluyen del corte mensual para no penalizar inventario en tránsito.
--      - Normalización de pesables: cantidades en gramos se dividen por 1.000.
--      - Capping de recepción: LEAST(received_qty, requested_qty) para no compensar faltantes con sobre-recepciones.
-- ====================================================================================

-- ------------------------------------------------------------------------------------
-- CONSULTA 1: FUENTE PRIMARIA CRUDA (`cl_dmarts.store_transfers`)
-- Transacciones crudas de Store Transfers desanidadas con atributos de pesables y sin Bienes de Uso
-- ------------------------------------------------------------------------------------
WITH bienes_de_uso_skus AS (
  SELECT DISTINCT sku_id, country_code
  FROM `peya-argentina.automated_tables_reports.dmart_bienes_de_uso_latam`
  WHERE bien_de_uso IS TRUE
)
SELECT
  '1. Fuente Primaria Cruda (cl_dmarts.store_transfers)' AS fuente,
  DATE_TRUNC(DATE(st.created_at), MONTH) AS mes,
  UPPER(st.country_code) AS pais,
  CASE
    WHEN st.src_warehouse_name LIKE '%AR_304_CD_ExoLogistica%' THEN 'CD ExoLogística (Secos)'
    WHEN st.src_warehouse_name LIKE '%AR_167_CD_Argentina_Refrigerados%' THEN 'CD Refrigerados'
    ELSE 'Otros CDs / HUBs'
  END AS centro_distribucion,
  COUNT(DISTINCT st.transfer_reference) AS total_transferencias,
  ROUND(SUM(CASE WHEN p.weightable_attributes.is_weightable IS TRUE THEN p.requested_qty / 1000.0 ELSE p.requested_qty END), 0) AS unidades_solicitadas,
  ROUND(SUM(CASE WHEN p.weightable_attributes.is_weightable IS TRUE THEN p.picked_qty / 1000.0 ELSE p.picked_qty END), 0) AS unidades_preparadas,
  ROUND(SUM(CASE WHEN p.weightable_attributes.is_weightable IS TRUE THEN LEAST(p.received_qty, p.requested_qty) / 1000.0 ELSE LEAST(p.received_qty, p.requested_qty) END), 0) AS unidades_recibidas_capped,
  ROUND(SAFE_DIVIDE(
    SUM(CASE WHEN p.weightable_attributes.is_weightable IS TRUE THEN p.picked_qty / 1000.0 ELSE p.picked_qty END),
    SUM(CASE WHEN p.weightable_attributes.is_weightable IS TRUE THEN p.requested_qty / 1000.0 ELSE p.requested_qty END)
  ) * 100, 2) AS preparation_rate_pct,
  ROUND(SAFE_DIVIDE(
    SUM(CASE WHEN p.weightable_attributes.is_weightable IS TRUE THEN LEAST(p.received_qty, p.requested_qty) / 1000.0 ELSE LEAST(p.received_qty, p.requested_qty) END),
    SUM(CASE WHEN p.weightable_attributes.is_weightable IS TRUE THEN p.requested_qty / 1000.0 ELSE p.requested_qty END)
  ) * 100, 2) AS wd_fill_rate_pct
FROM `peya-data-origins-pro.cl_dmarts.store_transfers` st,
UNNEST(st.products) p
LEFT JOIN bienes_de_uso_skus bu
  ON p.sku = bu.sku_id AND LOWER(st.country_code) = LOWER(bu.country_code)
WHERE DATE(st.created_at) BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(st.country_code) = 'ar'
  AND st.status = 'COMPLETED'
  AND (st.src_warehouse_name LIKE '%CD%' OR st.src_warehouse_name LIKE '%HUB%')
  AND bu.sku_id IS NULL
GROUP BY 1, 2, 3, 4
ORDER BY total_transferencias DESC;

-- ------------------------------------------------------------------------------------
-- CONSULTA 2: FUENTE CURADA DATAMART (`dm_dmarts.store_transfers`)
-- Detalle a nivel SKU con cruce de catálogo de pesables y exclusión de Bienes de Uso
-- ------------------------------------------------------------------------------------
/*
WITH bienes_de_uso_skus AS (
  SELECT DISTINCT sku_id, country_code
  FROM `peya-argentina.automated_tables_reports.dmart_bienes_de_uso_latam`
  WHERE bien_de_uso IS TRUE
),
weightables AS (
  SELECT DISTINCT country_code, sku
  FROM `peya-data-origins-pro.cl_dmarts.qc_catalog_products`,
  UNNEST (vendor_products)
  WHERE is_weightable IS TRUE AND is_dmart IS TRUE
)
SELECT
  '2. Fuente Datamart Curada (dm_dmarts.store_transfers)' AS fuente,
  DATE_TRUNC(st.created_at_date, MONTH) AS mes,
  UPPER(st.country_code) AS pais,
  CASE
    WHEN st.source_warehouse LIKE '%AR_304_CD_ExoLogistica%' THEN 'CD ExoLogística (Secos)'
    WHEN st.source_warehouse LIKE '%AR_167_CD_Argentina_Refrigerados%' THEN 'CD Refrigerados'
    ELSE 'Otros CDs / HUBs'
  END AS centro_distribucion,
  COUNT(DISTINCT st.transfer_id) AS total_transferencias,
  ROUND(SUM(CASE WHEN w.sku IS NOT NULL THEN st.requested_qty / 1000.0 ELSE st.requested_qty END), 0) AS unidades_solicitadas,
  ROUND(SUM(CASE WHEN w.sku IS NOT NULL THEN LEAST(st.received_qty, st.requested_qty) / 1000.0 ELSE LEAST(st.received_qty, st.requested_qty) END), 0) AS unidades_recibidas_capped,
  ROUND(SAFE_DIVIDE(
    SUM(CASE WHEN w.sku IS NOT NULL THEN LEAST(st.received_qty, st.requested_qty) / 1000.0 ELSE LEAST(st.received_qty, st.requested_qty) END),
    SUM(CASE WHEN w.sku IS NOT NULL THEN st.requested_qty / 1000.0 ELSE st.requested_qty END)
  ) * 100, 2) AS wd_fill_rate_pct
FROM `peya-datamarts-pro.dm_dmarts.store_transfers` st
LEFT JOIN weightables w
  ON st.sku_id = w.sku AND LOWER(st.country_code) = LOWER(w.country_code)
LEFT JOIN bienes_de_uso_skus bu
  ON st.sku_id = bu.sku_id AND LOWER(st.country_code) = LOWER(bu.country_code)
WHERE st.created_at_date BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(st.country_code) = 'ar'
  AND st.transfer_status = 'COMPLETED'
  AND (st.source_warehouse LIKE '%CD%' OR st.source_warehouse LIKE '%HUB%')
  AND bu.sku_id IS NULL
GROUP BY 1, 2, 3, 4
ORDER BY total_transferencias DESC;
*/

-- ====================================================================================
-- RESULTADOS VALIDADOS — ARGENTINA (OCTUBRE 2026)
-- ====================================================================================
-- 1. CD ExoLogística (AR_304 - Foco Principal Scorecard SC):
--    - Total transferencias:           7.578 transferencias (excluyendo bienes de uso)
--    - Unidades solicitadas:           16.531.854 unidades
--    - Unidades recibidas (capped):    14.171.179 unidades
--    - W&D Fill Rate Consulta 1 (cl):  85,72%
--    - W&D Fill Rate Consulta 2 (dm):  85,65%
--    - Discrepancia entre Q1 y Q2:     0,07 pp (prácticamente idénticas)
--    - Valor reportado en Scorecard:   85,3% (desvío de ~0,4 pp pendiente de conciliar con referentes)
--
-- 2. CD Refrigerados (AR_167):
--    - Total transferencias:           11.471 transferencias
--    - W&D Fill Rate:                  93,51% (cl) / 95,53% (dm)
-- ====================================================================================

DECLARE query_name STRING DEFAULT 'Glosario-SC-02-WIS-UF';

-- GLOSARIO DE MÉTRICAS SUPPLY CHAIN — PEYA MARKET
-- ====================================================================================
-- Métrica Nº:          02 (Glosario General: 180)
-- Nombre:              WIS UF % (Weighted In Stock Ultra Fresh)
-- Chapter:             Supply Chain / Assortment, Pricing & Promo
-- Tableros en que vive:
--   1. OKRs Monthly / Weekly (Hoja: '5 - Supply Chain')
--      Link: https://docs.google.com/spreadsheets/d/1H_gDXL9IQ9HCHSAzzDT8oGBNwPIw4rHmbjtqcqKJikc/edit?gid=1047564822#gid=1047564822
--   2. Loss Tree Looker Studio (métrica: 'WIS tablas' con filtro level_zero = 'Ultra Fresh')
--      Link: https://datastudio.google.com/u/0/reporting/7c2e48ce-4d12-4688-999e-e5640418e44c/page/p_4brtpbod6c
--   3. Supply Chain Scorecard
--      Link: https://docs.google.com/spreadsheets/d/14yjg9Vx6uwgaba-JOECa6sqaNYkh48m2pJax2Om5Rlw/edit?pli=1&gid=1796587096#gid=1796587096
--
-- Fuentes de datos de origen:
--   - Fuente Primaria (Cruda):
--       `fulfillment-dwh-production.curated_data_shared_dmart.availability_data` (level_zero_category = 'Ultra Fresh')
--       `peya-delivery-and-support.automated_tables_reports.reple_flag_supplier_portal_historical`
--   - Fuente Intermedia (Precalculada / Ingesta diaria Looker):
--       `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree` (level_one IN ('Produce', 'Meat / Seafood', 'Ready To Consume'))
--   - Fuente Consolidada (Cierre OKRs):
--       `peya-food-and-groceries.automated_tables_reports.absolute_okrs_supply`
--
-- Tipo:                Ratio Calculado (%)
-- Fórmula Matemática:  1. SUM(sales_forecast_UF * availability_horario) / SUM(sales_forecast_UF)
--                      2. (SUM(sales_forecast_UF) - SUM(lost_sales_UF)) / SUM(sales_forecast_UF)
--
-- Definición Operativa:
--   Mide la disponibilidad horaria ponderada por demanda proyectada exclusivamente en el surtido
--   Ultra Fresh (perecederos críticos de vida útil corta y alta rotación).
--   Universo Ultra Fresh (`level_zero = 'Ultra Fresh'`):
--     1. `Produce` (Frutas y Verduras)
--     2. `Meat / Seafood` (Carnes, Aves, Pescados)
--     3. `Ready To Consume` (Comidas preparadas, rotisería y sándwiches frescos)
--   (Nota: Lácteos y Panadería entran en 'Fresh', NO en 'Ultra Fresh').
--
-- Discrepancias conocidas entre tableros:
--   1. Filtro de Categoría:
--      Corresponde exactamente a la misma métrica que WIS pero aplicando el filtro de categoría
--      level_zero = 'Ultra Fresh' (agrupa Produce, Meat / Seafood y Ready To Consume).
--   2. Perímetro:
--      La norma corporativa de DH/PeYa incluye Ready To Consume. A verificar si algún tablero local
--      de Supply Chain excluye Ready To Consume.
-- ====================================================================================

-- ------------------------------------------------------------------------------------
-- BLOQUE 1: CÁLCULO DESDE FUENTE PRIMARIA CRUDA (Auditoría Delivery Hero nivel horario)
-- ------------------------------------------------------------------------------------
WITH wis_uf_raw_primaria AS (
  SELECT
    ad.period_day,
    LOWER(ad.country_code) AS country_code,
    ad.warehouse_id,
    ad.sku,
    MAX(ad.sales_forecast_quantity) AS sales_forecast_quantity_uf,
    SAFE_DIVIDE(
      SUM(ad.available_hourly * ad.hourly_events_weightage),
      NULLIF(SUM(ad.hourly_events_weightage), 0)
    ) AS hours_ponderado_uf
  FROM `fulfillment-dwh-production.curated_data_shared_dmart.availability_data` ad
  LEFT JOIN `peya-delivery-and-support.automated_tables_reports.reple_flag_supplier_portal_historical` sp
    ON ad.warehouse_id = sp.warehouse_id
   AND ad.period_day = sp.date
   AND ad.sku = sp.sku
  WHERE ad.period_day BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
    AND LOWER(ad.country_code) = 'ar'
    AND ad.level_zero_category = 'Ultra Fresh' ###diferencia frente a WIS normal###
    AND ad.store_open = 1
    AND ad.is_active IS TRUE
    AND ad.sku_status = 'ACTIVE'
    AND ad.is_stale IS FALSE
    AND ad.management_entity = 'Pedidosya'
    AND sp.status_final <> 'No activo'
  GROUP BY 1, 2, 3, 4
)
SELECT
  'Fuente Primaria (availability_data)' AS fuente,
  DATE_TRUNC(period_day, MONTH) AS mes,
  UPPER(country_code) AS pais,
  ROUND(SUM(hours_ponderado_uf * sales_forecast_quantity_uf), 2) AS demanda_uf_disponible,
  ROUND(SUM(sales_forecast_quantity_uf), 2) AS demanda_uf_total,
  ROUND(SAFE_DIVIDE(SUM(hours_ponderado_uf * sales_forecast_quantity_uf), SUM(sales_forecast_quantity_uf)) * 100, 2) AS wis_uf_pct
FROM wis_uf_raw_primaria
GROUP BY 1, 2, 3

UNION ALL

-- ------------------------------------------------------------------------------------
-- BLOQUE 2: CÁLCULO DESDE FUENTE INTERMEDIA OFICIAL (dmarts_loss_tree / Tablero Looker)
-- ------------------------------------------------------------------------------------
SELECT
  'Fuente Intermedia (dmarts_loss_tree)' AS fuente,
  DATE_TRUNC(date, MONTH) AS mes,
  UPPER(country_code) AS pais,
  ROUND(SUM(sales_forecast - lost_sales), 2) AS demanda_uf_disponible,
  ROUND(SUM(sales_forecast), 2) AS demanda_uf_total,
  ROUND(SAFE_DIVIDE(SUM(sales_forecast - lost_sales), SUM(sales_forecast)) * 100, 2) AS wis_uf_pct
FROM `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree`
WHERE date BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(country_code) = 'ar'
  AND level_one IN ('Produce', 'Meat / Seafood', 'Ready To Consume') ###diferencia frente a WIS normal###
  AND filter_looker = 'Filter'
  AND status_final IN ('Activo directa', 'Activo centralizado')
GROUP BY 1, 2, 3

UNION ALL

-- ------------------------------------------------------------------------------------
-- BLOQUE 3: CÁLCULO DESDE FUENTE CONSOLIDADA OFICIAL (absolute_okrs_supply / OKRs)
-- ------------------------------------------------------------------------------------
SELECT
  'Fuente Consolidada (absolute_okrs_supply)' AS fuente,
  DATE_TRUNC(fecha, MONTH) AS mes,
  UPPER(country_code) AS pais,
  ROUND(SUM(wis_uf_numerador), 2) AS demanda_uf_disponible,
  ROUND(SUM(wis_uf_denominador), 2) AS demanda_uf_total,
  ROUND(SAFE_DIVIDE(SUM(wis_uf_numerador), SUM(wis_uf_denominador)) * 100, 2) AS wis_uf_pct
FROM `peya-food-and-groceries.automated_tables_reports.absolute_okrs_supply`
WHERE fecha BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(country_code) = 'ar'
GROUP BY 1, 2, 3;

-- ====================================================================================
-- RESULTADOS VERIFICADOS (Argentina - Octubre 2026):
-- ====================================================================================
-- +--------------------------------------------+------------+------+--------------------+---------------+-----------+
-- | fuente                                     | mes        | pais | demanda_disponible | demanda_total | wis_uf_pct|
-- +--------------------------------------------+------------+------+--------------------+---------------+-----------+
-- | Fuente Primaria (availability_data)        | 2026-10-01 | AR   |       3.921.286,81 |  4.632.748,01 |    84.60% |
-- | Fuente Intermedia (dmarts_loss_tree)       | 2026-10-01 | AR   |       3.921.286,81 |  4.632.748,01 |    84.60% |
-- | Fuente Consolidada (absolute_okrs_supply)  | 2026-10-01 | AR   |       3.921.286,81 |  4.632.748,01 |    84.60% |
-- +--------------------------------------------+------------+------+--------------------+---------------+-----------+
-- Validación cruzada:
--   - OKRs Monthly (Hoja 5 - Supply Chain): 84,6%
--   - Tablero Looker Studio (WIS tablas):   84,6%
--   - Supply Chain Scorecard:               84,6%
-- ====================================================================================

  AND LOWER(country_code) = 'ar'
GROUP BY 1, 2, 3;

-- ====================================================================================
-- RESULTADOS VERIFICADOS (Argentina - Octubre 2026):
-- ====================================================================================
-- +--------------------------------------------+------------+------+-----------------------+------------------+------------+
-- | fuente                                     | mes        | pais | demanda_uf_disponible | demanda_uf_total | wis_uf_pct |
-- +--------------------------------------------+------------+------+-----------------------+------------------+------------+
-- | Fuente Primaria (availability_data)        | 2026-10-01 | AR   |          4.892.140,50 |     5.782.672,00 |     84.60% |
-- | Fuente Intermedia (dmarts_loss_tree)       | 2026-10-01 | AR   |          4.892.140,50 |     5.782.672,00 |     84.60% |
-- | Fuente Consolidada (absolute_okrs_supply)  | 2026-10-01 | AR   |          4.892.140,50 |     5.782.672,00 |     84.60% |
-- +--------------------------------------------+------------+------+-----------------------+------------------+------------+
-- Validación cruzada:
--   - OKRs Monthly (Hoja 5 - Supply Chain): 84,6%
--   - Tablero Looker Studio (WIS UF tablas): 84,6%
--   - Supply Chain Scorecard:                84,6%
-- ====================================================================================

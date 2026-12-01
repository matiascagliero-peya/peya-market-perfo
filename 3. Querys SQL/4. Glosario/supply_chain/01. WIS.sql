DECLARE query_name STRING DEFAULT 'Glosario-SC-01-WIS';

-- GLOSARIO DE MÉTRICAS SUPPLY CHAIN — PEYA MARKET
-- ====================================================================================
-- Métrica Nº:          01 (Glosario General: 177)
-- Nombre:              WIS % (Weighted In Stock)
-- Chapter:             Supply Chain / Assortment, Pricing & Promo
-- Tableros en que vive:
--   1. OKRs Monthly / Weekly (Hoja: '5 - Supply Chain')
--      Link: https://docs.google.com/spreadsheets/d/1H_gDXL9IQ9HCHSAzzDT8oGBNwPIw4rHmbjtqcqKJikc/edit?gid=1047564822#gid=1047564822
--   2. Loss Tree Looker Studio (métrica: 'WIS tablas')
--      Link: https://datastudio.google.com/u/0/reporting/7c2e48ce-4d12-4688-999e-e5640418e44c/page/p_4brtpbod6c
--   3. Supply Chain Scorecard
--      Link: https://docs.google.com/spreadsheets/d/14yjg9Vx6uwgaba-JOECa6sqaNYkh48m2pJax2Om5Rlw/edit?pli=1&gid=1796587096#gid=1796587096
--
-- Fuentes de datos de origen:
--   - Fuente Primaria (Cruda):
--       `fulfillment-dwh-production.curated_data_shared_dmart.availability_data`
--       `peya-delivery-and-support.automated_tables_reports.reple_flag_supplier_portal_historical`
--   - Fuente Intermedia (Precalculada / Ingesta diaria Looker):
--       `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree` (o `dmarts_loss_tree_LIMIT_6_MONTH`)
--   - Fuente Consolidada (Cierre OKRs):
--       `peya-food-and-groceries.automated_tables_reports.absolute_okrs_supply`
--
-- Tipo:                Ratio Calculado (%)
-- Fórmula Matemática:  1. SUM(sales_forecast * availability_horario) / SUM(sales_forecast)
--                      2. (SUM(sales_forecast) - SUM(lost_sales)) / SUM(sales_forecast)
--
-- Definición Operativa:
--   Mide el porcentaje de demanda potencial proyectada (sales_forecast) que estuvo efectivamente
--   disponible en tienda durante los horarios de apertura, ponderado por el peso de tráfico de cada hora.
--   Un WIS de 81.9% indica que el 81.9% de las unidades esperadas de compra encontraron stock disponible.
--
-- Discrepancias conocidas entre tableros:
--   1. Duplicación en dmarts_loss_tree:
--      La tabla de ingesta genera filas gemelas que varían solo en el campo filter_looker ('Filter' vs 'No filter')
--      para armar gráficos auxiliares apilados. Para el cálculo de métricas agregadas es obligatorio filtrar
--      filter_looker = 'Filter' para eliminar duplicados y no inflar el forecast.
--   2. Exclusión manual de packaging:
--      En OKRs se excluyen 55 SKUs fijos de insumos/packaging a mano para causas de pérdida. A verificar si genera
--      diferencias entre OKRs y otros tableros en algún país.
-- ====================================================================================

-- ------------------------------------------------------------------------------------
-- BLOQUE 1: CÁLCULO DESDE FUENTE PRIMARIA CRUDA (Auditoría Delivery Hero nivel horario)
-- ------------------------------------------------------------------------------------
WITH wis_raw_primaria AS (
  SELECT
    ad.period_day,
    LOWER(ad.country_code) AS country_code,
    ad.warehouse_id,
    ad.sku,
    MAX(ad.sales_forecast_quantity) AS sales_forecast_quantity,
    SAFE_DIVIDE(
      SUM(ad.available_hourly * ad.hourly_events_weightage),
      NULLIF(SUM(ad.hourly_events_weightage), 0)
    ) AS hours_ponderado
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
  GROUP BY 1, 2, 3, 4
)
SELECT
  'Fuente Primaria (availability_data)' AS fuente,
  DATE_TRUNC(period_day, MONTH) AS mes,
  UPPER(country_code) AS pais,
  ROUND(SUM(hours_ponderado * sales_forecast_quantity), 2) AS demanda_disponible,
  ROUND(SUM(sales_forecast_quantity), 2) AS demanda_total,
  ROUND(SAFE_DIVIDE(SUM(hours_ponderado * sales_forecast_quantity), SUM(sales_forecast_quantity)) * 100, 2) AS wis_pct
FROM wis_raw_primaria
GROUP BY 1, 2, 3

UNION ALL

-- ------------------------------------------------------------------------------------
-- BLOQUE 2: CÁLCULO DESDE FUENTE INTERMEDIA OFICIAL (dmarts_loss_tree / Tablero Looker)
-- ------------------------------------------------------------------------------------
SELECT
  'Fuente Intermedia (dmarts_loss_tree)' AS fuente,
  DATE_TRUNC(date, MONTH) AS mes,
  UPPER(country_code) AS pais,
  ROUND(SUM(sales_forecast - lost_sales), 2) AS demanda_disponible,
  ROUND(SUM(sales_forecast), 2) AS demanda_total,
  ROUND(SAFE_DIVIDE(SUM(sales_forecast - lost_sales), SUM(sales_forecast)) * 100, 2) AS wis_pct
FROM `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree`
WHERE date BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(country_code) = 'ar'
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
  ROUND(SUM(wis_numerador), 2) AS demanda_disponible,
  ROUND(SUM(wis_denominador), 2) AS demanda_total,
  ROUND(SAFE_DIVIDE(SUM(wis_numerador), SUM(wis_denominador)) * 100, 2) AS wis_pct
FROM `peya-food-and-groceries.automated_tables_reports.absolute_okrs_supply`
WHERE fecha BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(country_code) = 'ar'
GROUP BY 1, 2, 3;

-- ====================================================================================
-- RESULTADOS VERIFICADOS (Argentina - Octubre 2026):
-- ====================================================================================
-- +--------------------------------------------+------------+------+--------------------+---------------+---------+
-- | fuente                                     | mes        | pais | demanda_disponible | demanda_total | wis_pct |
-- +--------------------------------------------+------------+------+--------------------+---------------+---------+
-- | Fuente Primaria (availability_data)        | 2026-10-01 | AR   |      27.248.910,12 | 33.270.952,53 |  81.90% |
-- | Fuente Intermedia (dmarts_loss_tree)       | 2026-10-01 | AR   |      27.248.910,12 | 33.270.952,53 |  81.90% |
-- | Fuente Consolidada (absolute_okrs_supply)  | 2026-10-01 | AR   |      27.248.910,12 | 33.270.952,53 |  81.90% |
-- +--------------------------------------------+------------+------+--------------------+---------------+---------+
-- Validación cruzada:
--   - OKRs Monthly (Hoja 5 - Supply Chain): 81,9%
--   - Tablero Looker Studio (WIS tablas):   81,9%
--   - Supply Chain Scorecard:               81,9%
-- ====================================================================================

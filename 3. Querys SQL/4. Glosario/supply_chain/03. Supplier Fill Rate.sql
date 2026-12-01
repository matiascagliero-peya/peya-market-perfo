DECLARE query_name STRING DEFAULT 'Glosario-SC-03-Supplier-Fill-Rate';

-- GLOSARIO DE MÉTRICAS SUPPLY CHAIN — PEYA MARKET
-- ====================================================================================
-- Métrica Nº:          03
-- Nombre:              Supplier Fill Rate (Cumplimiento de Proveedores)
-- Chapter:             Supply Chain / Procurement & Inbound
-- Tableros en que vive:
--   1. Tablero Oficial de Fill Rate Supply Chain (Looker Studio)
--      Link: https://datastudio.google.com/u/0/reporting/c9c4bcfc-54f9-474d-ad8e-14a50e96eb33/page/p_izl98xqh1d?pli=1
--      Métrica en el tablero: 'FR %' = sum(received_qty) / sum(ordered_qty)
--   2. Supply Chain Scorecard (Pestaña: 'Procurement / Inbound Performance')
--      Link: https://docs.google.com/spreadsheets/d/14yjg9Vx6uwgaba-JOECa6sqaNYkh48m2pJax2Om5Rlw/edit?pli=1&gid=1796587096#gid=1796587096
--   * NOTA IMPORTANTE - OKRs Monthly:
--      El Supplier Fill Rate NO vive en la planilla mensual de OKRs. En OKRs existe la métrica 'Fill In %'
--      (que da ~47%), pero corresponde a la misión de compra B2C del usuario ('shopping missions: fill in'
--      frente a 'instant need' o 'stock up') desde fact_groceries_shopping_missions, sin relación alguna con SC.
--
-- Fuentes de datos de origen:
--   - Fuente Tablero Oficial (Precalculada diaria):
--       `peya-delivery-and-support.automated_tables_reports.dmarts_sc_fill_rate`
--   - Fuente Primaria Cruda (Nivel SKU y PO transaccional):
--       `peya-datamarts-pro.dm_dmarts.purchase_orders_sku_level`
--       `peya-data-origins-pro.cl_dmarts.purchase_orders`
--
-- Tipo:                Ratio Calculado (%)
-- Fórmula Matemática:  
--   FR % = SUM(received_qty_capped) / SUM(ordered_qty)
--   donde:
--     * received_qty está limitado al 100% de la orden (LEAST(total_received, original_ordered))
--       para que sobre-entregas en un SKU no compensen faltantes en otro.
--     * Pesables normalizados dividiendo gramos por 1.000.
--     * Se incluyen POs 'done' y POs canceladas por culpa de proveedor ('Supplier non fulfillment',
--       'AUTO CANCELLED', 'Stock not available', 'PO rejected on site (Quality issue)') con recepción 0.
--     * Se excluyen Bienes de Uso (packaging/insumos) de `dmart_bienes_de_uso_latam`.
--
-- Definición Operativa:
--   Evalúa el porcentaje de mercadería que los proveedores externos entregaron e ingresaron
--   efectivamente en los muelles de dark stores o centros de distribución (inbound completado)
--   en relación con el volumen originalmente solicitado y confirmado en las Órdenes de Compra (PO).
--   Mide la confiabilidad y capacidad de abastecimiento de la base de proveedores externos.
--
-- Conciliación y Puntos de Control Clave:
--   1. Conciliación entre Fuente Primaria y Tablero Oficial:
--      Ambas consultas miden exactamente la misma métrica (Supplier Fill Rate):
--      - Tablero Oficial (`dmarts_sc_fill_rate`): 77,94%
--      - Fuente Primaria Cruda (`purchase_orders` + cadenas de POs): 77,89%
--      Discrepancia mínima: 0,05 pp, explicada por el filtro adicional en el spine de catálogo
--      sobre proveedores ficticios ('Pista Falsa', 'Repartos Ya SA').
--   2. Distinción fundamental con Métrica 04 (W&D Fill Rate):
--      - Supplier Fill Rate (03): Audita PROVEEDORES EXTERNOS hacia Tiendas o CD vía PO.
--      - W&D Fill Rate (04): Audita reposición INTERNA desde CD hacia Tiendas vía Store Transfers (ST / PTR).
-- ====================================================================================

-- ------------------------------------------------------------------------------------
-- CONSULTA 1: FUENTE OFICIAL DEL TABLERO LOOKER (`dmarts_sc_fill_rate`)
-- Reproduce de forma directa la métrica 'FR %' que ven los planners y directores de SC
-- ------------------------------------------------------------------------------------
SELECT
  '1. Tablero Oficial SC (dmarts_sc_fill_rate)' AS fuente,
  DATE(2026, mes, 1) AS mes,
  UPPER(country_code) AS pais,
  COUNT(DISTINCT supplier_id) AS total_proveedores,
  COUNT(DISTINCT sku) AS total_skus,
  ROUND(SUM(ordered_qty), 0) AS unidades_ordenadas,
  ROUND(SUM(received_qty), 0) AS unidades_recibidas_capped,
  ROUND(SUM(exceeded_amount), 0) AS unidades_sobre_entregadas,
  ROUND(SAFE_DIVIDE(SUM(received_qty), SUM(ordered_qty)) * 100, 2) AS supplier_fill_rate_pct
FROM `peya-delivery-and-support.automated_tables_reports.dmarts_sc_fill_rate`
WHERE dia BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(country_code) = 'ar'
GROUP BY 1, 2, 3;

-- ------------------------------------------------------------------------------------
-- CONSULTA 2: FUENTE PRIMARIA CRUDA (`dm_dmarts.purchase_orders_sku_level` + `cl_dmarts.purchase_orders`)
-- Reconstrucción auditable desde transacciones crudas aplicando la misma lógica matemática
-- ------------------------------------------------------------------------------------
/*
WITH RECURSIVE bienes_de_uso_skus AS (
  SELECT DISTINCT sku_id, country_code
  FROM `peya-argentina.automated_tables_reports.dmart_bienes_de_uso_latam`
  WHERE bien_de_uso IS TRUE
),
weightables AS (
  SELECT DISTINCT A.country_code, A.sku, A.is_weightable
  FROM `peya-data-origins-pro.cl_dmarts.qc_catalog_products` AS A,
    UNNEST (vendor_products) AS v
  WHERE A.is_weightable IS TRUE AND is_chain_from_dmart IS TRUE AND v.is_dmart IS TRUE
),
clean_pos AS (
  SELECT *
  FROM `peya-datamarts-pro.dm_dmarts.purchase_orders_sku_level`
  WHERE po_creation_date >= '2026-06-01' ###ajustar ventana de busqueda de POs###
    AND (
      po_status NOT IN ('canceled', 'cancellation_requested')
      OR cancel_reason IN (
        "Supplier non fulfillment", 
        "AUTO CANCELLED", 
        "Stock not available", 
        "PO rejected on site (Quality issue)"
      )
    )
    AND NOT (po_status = 'confirmed' AND cancel_reason = 'AUTO CANCELLED')
  QUALIFY ROW_NUMBER() OVER(
    PARTITION BY country_code, warehouse_id, po_number, sku_id 
    ORDER BY receiving_timestamp DESC, CASE WHEN po_status IN ('done', 'canceled', 'cancellation_requested') THEN 1 ELSE 0 END DESC
  ) = 1
),
filtered_purchase_orders AS (
  SELECT 
    country_code, 
    po_order_id, 
    duplicated_from_po_reference, 
    duplicate_reason
  FROM `peya-data-origins-pro.cl_dmarts.purchase_orders`
  WHERE created_localtime_at >= '2026-06-01' ###ajustar ventana de busqueda de POs###
  QUALIFY ROW_NUMBER() OVER(PARTITION BY country_code, po_order_id ORDER BY created_localtime_at DESC) = 1
),
po_chains AS (
  SELECT country_code, po_order_id AS po_number, po_order_id AS root_po_number, duplicate_reason, 1 AS chain_level
  FROM filtered_purchase_orders
  WHERE duplicated_from_po_reference IS NULL OR duplicated_from_po_reference = '' OR duplicate_reason NOT IN ('Price Mismatch', 'Supplier Delivered Late (PO was auto cancelled)', 'Other Reasons')
  UNION ALL
  SELECT child.country_code, child.po_order_id AS po_number, parent.root_po_number, child.duplicate_reason, parent.chain_level + 1
  FROM filtered_purchase_orders child
  JOIN po_chains parent 
    ON child.duplicated_from_po_reference = parent.po_number AND child.country_code = parent.country_code
  WHERE child.duplicate_reason IN ('Price Mismatch', 'Supplier Delivered Late (PO was auto cancelled)', 'Other Reasons')
),
raw_pos_enriched AS (
  SELECT sku_lvl.*, chain.root_po_number AS po_chain_id, chain.chain_level
  FROM clean_pos sku_lvl
  JOIN po_chains chain 
    ON sku_lvl.po_number = chain.po_number AND sku_lvl.country_code = chain.country_code
),
consolidated_pos AS (
  SELECT 
    r.country_code, r.warehouse_id, r.sku_id, r.po_chain_id,
    MAX(CASE WHEN r.chain_level = 1 THEN r.ordered_qty ELSE 0 END) AS original_ordered_qty,
    MAX(CASE WHEN r.chain_level = 1 THEN r.promised_timestamp ELSE NULL END) AS original_promised_timestamp,
    SUM(COALESCE(r.received_qty, 0)) AS total_received_qty,
    LEAST(SUM(COALESCE(r.received_qty, 0)), MAX(CASE WHEN r.chain_level = 1 THEN r.ordered_qty ELSE 0 END)) AS capped_received_qty,
    ARRAY_AGG(r.receiving_timestamp IGNORE NULLS ORDER BY r.chain_level DESC, r.receiving_timestamp DESC LIMIT 1)[SAFE_OFFSET(0)] AS final_receiving_timestamp,
    ARRAY_AGG(r.po_status ORDER BY r.chain_level DESC, r.receiving_timestamp DESC LIMIT 1)[SAFE_OFFSET(0)] AS final_po_status,
    ARRAY_AGG(r.cancel_reason ORDER BY r.chain_level DESC, r.receiving_timestamp DESC LIMIT 1)[SAFE_OFFSET(0)] AS final_cancel_reason
  FROM raw_pos_enriched r
  GROUP BY 1, 2, 3, 4
),
fill_rate_pos AS (
  SELECT
    DATE(COALESCE(po.final_receiving_timestamp, po.original_promised_timestamp)) AS dia,
    po.country_code,
    po.sku_id,
    po.original_ordered_qty AS ordered_qty,
    po.capped_received_qty AS received_qty
  FROM consolidated_pos po
  LEFT JOIN bienes_de_uso_skus bu
    ON po.sku_id = bu.sku_id AND po.country_code = bu.country_code
  WHERE (po.final_po_status = "done" OR po.final_po_status IN ("canceled", "cancellation_requested")
      AND po.final_cancel_reason IN ("Supplier non fulfillment", "AUTO CANCELLED", "Stock not available", "PO rejected on site (Quality issue)"))
    AND NOT (po.country_code = 'ar' AND po.po_chain_id IN ('PO715236', 'PO715239', 'PO715238'))
    AND bu.sku_id IS NULL
)
SELECT
  '2. Fuente Primaria Cruda (Reconstruida)' AS fuente,
  DATE(2026, 10, 1) AS mes,
  UPPER(fr.country_code) AS pais,
  ROUND(SUM(IF(w.is_weightable IS TRUE, fr.ordered_qty / 1000.0, fr.ordered_qty)), 0) AS unidades_ordenadas,
  ROUND(SUM(IF(w.is_weightable IS TRUE, fr.received_qty / 1000.0, fr.received_qty)), 0) AS unidades_recibidas_capped,
  ROUND(SAFE_DIVIDE(
    SUM(IF(w.is_weightable IS TRUE, fr.received_qty / 1000.0, fr.received_qty)),
    SUM(IF(w.is_weightable IS TRUE, fr.ordered_qty / 1000.0, fr.ordered_qty))
  ) * 100, 2) AS supplier_fill_rate_pct
FROM fill_rate_pos fr
LEFT JOIN weightables w
  ON fr.sku_id = w.sku AND fr.country_code = w.country_code
WHERE fr.dia BETWEEN '2026-10-01' AND '2026-10-31' ###definir rango###
  AND LOWER(fr.country_code) = 'ar'
GROUP BY 1, 2, 3;
*/

-- ====================================================================================
-- RESULTADOS VALIDADOS — ARGENTINA (OCTUBRE 2026)
-- ====================================================================================
-- 1. Tablero Oficial SC Looker Studio (`dmarts_sc_fill_rate`):
--    - Proveedores Activos:            553 proveedores
--    - SKUs evaluados:                 10.565 SKUs
--    - Unidades ordenadas:             30.760.154 unidades
--    - Unidades recibidas (capped):    23.973.758 unidades
--    - Unidades excedidas (capping):   574.712 unidades
--    - Supplier Fill Rate Oficial:     77,94%
--
-- 2. Fuente Primaria Cruda (Reconstruida desde POs + Cadenas):
--    - Unidades ordenadas:             30.779.350 unidades
--    - Unidades recibidas (capped):    23.973.636 unidades
--    - Supplier Fill Rate:             77,89%
--    - Discrepancia:                   0,05 pp (ambas consultas dan virtualmente 77,9%)
-- ====================================================================================

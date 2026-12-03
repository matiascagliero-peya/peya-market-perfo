DECLARE query_name STRING DEFAULT 'Mapster | Operacion: 1. WHS data (Catalogo de Tiendas y Shapes con Fulfillment DWH) | Zona: 13 Paises Oficiales LATAM | Usuario: matias.cagliero@pedidosya.com';

-- ==============================================================================
-- MAPSTER 2 — TABLA EN SHEETS 1: 1. WHS data
-- Operación: Catálogo maestro de locales, partners y shapes operacionales
-- Zona: 13 Países Oficiales de PedidosYa en LATAM
-- Usuario: matias.cagliero@pedidosya.com
-- ==============================================================================
--
-- Objetivo:
--   Obtener el catálogo maestro de almacenes y partners con granularidad
--   a nivel de 1 FILA POR PARTNER.
--   Filtrado estrictamente a los 13 países oficiales de PedidosYa en LATAM.
--   Optimizado para consumir ~212 GB (MUY por debajo del límite de 500 GB).
--   Cada fila contiene los datos del almacén, el partner específico,
--   sus órdenes del mes, el polígono real oficial de ESE partner
--   (priorizando Fulfillment DWH con respaldo de qc_coverage_partner_shapes),
--   y el flag `same_shape_as_main` que detecta si comparte silueta con el principal.
--
-- Grano: 1 fila por (month_date, warehouse_id, partner_id).
-- Ventana temporal: Últimos 4 meses rodantes.
-- Países incluidos: Argentina, Bolivia, Chile, Rep. Dominicana, Ecuador,
--                   El Salvador, Guatemala, Honduras, Nicaragua, Panamá,
--                   Paraguay, Perú, Uruguay.
-- ==============================================================================

DECLARE start_month DATE DEFAULT DATE_TRUNC(DATE_SUB(CURRENT_DATE(), INTERVAL 3 MONTH), MONTH);
DECLARE end_month   DATE DEFAULT DATE_TRUNC(CURRENT_DATE(), MONTH);

WITH

-- 1. Rango mensual generado dinámicamente para los últimos 4 meses
months_range AS (
  SELECT month_date
  FROM UNNEST(GENERATE_DATE_ARRAY(start_month, end_month, INTERVAL 1 MONTH)) AS month_date
),

-- 2. Almacenes físicos y todos sus partners asociados en dim_partner (Filtrado estricto a los 13 países de PedidosYa)
warehouse_partners_raw AS (
  SELECT DISTINCT
    CAST(dp.warehouse_id AS STRING)        AS warehouse_id,
    dp.warehouse_name,
    CAST(dp.partner_id AS STRING)          AS partner_id,
    dp.partner_name,
    dp.business_type.business_type_name    AS business_type,
    dp.country.country_name                AS country,
    LOWER(dp.country.country_code)         AS country_code,
    dp.country.country_id                  AS country_id,
    dp.city.name                           AS city,
    dp.city.id                             AS city_id,
    dp.city.name                           AS neighborhood,
    CAST(dp.address.latitude AS FLOAT64)   AS store_lat,
    CAST(dp.address.longitude AS FLOAT64)  AS store_lng,
    dp.first_date_online                   AS fecha_apertura,
    dp.is_active                           AS is_store_active
  FROM `peya-bi-tools-pro.il_core.dim_partner` dp
  WHERE dp.is_darkstore = TRUE
    AND dp.warehouse_id IS NOT NULL
    AND dp.address.latitude IS NOT NULL
    AND dp.address.longitude IS NOT NULL
    AND LOWER(dp.country.country_code) IN (
      'ar', -- Argentina
      'bo', -- Bolivia
      'cl', -- Chile
      'do', -- República Dominicana
      'ec', -- Ecuador
      'sv', -- El Salvador
      'gt', -- Guatemala
      'hn', -- Honduras
      'ni', -- Nicaragua
      'pa', -- Panamá
      'py', -- Paraguay
      'pe', -- Perú
      'uy'  -- Uruguay
    )
),

-- 3. Órdenes mensuales por Partner y Warehouse (fact_orders acotado a 4 meses, ~4 GB)
partner_monthly_orders AS (
  SELECT
    wp.warehouse_id,
    CAST(fo.restaurant.id AS STRING)            AS partner_id,
    DATE_TRUNC(DATE(fo.registered_date), MONTH) AS month_date,
    COUNT(DISTINCT fo.order_id)                 AS monthly_orders
  FROM `peya-bi-tools-pro.il_core.fact_orders` fo
  INNER JOIN (SELECT DISTINCT partner_id, warehouse_id FROM warehouse_partners_raw) wp
    ON CAST(fo.restaurant.id AS STRING) = wp.partner_id
  WHERE fo.registered_date >= start_month
    AND fo.registered_date < DATE_ADD(end_month, INTERVAL 1 MONTH)
    AND fo.order_status = 'CONFIRMED'
  GROUP BY 1, 2, 3
),

-- 4.A. Shapes operacionales de máxima precisión desde Fulfillment DWH (Acotado a 2026 y 13 países, ~212 GB)
fulfillment_shapes AS (
  SELECT
    vda.vendor_code AS partner_id,
    vda.vertical_type AS hurrier_vertical_type,
    s.shape AS partner_shape,
    ST_ASGEOJSON(s.shape) AS shape_geojson,
    ROUND(ST_AREA(s.shape) / 1000000.0, 2) AS coverage_area_km2,
    ROUND(ST_Y(ST_CENTROID(s.shape)), 6) AS centroid_lat,
    ROUND(ST_X(ST_CENTROID(s.shape)), 6) AS centroid_lng
  FROM `fulfillment-dwh-production.curated_data_shared.vendors_delivery_areas` vda
  LEFT JOIN UNNEST(vda.delivery_areas) da
  LEFT JOIN UNNEST(da.history) h
  INNER JOIN `fulfillment-dwh-production.curated_data_shared.vendor_delivery_area_shapes` s
    ON  da.id = s.id
    AND da.shape_hash = s.shape_hash
    AND s.created_date >= '2026-06-01'
    AND s.country_code IN ('ar','bo','cl','do','ec','sv','gt','hn','ni','pa','py','pe','uy')
  WHERE vda.is_active = true
    AND h.active_to IS NULL
    AND da.is_deleted = false
    AND da.country_code IN ('ar','bo','cl','do','ec','sv','gt','hn','ni','pa','py','pe','uy')
    AND vda.entity_id IN ('PY_AR','PY_BO','PY_CL','PY_DO','PY_EC','PY_SV','PY_GT','PY_HN','PY_NI','AP_PA','PY_PA','PY_PY','PY_PE','PY_UY')
    AND vda.vendor_code IN (SELECT DISTINCT partner_id FROM warehouse_partners_raw)
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY vda.vendor_code
    ORDER BY h.active_from DESC, s.created_date DESC
  ) = 1
),

-- 4.B. Polígonos de respaldo mensual histórico desde qc_coverage_partner_shapes (~350 MB)
qc_partner_shapes AS (
  SELECT
    ps.month_date,
    CAST(ps.partner_id AS STRING)                       AS partner_id,
    ps.business_type_name                               AS hurrier_vertical_type,
    ps.partner_shape,
    ST_ASGEOJSON(ps.partner_shape)                      AS shape_geojson,
    ROUND(ST_AREA(ps.partner_shape) / 1000000.0, 2)     AS coverage_area_km2,
    ROUND(ST_Y(ST_CENTROID(ps.partner_shape)), 6)       AS centroid_lat,
    ROUND(ST_X(ST_CENTROID(ps.partner_shape)), 6)       AS centroid_lng
  FROM `peya-food-and-groceries.automated_tables_reports.qc_coverage_partner_shapes` ps
  WHERE ps.month_date >= start_month
    AND ps.month_date <= end_month
    AND ps.partner_shape IS NOT NULL
    AND ps.partner_id IN (SELECT DISTINCT CAST(partner_id AS INT64) FROM warehouse_partners_raw)
),

-- 5. Ranking de partners y consolidación con prioridad Fulfillment DWH
warehouse_partners_ranked AS (
  SELECT
    mr.month_date,
    wp.warehouse_id,
    wp.warehouse_name,
    wp.partner_id,
    wp.partner_name,
    wp.business_type,
    COALESCE(fs.hurrier_vertical_type, qs.hurrier_vertical_type, wp.business_type) AS hurrier_vertical_type,
    wp.country,
    wp.country_code,
    wp.country_id,
    wp.city,
    wp.city_id,
    wp.neighborhood,
    wp.store_lat,
    wp.store_lng,
    wp.fecha_apertura,
    COALESCE(pmo.monthly_orders, 0) AS partner_monthly_orders,
    CASE WHEN COALESCE(pmo.monthly_orders, 0) > 0 THEN TRUE ELSE FALSE END AS is_partner_active,
    ROW_NUMBER() OVER (
      PARTITION BY wp.warehouse_id, mr.month_date
      ORDER BY COALESCE(pmo.monthly_orders, 0) DESC, wp.partner_id ASC
    ) AS partner_rank,
    SUM(COALESCE(pmo.monthly_orders, 0)) OVER (
      PARTITION BY wp.warehouse_id, mr.month_date
    ) AS total_whs_monthly_orders,
    wp.is_store_active,

    -- Shape individual: Prioridad 1: Fulfillment DWH, Prioridad 2: QC coverage
    COALESCE(fs.shape_geojson, qs.shape_geojson) AS shape_geojson,
    COALESCE(fs.coverage_area_km2, qs.coverage_area_km2) AS coverage_area_km2,
    COALESCE(fs.centroid_lat, qs.centroid_lat) AS centroid_lat,
    COALESCE(fs.centroid_lng, qs.centroid_lng) AS centroid_lng
  FROM warehouse_partners_raw wp
  CROSS JOIN months_range mr
  LEFT JOIN partner_monthly_orders pmo
    ON  wp.warehouse_id = pmo.warehouse_id
    AND wp.partner_id   = pmo.partner_id
    AND mr.month_date   = pmo.month_date
  LEFT JOIN fulfillment_shapes fs
    ON  wp.partner_id = fs.partner_id
  LEFT JOIN qc_partner_shapes qs
    ON  wp.partner_id = qs.partner_id
    AND mr.month_date = qs.month_date
)

-- ==============================================================================
-- RESULTADO FINAL: TABLA 1 (1. WHS data) — 1 FILA POR PARTNER (ULTRA LIVIANA)
-- ==============================================================================
SELECT
  -- 1. Dimensión Temporal y Geográfica
  r.month_date,
  COALESCE(r.country, 'Desconocido')       AS country,
  r.country_code,
  r.country_id,
  r.city,
  r.city_id,
  r.neighborhood,

  -- 2. Almacén Físico (Warehouse / Darkstore)
  r.warehouse_id,
  r.warehouse_name,
  r.store_lat,
  r.store_lng,

  -- 3. Ciclo de Vida del Almacén
  r.fecha_apertura,
  CAST(NULL AS DATE)                       AS fecha_cierre,

  -- 4. Partner Específico y su Rol en el Local
  r.partner_id,
  r.partner_name,
  r.business_type,
  r.hurrier_vertical_type,
  (r.partner_rank = 1)                     AS is_main_partner,
  r.partner_rank,
  r.is_partner_active,

  -- 5. Métricas de Órdenes
  r.partner_monthly_orders,
  r.total_whs_monthly_orders,
  r.is_store_active,

  -- 6. Polígono de Cobertura de ESTE Partner (GeoJSON, Área y Centroide)
  r.shape_geojson,
  r.coverage_area_km2,
  r.centroid_lat,
  r.centroid_lng,

  -- 7. Flag: Detección si este partner tiene el mismo shape que el partner principal
  CASE 
    WHEN r.partner_rank = 1 THEN FALSE
    WHEN r.shape_geojson IS NOT NULL 
     AND r.shape_geojson = FIRST_VALUE(r.shape_geojson) OVER (
       PARTITION BY r.warehouse_id, r.month_date 
       ORDER BY r.partner_rank ASC
     ) THEN TRUE
    ELSE FALSE
  END AS same_shape_as_main

FROM warehouse_partners_ranked r
ORDER BY
  r.month_date DESC,
  country,
  city,
  warehouse_name,
  r.partner_rank ASC;

DECLARE fecha_run DATE DEFAULT CURRENT_DATE() - 1;
DECLARE fecha_limite_availability_daily DATE DEFAULT fecha_run - 60;
DECLARE fecha_limite_inv DATE DEFAULT fecha_run - 30;
DECLARE fecha_limite_bloqueos DATE DEFAULT fecha_run - 30;
DECLARE fecha_limite_movimientos DATE DEFAULT fecha_run - 30;
DECLARE fecha_limite_PO DATE DEFAULT fecha_run - 60;
DECLARE fecha_limite_recomendaciones_PO DATE DEFAULT fecha_run - 60;
DECLARE fecha_limite_ST DATE DEFAULT fecha_run - 60;
DECLARE fecha_limite_recomendaciones_ST DATE DEFAULT fecha_run - 15;
DECLARE fecha_limite_fcst DATE DEFAULT fecha_run - 60;
DECLARE fecha_limite_camp DATE DEFAULT fecha_run - 60;
DECLARE fecha_limite_sales DATE DEFAULT fecha_run - 60;
DECLARE fecha_limite_ajustes DATE DEFAULT fecha_run - 60;
DECLARE fecha_limite_capacity_exo DATE DEFAULT fecha_run - 15;


## Weightables ##

CREATE TEMP TABLE weightables AS(
  SELECT DISTINCT
    country_code,
    sku,
    is_weightable,
  FROM `peya-data-origins-pro.cl_dmarts.qc_catalog_products`,
  UNNEST (vendor_products)
  WHERE is_weightable IS TRUE
  AND is_dmart IS TRUE
);


## Tablas Base ##

CREATE TEMP TABLE pim AS(
  SELECT DISTINCT
    JSON_VALUE(country,'$.key') AS country_code,
    catalog.sku,
    CASE
      WHEN JSON_VALUE(product_attributes,"$.storage_type.name") IN ("Ambiente","Ambient") THEN "Ambient"
      WHEN JSON_VALUE(product_attributes,"$.storage_type.name") IN ("Refrigerada","Chilled") THEN "Chilled"
      WHEN JSON_VALUE(product_attributes,"$.storage_type.name") IN ("Congelada","Frozen") THEN "Frozen"
      ELSE "Ambient"
    END AS storage_type,
  FROM `peya-data-origins-pro.cl_dmarts.pim_product` pim
  LEFT JOIN UNNEST (JSON_QUERY_ARRAY(product_attributes, '$.country_level_fields')) country 
  LEFT JOIN `peya-data-origins-pro.cl_dmarts.qc_catalog_products` catalog
    ON pim.product_id = catalog.pim_product_id
    AND JSON_VALUE(country,'$.key') = country_code
  LEFT JOIN UNNEST(catalog.vendor_products) AS vendor_product
  WHERE country IS NOT NULL
  AND vendor_product.is_dmart IS TRUE
);

CREATE TEMP TABLE equivalents AS(
  SELECT
    country_code,
    sku,
    CASE WHEN is_target_basket = 1 THEN level_two ELSE "-" END AS basket_UF,
    master_product_name AS equivalent
  FROM `peya-food-and-groceries.automated_tables_reports.uf_target_skus_dmart`
  WHERE is_target_basket = 1
  QUALIFY COUNT(*) OVER (PARTITION BY master_product_name) > 1
);

CREATE TEMP TABLE base_availability_daily AS( 
  SELECT 
    period_day,
    av.country_code, 
    av.sku,
    warehouse_id,
    ROUND(sales_forecast_quantity,4) AS sales_forecast_quantity,
    ROUND(availability_horario,4) AS availability_horario
  FROM `peya-datamarts-pro.dm_dmarts.availability_data` av
  WHERE availability_horario IS NOT NULL
  AND sales_forecast_quantity IS NOT NULL
  AND period_day BETWEEN fecha_limite_availability_daily AND fecha_run
);

CREATE TEMP TABLE base_availability_hourly AS(
  SELECT
    period_day,
    sku,
    warehouse_id,
    hour,
    available_hourly
  FROM `peya-data-origins-pro.cl_dmarts.availability_data`
  WHERE period_day = fecha_run
  AND hour IN (0, 23)
);

CREATE TEMP TABLE base_inventory AS(
  SELECT
    date_local,
    inv.country_code,
    sku_id,
    warehouse_id,
    CASE WHEN is_weightable IS TRUE THEN stock_reserved_quantity_day / 1000 ELSE stock_reserved_quantity_day END AS stock_reserved_quantity_day,
    CASE WHEN is_weightable IS TRUE THEN stock_end_of_day / 1000 ELSE stock_end_of_day END AS stock_end_of_day,
    CASE WHEN is_weightable IS TRUE THEN sales_buffer / 1000 ELSE sales_buffer END AS sales_buffer
  FROM `peya-datamarts-pro.dm_dmarts.inventory` inv
  LEFT JOIN weightables
    ON inv.sku_id = weightables.sku
    AND inv.country_code = weightables.country_code
  WHERE date_local BETWEEN fecha_limite_inv AND fecha_run
);

CREATE TEMP TABLE base_bloqueos AS(
  SELECT
    dia,
    bloq.sku,
    warehouse_id,
    CASE WHEN is_weightable IS TRUE THEN Bloqued_Quantity_Dia / 1000 ELSE Bloqued_Quantity_Dia END AS Bloqued_Quantity_Dia
  FROM `peya-delivery-and-support.automated_tables_reports.dmarts_bloqueos_diarios` bloq
  LEFT JOIN weightables
    ON bloq.sku = weightables.sku
    AND bloq.country_code = weightables.country_code
  WHERE dia >= fecha_limite_bloqueos
  AND bloq.country_code = "ar"
);

CREATE TEMP TABLE base_movimientos AS(
  SELECT DISTINCT
    transaction_date,
    sku_id,
    warehouse_id,
    reference_id,
    adjustment_reason,
    CASE WHEN weightables.is_weightable IS TRUE THEN quantity / 1000 ELSE quantity END AS quantity
  FROM `peya-datamarts-pro.dm_dmarts.stock_movement` sm
  LEFT JOIN weightables
    ON sm.sku_id = weightables.sku
    AND sm.country_code = weightables.country_code
  WHERE transaction_date BETWEEN fecha_limite_movimientos AND fecha_run
);

CREATE TEMP TABLE base_po_matching AS(
  SELECT
    po_order_id,
    external_recommendation_id
  FROM `peya-data-origins-pro.cl_dmarts.purchase_orders`
  WHERE created_localtime_at > fecha_limite_PO
  AND external_recommendation_id IS NOT NULL
);

CREATE TEMP TABLE base_po AS(
  SELECT
    sku_id,
    warehouse_id,
    supplier_id,
    po_number,
    po_creation_timestamp,
    promised_timestamp,
    receiving_timestamp,
    po_status,
    cancel_reason,
    CASE WHEN is_weightable IS TRUE THEN ordered_qty / 1000 ELSE ordered_qty END AS ordered_qty,
    CASE WHEN is_weightable IS TRUE THEN received_qty / 1000 ELSE received_qty END AS received_qty
  FROM `peya-datamarts-pro.dm_dmarts.purchase_orders_sku_level` po
  LEFT JOIN weightables
    ON po.sku_id = weightables.sku
    AND po.country_code = weightables.country_code
  WHERE po_creation_date > fecha_limite_PO
  AND fecha_run >= DATE(promised_timestamp)
);

CREATE TEMP TABLE base_recommendation_po_direct AS(
  SELECT
    recommendation_id,
    order_date,
    expected_delivery_date_1,
    sku,
    target_id,
    CASE WHEN is_weightable = TRUE THEN quantity / 1000 ELSE quantity END AS quantity,
    CASE WHEN is_weightable = TRUE THEN untrimmed_quantity / 1000 ELSE untrimmed_quantity END AS untrimmed_quantity,
    CASE WHEN is_weightable = TRUE THEN num_units_trimmed_capacity_constraints / 1000 ELSE num_units_trimmed_capacity_constraints END AS storage_trimmed_quantity,
    CASE WHEN is_weightable = TRUE THEN num_units_trimmed_network_flow / 1000 ELSE num_units_trimmed_network_flow END AS flow_trimmed_quantity,
    CASE WHEN recommendation_rank = 1 THEN "1st Run" WHEN recommendation_rank = 2 THEN "2nd Run" END AS recommendation_type,
  FROM(
    SELECT
      recommendation_id,
      order_date,
      expected_delivery_date_1,
      sku,
      target_id,
      is_weightable,
      quantity,
      quantity + num_units_trimmed_capacity_constraints + num_units_trimmed_network_flow AS untrimmed_quantity,
      num_units_trimmed_capacity_constraints,
      num_units_trimmed_network_flow,
      ROW_NUMBER() OVER (PARTITION BY order_date, sku, target_id ORDER BY backup_offset ASC, recommendation_id ASC) AS recommendation_rank
    FROM `peya-data-origins-pro.cl_dmarts.scs_product_replenishment_v2`
    WHERE generated_at > fecha_limite_recomendaciones_PO
    AND fecha_run >= expected_delivery_date_1
    AND generated_at = order_date
  )
  WHERE recommendation_rank <= 2
);

CREATE TEMP TABLE base_recommendation_po_cd AS(
  SELECT
    recommendation_id,
    order_date,
    expected_delivery_date_1,
    sku,
    target_id,
    CASE WHEN is_weightable = TRUE THEN quantity / 1000 ELSE quantity END AS quantity,
    CASE WHEN recommendation_rank = 1 THEN "1st Run" WHEN recommendation_rank = 2 THEN "2nd Run" END AS recommendation_type,
  FROM(
    SELECT
      recommendation_id,
      order_date,
      expected_delivery_date_1,
      sku,
      target_id,
      is_weightable,
      quantity,
      ROW_NUMBER() OVER (PARTITION BY order_date, sku, target_id ORDER BY backup_offset ASC, recommendation_id ASC) AS recommendation_rank
    FROM `peya-data-origins-pro.cl_dmarts.scs_supplier_to_dc_recommendations`
    WHERE generated_at > fecha_limite_recomendaciones_PO
    AND fecha_run >= expected_delivery_date_1
    AND generated_at = order_date
  )
  WHERE recommendation_rank <= 2
);

CREATE TEMP TABLE base_st_matching AS(
  SELECT
    transfer_reference,
    external_recommendation_id
  FROM `peya-data-origins-pro.cl_dmarts.store_transfers`
  WHERE DATE(created_at) > fecha_limite_ST
  AND external_recommendation_id IS NOT NULL
);

CREATE TEMP TABLE base_st_status AS(
  SELECT *
  FROM(
    SELECT
      transfer_reference,
      status_history.status,
      ROW_NUMBER() OVER(PARTITION BY transfer_reference ORDER BY status_history.created_at DESC) AS rn
    FROM `peya-data-origins-pro.cl_dmarts.store_transfers` st,
    UNNEST(status_history) AS status_history
    WHERE DATE(st.created_at) > fecha_limite_ST
    AND DATE(status_history.created_at) <= fecha_run
  )
  WHERE rn = 1
);

CREATE TEMP TABLE base_st AS(
  SELECT
    sku_id,
    source_warehouse_id,
    source_warehouse,
    destination_warehouse_id,
    transfer_id,
    created_at,
    expected_delivery_at,
    completed_at,
    base_st_status.status AS transfer_status,
    CASE WHEN is_weightable IS TRUE THEN requested_qty / 1000 ELSE requested_qty END AS requested_qty,
    CASE WHEN is_weightable IS TRUE THEN picked_qty / 1000 ELSE picked_qty END AS picked_qty,
    CASE WHEN is_weightable IS TRUE THEN received_qty / 1000 ELSE received_qty END AS received_qty
  FROM `peya-datamarts-pro.dm_dmarts.store_transfers` st
  LEFT JOIN base_st_status
    ON st.transfer_id = base_st_status.transfer_reference
  LEFT JOIN weightables
    ON st.sku_id = weightables.sku
    AND st.country_code = weightables.country_code
  WHERE created_at_date > fecha_limite_ST
  AND fecha_run >= DATE(expected_delivery_at)
);

CREATE TEMP TABLE base_recommendation_st AS(
  SELECT
    recommendation_id,
    order_date,
    expected_delivery_date_1,
    sku,
    target_id,
    CASE WHEN is_weightable = TRUE THEN quantity / 1000 ELSE quantity END AS quantity,
    CASE WHEN is_weightable = TRUE THEN untrimmed_quantity / 1000 ELSE untrimmed_quantity END AS untrimmed_quantity,
    CASE WHEN is_weightable = TRUE THEN num_units_trimmed_capacity_constraints / 1000 ELSE num_units_trimmed_capacity_constraints END AS storage_trimmed_quantity,
    CASE WHEN is_weightable = TRUE THEN num_units_trimmed_network_flow / 1000 ELSE num_units_trimmed_network_flow END AS flow_trimmed_quantity,
    CASE WHEN recommendation_rank = 1 THEN "1st Run" WHEN recommendation_rank = 2 THEN "2nd Run" END AS recommendation_type,
  FROM(
    SELECT
      recommendation_id,
      order_date,
      expected_delivery_date_1,
      sku,
      target_id,
      is_weightable,
      quantity,
      quantity + num_units_trimmed_capacity_constraints + num_units_trimmed_network_flow AS untrimmed_quantity,
      num_units_trimmed_capacity_constraints,
      num_units_trimmed_network_flow,
      ROW_NUMBER() OVER (PARTITION BY order_date, sku, target_id ORDER BY backup_offset ASC, recommendation_id ASC) AS recommendation_rank
    FROM `peya-data-origins-pro.cl_dmarts.scs_dc_to_dmart_recommendations`
    WHERE generated_at > fecha_limite_recomendaciones_ST
    AND fecha_run >= expected_delivery_date_1
    AND generated_at = order_date
  )
  WHERE recommendation_rank <= 2
);


CREATE TEMP TABLE base_forecast AS(
  SELECT
    forecast_date,
    country_code,
    sku,
    warehouse_id,
    ROUND(CASE WHEN is_weightable IS TRUE THEN predicted_qty_baseline / 1000 ELSE predicted_qty_baseline END,4) AS predicted_qty_baseline,
    ROUND(CASE WHEN is_weightable IS TRUE THEN predicted_qty_effective / 1000 ELSE predicted_qty_effective END,4) AS predicted_qty_effective,
    ROUND(CASE WHEN is_weightable IS TRUE THEN predicted_qty_corrected / 1000 ELSE predicted_qty_corrected END,4) AS predicted_qty_corrected,
    CASE WHEN predicted_qty_baseline != predicted_qty_effective THEN TRUE ELSE FALSE END AS promo_day
  FROM `peya-data-origins-pro.cl_dmarts.scs_demand_forecast_v2`
  WHERE forecast_date BETWEEN fecha_limite_fcst AND fecha_run
  AND run_date > fecha_limite_fcst
  AND predicted_qty_baseline + predicted_qty_effective + predicted_qty_corrected > 0
);

CREATE TEMP TABLE base_camp AS( 
  SELECT DISTINCT
    country_code,
    sku,
    warehouse_id,
    campaign_id,
    create_date,
    start_timestamp,
    expire_timestamp,
    percentage_discount,
    platform_purpose
  FROM `peya-delivery-and-support.automated_tables_reports.promo_tool_planning_regional`
  WHERE DATE(start_timestamp) <= fecha_run
  AND create_date > fecha_limite_camp
);

CREATE TEMP TABLE base_sales AS(
  SELECT
    country_code,
    order_date,
    sku_id, 
    warehouse_id,
    delivered_quantity,
  FROM `peya-datamarts-pro.dm_dmarts.customer_orders_sku_level`
  WHERE order_date BETWEEN fecha_limite_sales AND fecha_run
);

CREATE TEMP TABLE base_ajustes AS(
  SELECT
    transaction_date,
    sku_id,
    warehouse_id,
    adjustment_reason,
    movement_id,
    CASE WHEN is_weightable IS TRUE THEN quantity / 1000 ELSE quantity END AS quantity,
  FROM `peya-datamarts-pro.dm_dmarts.stock_adjustments` sa
  LEFT JOIN weightables
    ON sa.sku_id = weightables.sku
    AND sa.country_code = weightables.country_code
  WHERE transaction_date BETWEEN fecha_limite_ajustes AND fecha_run
);

CREATE TEMP TABLE base_capacity_constraint_exo AS(
  SELECT
    planning_date,
    outbound_date,
    capacity_type,
    warehouse_id,
    sku,
    recommended_qty,
    ordered_qty,
  FROM `peya-delivery-and-support.automated_tables_reports.capacity_constraint_exo_BQ`
  WHERE planning_date BETWEEN fecha_limite_capacity_exo AND fecha_run
);

CREATE TEMP TABLE proveedores_crossdocking AS(
  SELECT
    NULL AS supplier_id,
    NULL AS supplier_name,
    NULL AS country_code
  UNION ALL SELECT 144, "ALISOST SOCIEDAD CIVIL ANONIMA", "ec"
  UNION ALL SELECT 261, "CHIVERIA S.A.", "ec"
  UNION ALL SELECT 528, "EQF EL QUESO FRANCES S.A.", "ec"
  UNION ALL SELECT 333, "EMBUTSER S.A.", "ec"
  UNION ALL SELECT 456, "Dibeal Refrigeración", "ec"
  UNION ALL SELECT 383, "HARISSALIMENTOS S.A.", "ec"
  UNION ALL SELECT 188, "KAARUFOOD CIA. LTDA", "ec"
  UNION ALL SELECT 74, "La Holandesa Ecuador", "ec"
  UNION ALL SELECT 213, "Lácteos González", "ec"
  UNION ALL SELECT 461, "PACOSE REFRIGERADOS", "ec"
  UNION ALL SELECT 632, "PANIFICADORA DEL SUR", "ec"
  UNION ALL SELECT 359, "PASTELO S.A.", "ec"
  UNION ALL SELECT 431, "PROALMEX (REFRIGERADOS)", "ec"
  UNION ALL SELECT 285, "QUALIBEST", "ec"
  UNION ALL SELECT 94, "Rey Lacteos", "ec"
  UNION ALL SELECT 45, "LA CORPABE", "ec"
  UNION ALL SELECT 352, "Grupo CYS Papaya & Plátano", "pe"
  UNION ALL SELECT 383, "Frutas Golden", "pe"
  UNION ALL SELECT 466, "CEYNA SAC", "pe"
);


## SKUs Global Catalog ##

CREATE TEMP TABLE exp_time_dc AS(
  SELECT
    et.sku,
    start_id,
    start_name,
    ROUND(SAFE_DIVIDE(SUM(exposure_time * predicted_qty_corrected),SUM(predicted_qty_corrected)),2) AS exposure_time_weighted_avg
  FROM `peya-delivery-and-support.automated_tables_reports.dmarts_exposure_time` et
  LEFT JOIN base_forecast
    ON base_forecast.sku = et.sku
    AND base_forecast.warehouse_id = et.end_id
    AND base_forecast.forecast_date < fecha_run - 7
  WHERE connection = "DC"
  AND predicted_qty_corrected IS NOT NULL
  GROUP BY et.sku, start_id, start_name
);

CREATE TEMP TABLE reple AS(
  SELECT
    reple.date,
    reple.country_code,
    reple.sku,
    reple.name AS product_name,
    reple.warehouse_id,
    reple.warehouse_name,
    reple.warehouse_is_dc,
    
    CASE
      WHEN (reple.country_code = "pe" AND supplier_id IN (352,383,466)) THEN "4e6a9924-41d3-4756-b0c3-3082b1bf3608"
      WHEN (reple.country_code = "ec" AND supplier_id IN (45,94,431,359,213,74,188,333,305,261) AND warehouse_name IN ("EC_19_Las Monjas","EC_8_Samborondon","EC_9_Aeropuerto")) THEN "87c71ec1-f491-4d36-bef2-f79006d0b5ef"
      WHEN (reple.country_code = "ec" AND supplier_id IN (45,461,94,285,431,359,213,74,188,383,333,305,261,144) AND warehouse_name IN ("EC_7_SantaClara","EC_4_Solca","EC_10_Tumbaco")) THEN "c949bee4-2495-4b72-b17d-a7db3248d633"
      ELSE reple.dc_warehouse_id
    END AS dc_warehouse_id,

    CASE
      WHEN (reple.country_code = "pe" AND supplier_id IN (352,383,466)) THEN "PE_25_FarmtoTable"
      WHEN (reple.country_code = "ec" AND supplier_id IN (45,94,431,359,213,74,188,333,305,261) AND warehouse_name IN ("EC_19_Las Monjas","EC_8_Samborondon","EC_9_Aeropuerto")) THEN "EC_15_DCH_Urdesa"
      WHEN (reple.country_code = "ec" AND supplier_id IN (45,461,94,285,431,359,213,74,188,383,333,305,261,144) AND warehouse_name IN ("EC_7_SantaClara","EC_4_Solca","EC_10_Tumbaco")) THEN "EC_20_CD_Ecuador_Solca_Congelados"

      ELSE reple.dc_warehouse_name
    END AS dc_warehouse_name,

    CASE
      WHEN (reple.country_code = "pe" AND supplier_id IN (352,383,466)) THEN "Centralized"
      WHEN (reple.country_code = "ec" AND supplier_id IN (45,94,431,359,213,74,188,333,305,261) AND warehouse_name IN ("EC_19_Las Monjas","EC_8_Samborondon","EC_9_Aeropuerto")) THEN "Centralized"
      WHEN (reple.country_code = "ec" AND supplier_id IN (45,461,94,285,431,359,213,74,188,383,333,305,261,144) AND warehouse_name IN ("EC_7_SantaClara","EC_4_Solca","EC_10_Tumbaco")) THEN "Centralized"
      WHEN dc_warehouse_id IS NOT NULL THEN "Centralized"
      ELSE "Direct"
    END AS distribution_channel,

    warehouse_region,
    CAST(reple.supplier_id AS STRING) AS supplier_id,
    reple.original_supplier_name AS supplier_name,
    reple.status_final,
    reple.status_final_catalog,
    reple.planner_detected,
    reple.level_one,
    reple.level_two,
    reple.level_three,
    COALESCE(basket_UF,"-") AS basket_UF,
    COALESCE(equivalent,"-") AS equivalent,
    COALESCE(ARRAY_AGG(pim.storage_type IGNORE NULLS ORDER BY pim.storage_type LIMIT 1)[SAFE_OFFSET(0)],"Ambient") AS storage_type,
    CASE WHEN is_weightable IS TRUE THEN TRUE ELSE FALSE END AS is_weightable,
    estrategia AS picking_type,
    COALESCE(sku_abc.sku_abc,"C") AS sku_abc,
    
    CAST(CASE
      WHEN dc_warehouse_id IS NULL THEN ROUND(exp_time_supplier_store.avg_lead_time, 0)
      ELSE ROUND(exp_time_dc_store.avg_lead_time, 0)
    END AS INT64) AS lead_time_store,

    CASE
      WHEN dc_warehouse_id IS NULL THEN exp_time_supplier_store.exposure_time
      ELSE exp_time_dc_store.exposure_time
    END AS exp_time_store,

    CASE
      WHEN (reple.country_code = "pe" AND supplier_id IN (352,383,466)) THEN COALESCE(exp_time_supplier_dc.exposure_time, exp_time_supplier_dc_2.exposure_time,10)
      WHEN (reple.country_code = "ec" AND supplier_id IN (45,94,431,359,213,74,188,333,305,261) AND warehouse_name IN ("EC_19_Las Monjas","EC_8_Samborondon","EC_9_Aeropuerto")) THEN COALESCE(exp_time_supplier_dc.exposure_time, exp_time_supplier_dc_2.exposure_time,10)
      WHEN (reple.country_code = "ec" AND supplier_id IN (45,461,94,285,431,359,213,74,188,383,333,305,261,144) AND warehouse_name IN ("EC_7_SantaClara","EC_4_Solca","EC_10_Tumbaco")) THEN COALESCE(exp_time_supplier_dc.exposure_time, exp_time_supplier_dc_2.exposure_time,10)
      WHEN dc_warehouse_id IS NULL THEN NULL
      WHEN estrategia IN ("PTR","PU") THEN COALESCE(exp_time_supplier_dc.exposure_time, exp_time_supplier_dc_2.exposure_time,10) + 1
      ELSE COALESCE(exp_time_supplier_dc.exposure_time, exp_time_supplier_dc_2.exposure_time,10)
    END AS exp_time_cd,

    exposure_time_weighted_avg

  FROM `peya-delivery-and-support.automated_tables_reports.reple_flag_supplier_portal_historical` reple
  LEFT JOIN `peya-delivery-and-support.automated_tables_reports.dmarts_exposure_time` exp_time_supplier_store
    ON exp_time_supplier_store.sku = reple.sku
    AND exp_time_supplier_store.start_id = CAST(reple.supplier_id AS STRING)
    AND exp_time_supplier_store.end_id = reple.warehouse_id
    AND exp_time_supplier_store.connection = "Supplier"
  LEFT JOIN `peya-delivery-and-support.automated_tables_reports.dmarts_exposure_time` exp_time_supplier_dc
    ON exp_time_supplier_dc.sku = reple.sku
    AND exp_time_supplier_dc.start_id = CAST(reple.supplier_id AS STRING)
    AND exp_time_supplier_dc.end_id = reple.dc_warehouse_id
    AND exp_time_supplier_dc.connection = "Supplier"
  LEFT JOIN(
    SELECT
        sku,
        end_id,
        MIN(exposure_time) AS exposure_time
    FROM `peya-delivery-and-support.automated_tables_reports.dmarts_exposure_time`
    WHERE connection = "Supplier"
    GROUP BY sku, end_id
  ) exp_time_supplier_dc_2
    ON exp_time_supplier_dc_2.sku = reple.sku
    AND exp_time_supplier_dc_2.end_id = reple.dc_warehouse_id
  LEFT JOIN `peya-delivery-and-support.automated_tables_reports.dmarts_exposure_time` exp_time_dc_store
    ON exp_time_dc_store.sku = reple.sku
    AND exp_time_dc_store.start_id = reple.dc_warehouse_id
    AND exp_time_dc_store.end_id = reple.warehouse_id
    AND exp_time_dc_store.connection = "DC"
  LEFT JOIN `peya-delivery-and-support.automated_tables_reports.Estrategias_Exo_Historical` picking_exo
    ON picking_exo.sku = reple.sku
    AND reple.dc_warehouse_id IN ("8f3fb459-4c33-4896-9f60-05fea1f40651")
    AND FECHA_APPEND_HISTORICO = fecha_run
  LEFT JOIN `peya-delivery-and-support.automated_tables_reports.SKU_ABC_planning_regional` sku_ABC
    ON sku_ABC.sku = reple.sku
    AND sku_ABC.country_code = reple.country_code
    AND DATE_TRUNC(sku_ABC.date, WEEK(MONDAY)) = DATE_TRUNC(reple.date, WEEK(MONDAY))
  LEFT JOIN weightables
    ON weightables.sku = reple.sku
    AND weightables.country_code = reple.country_code
  LEFT JOIN exp_time_dc
    ON exp_time_dc.sku = reple.sku
    AND exp_time_dc.start_id = reple.dc_warehouse_id
  LEFT JOIN pim
    ON pim.sku = reple.sku
    AND pim.country_code = reple.country_code
  LEFT JOIN equivalents
    ON equivalents.sku = reple.sku
    AND equivalents.country_code = reple.country_code
  WHERE reple.date = fecha_run
  GROUP BY ALL
);


#CREATE OR REPLACE TABLE `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree` PARTITION BY date CLUSTER BY country_code, supplier_name AS WITH

DELETE FROM `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree` WHERE date = fecha_run;

INSERT `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree` WITH


## Availability ##

availability_daily AS(
  SELECT 
    country_code, 
    sku,
    warehouse_id,
    "Filter" AS filter_looker,
    availability_horario,
    sales_forecast_quantity AS sales_forecast,
    sales_forecast_quantity * (1 - availability_horario) AS lost_sales
  FROM base_availability_daily
  WHERE period_day = fecha_run
  UNION ALL
    SELECT 
    country_code,
    sku,
    warehouse_id,
    "No filter" AS filter_looker,
    availability_horario,
    sales_forecast_quantity AS sales_forecast,
    sales_forecast_quantity * (1 - availability_horario) AS lost_sales
  FROM base_availability_daily
  WHERE period_day = fecha_run
  AND availability_horario != 1
  AND availability_horario != 0
),

availability_hourly AS(
  SELECT
    sku,
    warehouse_id,
    MAX(CASE WHEN hour = 0 AND available_hourly = 1 THEN "Yes" ELSE "No" END) AS availability_start_day,
    MAX(CASE WHEN hour = 23 AND available_hourly = 1 THEN "Yes" ELSE "No" END) AS availability_end_day
  FROM base_availability_hourly
  WHERE period_day = fecha_run
  GROUP BY 1,2
),


## Inventory ##

inventario AS(
  SELECT DISTINCT
    sku_id,
    warehouse_id,
    ROUND(stock_end_of_day,2) AS stock_end_of_day,
    ROUND(stock_reserved_quantity_day,2) AS reserved_stock_end_of_day,
    ROUND(stock_end_of_day - stock_reserved_quantity_day,2) AS available_stock_end_of_day,
    ROUND(sales_buffer,2) AS sales_buffer,
    IF((sales_buffer >= (stock_end_of_day - stock_reserved_quantity_day)) AND ((stock_end_of_day - stock_reserved_quantity_day) > 2),TRUE,FALSE) AS buffer_flag,
  FROM base_inventory
  WHERE date_local = fecha_run
),

inventario_day_before AS(
  SELECT DISTINCT
    sku_id,
    warehouse_id,
    stock_reserved_quantity_day AS reserved_stock_end_of_day_before,
  FROM base_inventory
  WHERE date_local = fecha_run - 1
),

inventario_cd_day_less_available_stock_wh_level AS(
  SELECT
    country_code,
    sku,
    warehouse_id,
    dc_warehouse_id,
    distribution_channel,
    exp_time_cd,
    exp_time_store,
    exposure_time_weighted_avg,
    date_day_less_stock_available_cd,
    ROUND(stock_cd_day_less_stock_available_cd,2) AS stock_cd_day_less_stock_available_cd,
    ROUND(reserved_stock_cd_day_less_stock_available_cd,2) AS reserved_stock_cd_day_less_stock_available_cd,
    ROUND(blocked_stock_cd_day_less_stock_available_cd,2) AS blocked_stock_cd_day_less_stock_available_cd,
    ROUND(available_stock_cd_day_less_stock_available_cd,2) AS available_stock_cd_day_less_stock_available_cd,
  FROM(
    SELECT
      reple.country_code,
      reple.sku,
      reple.warehouse_id,
      reple.dc_warehouse_id,
      distribution_channel,
      exp_time_cd,
      exp_time_store,
      exposure_time_weighted_avg,
      date_local AS date_day_less_stock_available_cd,
      stock_end_of_day AS stock_cd_day_less_stock_available_cd,
      stock_reserved_quantity_day AS reserved_stock_cd_day_less_stock_available_cd,
      COALESCE(Bloqued_Quantity_Dia,0) AS blocked_stock_cd_day_less_stock_available_cd,
      GREATEST(stock_end_of_day - stock_reserved_quantity_day - COALESCE(Bloqued_Quantity_Dia,0),0) AS available_stock_cd_day_less_stock_available_cd,
      ROW_NUMBER() OVER (PARTITION BY reple.sku, reple.warehouse_id, reple.dc_warehouse_id ORDER BY (stock_end_of_day - stock_reserved_quantity_day - COALESCE(Bloqued_Quantity_Dia,0)) ASC, date_local DESC) AS row_num 
    FROM reple
    LEFT JOIN base_inventory
      ON base_inventory.sku_id = reple.sku 
      AND base_inventory.warehouse_id = reple.dc_warehouse_id
    LEFT JOIN base_bloqueos
      ON base_inventory.warehouse_id = base_bloqueos.warehouse_id
      AND base_inventory.date_local = base_bloqueos.dia
      AND base_inventory.sku_id = base_bloqueos.sku
      AND Bloqued_Quantity_Dia > 0
    WHERE date_local BETWEEN fecha_run - exp_time_store AND fecha_run 
  )
WHERE row_num = 1
),

inventario_cd_day_less_available_stock AS(
  SELECT * EXCEPT(rn, warehouse_id)
  FROM (
    SELECT
      t.*,
      ROW_NUMBER() OVER (PARTITION BY country_code, sku, dc_warehouse_id ORDER BY exp_time_store ASC) AS rn
    FROM inventario_cd_day_less_available_stock_wh_level t
  )
  WHERE rn = 1
),


## Purchase Orders (Direct Suppliers) ##

on_time_po_direct AS(
  SELECT
    reple.sku,
    reple.warehouse_id,
    IF(COUNT(po_number) > 0,1,0) AS po_delay_flag,
    ARRAY_AGG(po_number ORDER BY promised_timestamp ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_po_number,
    ARRAY_AGG(DATE(po_creation_timestamp) ORDER BY promised_timestamp ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_po_creation_date,
    ARRAY_AGG(DATE(promised_timestamp) ORDER BY promised_timestamp ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_po_promised_date,
    ARRAY_AGG(STRUCT(po_number,DATE(promised_timestamp) AS promised_date,DATE_DIFF(fecha_run, DATE(promised_timestamp), DAY) AS dias_retraso)
      ORDER BY promised_timestamp ASC LIMIT 1)[SAFE_OFFSET(0)].dias_retraso + 1 AS top_delay_po_delayed_days
  FROM reple
  LEFT JOIN base_po pos
    ON reple.sku = pos.sku_id
    AND reple.warehouse_id = pos.warehouse_id
  WHERE (po_status NOT IN ('done','partially_inbounded') OR fecha_run < DATE(receiving_timestamp))
  AND po_status NOT IN ('canceled','cancellation_requested')
  AND NOT((po_status IN ('confirmed','pending','in_progress')) AND (DATE_DIFF(DATE_SUB(fecha_run, INTERVAL 1 DAY), DATE(po_creation_timestamp), DAY) > 30))
  AND distribution_channel = "Direct"
  GROUP BY 1,2
),

last_po_recommendation_direct AS(
  SELECT
    recommendation_1.order_date,
    recommendation_1.expected_delivery_date_1,
    reple.sku,
    reple.warehouse_id,
    recommendation_1.quantity AS po_first_run_quantity,
    recommendation_2.quantity AS po_second_run_quantity,
    recommendation_1.untrimmed_quantity AS po_first_run_untrimmed_quantity,
    recommendation_2.untrimmed_quantity AS po_second_run_untrimmed_quantity,
    recommendation_1.storage_trimmed_quantity AS po_first_run_storage_trimmed_quantity,
    recommendation_2.storage_trimmed_quantity AS po_second_run_storage_trimmed_quantity,
    recommendation_1.flow_trimmed_quantity AS po_first_run_flow_trimmed_quantity,
    recommendation_2.flow_trimmed_quantity AS po_second_run_flow_trimmed_quantity,
  FROM reple
  LEFT JOIN base_recommendation_po_direct recommendation_1
    ON reple.sku = recommendation_1.sku
    AND reple.warehouse_id = recommendation_1.target_id
    AND recommendation_1.recommendation_type = "1st Run"
  LEFT JOIN base_recommendation_po_direct recommendation_2
    ON reple.sku = recommendation_2.sku
    AND reple.warehouse_id = recommendation_2.target_id
    AND recommendation_2.recommendation_type = "2nd Run"
  WHERE recommendation_1.expected_delivery_date_1 BETWEEN fecha_run - exp_time_store AND fecha_run
  AND recommendation_2.expected_delivery_date_1 BETWEEN fecha_run - exp_time_store AND fecha_run
  QUALIFY ROW_NUMBER() OVER (PARTITION BY sku, warehouse_id ORDER BY recommendation_1.expected_delivery_date_1 DESC, recommendation_1.recommendation_id DESC) = 1
),


last_po_supplier_direct AS(
  SELECT DISTINCT
    supplier_id,
    warehouse_id,
    po_number AS last_po_po_number,
    DATE(po_creation_timestamp) AS last_po_creation_date,
    cancel_reason AS last_po_cancel_reason,
    IF(cancel_reason IS NOT NULL,TRUE,FALSE) AS last_po_cancel_flag,
    IF(cancel_reason IN ('Payment Issue','Supplier payments issue'),1,0) AS payment_supplier_flag
  FROM(
    SELECT
      base_po.supplier_id,
      base_po.warehouse_id,
      po_number,
      po_creation_timestamp,
      cancel_reason,
      ROW_NUMBER() OVER (PARTITION BY base_po.supplier_id, base_po.warehouse_id ORDER BY promised_timestamp DESC, (cancel_reason IS NULL) DESC, po_creation_timestamp DESC) AS row_num
    FROM base_po
    LEFT JOIN reple
      ON reple.sku = base_po.sku_id 
      AND reple.warehouse_id = base_po.warehouse_id
    WHERE po_status NOT IN ('confirmed','pending','in_progress')
    AND (cancel_reason IS NULL OR cancel_reason NOT IN ('User error / Test PO','Picker opened PO by mistake'))
    AND distribution_channel = "Direct"
  )
  WHERE row_num = 1
),

last_po_sku_warehouse_direct AS(
  SELECT
    sku_id,
    warehouse_id,
    po_number AS last_po_po_number,
    DATE(po_creation_timestamp) AS last_po_creation_date,
    cancel_reason AS last_po_cancel_reason,
    ordered_qty,
    IF(cancel_reason IS NOT NULL,TRUE,FALSE) AS last_po_cancel_flag,
    IF(cancel_reason IN ('Payment Issue','Supplier payments issue'),1,0) AS payment_supplier_flag,
    IF(cancel_reason IN('Supplier non fulfillment','Stock not available'),1, 0) AS non_fulfillment_supplier_flag,
    IF(cancel_reason IN('MOQ is not met','MOV / MOQ is incorrect'),1, 0) AS moq_not_met_flag,
    IF(cancel_reason IN('Incorrect trade costs in PO','Incorrect link to supplier','Incorrect Prices','REJECTED BY SM','PO rejected on site (Barcodes issue)','Barcode Issue','Discontinued SKU'),1, 0) AS commercial_masterdata_flag,
    IF(cancel_reason IN('PO rejected on site (Capacity issue)'),1, 0) AS storage_store_capacity_flag,
    IF(cancel_reason IN('AUTO CANCELLED'),1, 0) AS po_auto_cancelled_flag,
    IF(cancel_reason IN('PO rejected on site (Quality issue)'),1, 0) AS quality_inbound_flag,
  FROM(
    SELECT
      base_po.sku_id,
      base_po.warehouse_id,
      po_number,
      po_creation_timestamp,
      cancel_reason,
      ordered_qty,
      ROW_NUMBER() OVER (PARTITION BY sku_id, base_po.warehouse_id ORDER BY promised_timestamp DESC, (cancel_reason IS NULL) DESC, po_creation_timestamp DESC) AS row_num
    FROM base_po
    LEFT JOIN reple
      ON reple.sku = base_po.sku_id 
      AND reple.warehouse_id = base_po.warehouse_id
    WHERE po_status NOT IN ('confirmed','pending','in_progress')
    AND (cancel_reason IS NULL OR cancel_reason NOT IN ('User error / Test PO','Picker opened PO by mistake'))
    AND distribution_channel = "Direct"
  )
  WHERE row_num = 1
),

last_po_completed_direct_last_day AS(
  SELECT
    base_po.*,
    recommendation_1.order_date,
    recommendation_1.quantity AS first_run_quantity,
    recommendation_2.quantity AS second_run_quantity,
    CASE
      WHEN external_recommendation_id = recommendation_1.recommendation_id THEN recommendation_1.quantity
      WHEN external_recommendation_id = recommendation_2.recommendation_id THEN recommendation_2.quantity
      WHEN recommendation_1.quantity = ordered_qty THEN recommendation_1.quantity
      WHEN recommendation_2.quantity = ordered_qty THEN recommendation_2.quantity
      ELSE recommendation_1.quantity
    END AS selected_quantity,
    
    recommendation_1.untrimmed_quantity AS first_run_untrimmed_quantity,
    recommendation_2.untrimmed_quantity AS second_run_untrimmed_quantity,
    CASE
      WHEN external_recommendation_id = recommendation_1.recommendation_id THEN recommendation_1.untrimmed_quantity
      WHEN external_recommendation_id = recommendation_2.recommendation_id THEN recommendation_2.untrimmed_quantity
      WHEN recommendation_1.quantity = ordered_qty THEN recommendation_1.untrimmed_quantity
      WHEN recommendation_2.quantity = ordered_qty THEN recommendation_2.untrimmed_quantity
      ELSE recommendation_1.untrimmed_quantity
    END AS selected_untrimmed_quantity,
    
    recommendation_1.storage_trimmed_quantity AS first_run_storage_trimmed_quantity,
    recommendation_2.storage_trimmed_quantity AS second_run_storage_trimmed_quantity,
    CASE
      WHEN external_recommendation_id = recommendation_1.recommendation_id THEN recommendation_1.storage_trimmed_quantity
      WHEN external_recommendation_id = recommendation_2.recommendation_id THEN recommendation_2.storage_trimmed_quantity
      WHEN recommendation_1.quantity = ordered_qty THEN recommendation_1.storage_trimmed_quantity
      WHEN recommendation_2.quantity = ordered_qty THEN recommendation_2.storage_trimmed_quantity
      ELSE recommendation_1.storage_trimmed_quantity
    END AS selected_storage_trimmed_quantity,
    
    recommendation_1.flow_trimmed_quantity AS first_run_flow_trimmed_quantity,
    recommendation_2.flow_trimmed_quantity AS second_run_flow_trimmed_quantity,
    CASE
      WHEN external_recommendation_id = recommendation_1.recommendation_id THEN recommendation_1.flow_trimmed_quantity
      WHEN external_recommendation_id = recommendation_2.recommendation_id THEN recommendation_2.flow_trimmed_quantity
      WHEN recommendation_1.quantity = ordered_qty THEN recommendation_1.flow_trimmed_quantity
      WHEN recommendation_2.quantity = ordered_qty THEN recommendation_2.flow_trimmed_quantity
      ELSE recommendation_1.flow_trimmed_quantity
    END AS selected_flow_trimmed_quantity,
    
    MAX(DATE(receiving_timestamp)) OVER (PARTITION BY sku_id, base_po.warehouse_id) AS last_receiving_date
  FROM base_po
  LEFT JOIN reple
    ON reple.sku = base_po.sku_id 
    AND reple.warehouse_id = base_po.warehouse_id
  LEFT JOIN base_recommendation_po_direct recommendation_1
    ON base_po.sku_id = recommendation_1.sku
    AND base_po.warehouse_id = recommendation_1.target_id
    AND DATE(base_po.po_creation_timestamp) = recommendation_1.order_date
    AND recommendation_1.recommendation_type = "1st Run"
  LEFT JOIN base_recommendation_po_direct recommendation_2
    ON base_po.sku_id = recommendation_2.sku
    AND base_po.warehouse_id = recommendation_2.target_id
    AND DATE(base_po.po_creation_timestamp) = recommendation_2.order_date
    AND recommendation_2.recommendation_type = "2nd Run"
  LEFT JOIN base_po_matching
    ON base_po.po_number = base_po_matching.po_order_id
  WHERE po_status = 'done'
  AND fecha_run >= DATE(receiving_timestamp)
  AND distribution_channel = 'Direct'
),

last_po_completed_direct AS(
  SELECT
    sku_id,
    warehouse_id,
    ARRAY_AGG(DATE(po_creation_timestamp) ORDER BY ordered_qty - received_qty DESC LIMIT 1)[OFFSET(0)] AS last_po_completed_creation_date,
    ARRAY_AGG(DATE(promised_timestamp) ORDER BY ordered_qty - received_qty DESC LIMIT 1)[OFFSET(0)] AS last_po_completed_promised_date,
    last_receiving_date AS last_po_completed_receiving_date,
    ARRAY_AGG(po_number ORDER BY ordered_qty - received_qty DESC LIMIT 1)[OFFSET(0)] AS last_po_completed_po_number,
    SUM(first_run_quantity) AS last_po_completed_first_recommendation_qty,
    SUM(second_run_quantity) AS last_po_completed_second_recommendation_qty,
    SUM(selected_quantity) AS last_po_completed_selected_recommendation_qty,
    SUM(first_run_untrimmed_quantity) AS last_po_completed_first_untrimmed_qty,
    SUM(second_run_untrimmed_quantity) AS last_po_completed_second_untrimmed_qty,
    SUM(selected_untrimmed_quantity) AS last_po_completed_selected_untrimmed_qty,
    SUM(first_run_storage_trimmed_quantity) AS last_po_completed_first_storage_trimmed_qty,
    SUM(second_run_storage_trimmed_quantity) AS last_po_completed_second_storage_trimmed_qty,
    SUM(selected_storage_trimmed_quantity) AS last_po_completed_selected_storage_trimmed_qty,
    SUM(first_run_flow_trimmed_quantity) AS last_po_completed_first_flow_trimmed_qty,
    SUM(second_run_flow_trimmed_quantity) AS last_po_completed_second_flow_trimmed_qty,
    SUM(selected_flow_trimmed_quantity) AS last_po_completed_selected_flow_trimmed_qty,
    SUM(ordered_qty) AS last_po_completed_ordered_qty,
    SUM(received_qty) AS last_po_completed_received_qty,
    COALESCE(SAFE_DIVIDE(SUM(received_qty), SUM(ordered_qty)), 0) AS last_po_fill_rate
  FROM last_po_completed_direct_last_day
  WHERE DATE(receiving_timestamp) = last_receiving_date
  GROUP BY sku_id, warehouse_id, last_receiving_date
),

fillrate_0_30_days_direct AS(
  SELECT
    sku_id,
    po.warehouse_id,
    SUM(COALESCE(ordered_qty,0)) AS last_30_days_ordered_qty,
    SUM(COALESCE(received_qty,0)) AS last_30_days_received_qty,
    CASE WHEN (SUM(COALESCE(ordered_qty,0)) > 0 AND SUM(COALESCE(received_qty,0)) = 0) THEN 1 ELSE 0 END AS flag_fillrate_0_30_days_direct
  FROM base_po po
  LEFT JOIN reple
      ON reple.sku = po.sku_id 
      AND reple.warehouse_id = po.warehouse_id
  WHERE promised_timestamp BETWEEN fecha_run - 30 AND fecha_run
  AND po_status IN('done','partially_inbounded','completion_requested')
  AND distribution_channel = "Direct"
  GROUP BY 1,2
),

fillrate_0_60_days_direct AS(
  SELECT
    sku_id,
    po.warehouse_id,
    SUM(COALESCE(ordered_qty,0)) AS last_60_days_ordered_qty,
    SUM(COALESCE(received_qty,0)) AS last_60_days_received_qty,
    CASE WHEN (SUM(COALESCE(ordered_qty,0)) > 0 AND SUM(COALESCE(received_qty,0)) = 0) THEN 1 ELSE 0 END AS flag_fillrate_0_60_days_direct
  FROM base_po po
  LEFT JOIN reple
      ON reple.sku = po.sku_id 
      AND reple.warehouse_id = po.warehouse_id
  WHERE promised_timestamp BETWEEN fecha_run - 60 AND fecha_run
  AND po_status IN('done','partially_inbounded','completion_requested')
  AND distribution_channel = "Direct"
  GROUP BY 1,2
),

no_po_direct AS(
  SELECT
    reple.sku,
    reple.warehouse_id,
    COUNT(DISTINCT CASE WHEN DATE(po_creation_timestamp) BETWEEN DATE_SUB(fecha_run, INTERVAL 2 * exp_time_store DAY) AND fecha_run THEN po_number END) AS po_generated_qty,
    COUNT(DISTINCT CASE WHEN order_date BETWEEN DATE_SUB(fecha_run, INTERVAL 2 * exp_time_store DAY) AND fecha_run THEN recommendation_id END) AS po_recommendation_qty
  FROM reple
  LEFT JOIN base_po pos
    ON reple.sku = pos.sku_id
    AND reple.warehouse_id = pos.warehouse_id
  LEFT JOIN base_recommendation_po_direct
    ON reple.sku = base_recommendation_po_direct.sku
    AND reple.warehouse_id = base_recommendation_po_direct.target_id
  GROUP BY 1,2
),


## Purchase Orders (Centralized Suppliers) ##

on_time_po_cd AS(
  SELECT
    sku_id,
    dc_warehouse_id,
    IF(COUNT(po_number) > 0,1,0) AS po_delay_flag,
    ARRAY_AGG(po_number ORDER BY promised_timestamp ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_po_number,
    ARRAY_AGG(DATE(po_creation_timestamp) ORDER BY promised_timestamp ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_po_creation_date,
    ARRAY_AGG(DATE(promised_timestamp) ORDER BY promised_timestamp ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_po_promised_date,
    ARRAY_AGG(STRUCT(po_number,DATE(promised_timestamp) AS promised_date,DATE_DIFF(fecha_run, DATE(promised_timestamp), DAY) AS dias_retraso)
      ORDER BY promised_timestamp ASC LIMIT 1)[SAFE_OFFSET(0)].dias_retraso + 1 AS top_delay_po_delayed_days
  FROM inventario_cd_day_less_available_stock inv
  LEFT JOIN base_po pos
    ON inv.sku = pos.sku_id
    AND inv.dc_warehouse_id = pos.warehouse_id
  WHERE promised_timestamp <= date_day_less_stock_available_cd
  AND (po_status NOT IN ('done','partially_inbounded') OR date_day_less_stock_available_cd < DATE(receiving_timestamp))
  AND po_status NOT IN ('canceled','cancellation_requested')
  AND NOT((po_status IN ('confirmed','pending','in_progress')) AND (DATE_DIFF(DATE_SUB(fecha_run, INTERVAL 1 DAY), DATE(po_creation_timestamp), DAY) > 30))
  GROUP BY 1,2
),

last_po_supplier_cd AS(
  SELECT DISTINCT
    supplier_id,
    dc_warehouse_id,
    po_number AS last_po_po_number,
    DATE(po_creation_timestamp) AS last_po_creation_date,
    cancel_reason AS last_po_cancel_reason,
    IF(cancel_reason IS NOT NULL,TRUE,FALSE) AS last_po_cancel_flag,
    IF(cancel_reason IN ('Payment Issue','Supplier payments issue'),1,0) AS payment_supplier_flag
  FROM(
    SELECT
      supplier_id,
      dc_warehouse_id,
      po_number,
      po_creation_timestamp,
      cancel_reason,
      ROW_NUMBER() OVER (PARTITION BY supplier_id, dc_warehouse_id ORDER BY promised_timestamp DESC) AS row_num
    FROM inventario_cd_day_less_available_stock inv
    LEFT JOIN base_po pos
      ON inv.sku = pos.sku_id
      AND inv.dc_warehouse_id = pos.warehouse_id
    WHERE promised_timestamp <= date_day_less_stock_available_cd
    AND po_status NOT IN ('confirmed','pending','in_progress')
    AND (cancel_reason IS NULL OR cancel_reason NOT IN ('User error / Test PO','Picker opened PO by mistake'))
  )
  WHERE row_num = 1
),

last_po_sku_warehouse_cd AS(
  SELECT
    sku,
    dc_warehouse_id,
    date_day_less_stock_available_cd,
    po_number AS last_po_po_number,
    DATE(po_creation_timestamp) AS last_po_creation_date,
    cancel_reason AS last_po_cancel_reason,
    ordered_qty,
    IF(cancel_reason IS NOT NULL,TRUE,FALSE) AS last_po_cancel_flag,
    IF(cancel_reason IN ('Payment Issue','Supplier payments issue'),1,0) AS payment_supplier_flag,
    IF(cancel_reason IN('Supplier non fulfillment','Stock not available'),1, 0) AS non_fulfillment_supplier_flag,
    IF(cancel_reason IN('MOQ is not met','MOV / MOQ is incorrect'),1, 0) AS moq_not_met_flag,
    IF(cancel_reason IN('Incorrect trade costs in PO','Incorrect link to supplier','Incorrect Prices','REJECTED BY SM','PO rejected on site (Barcodes issue)','Barcode Issue','Discontinued SKU'),1, 0) AS commercial_masterdata_flag,
    IF(cancel_reason IN('PO rejected on site (Capacity issue)'),1, 0) AS inbound_dc_capacity_flag,
    IF(cancel_reason IN('AUTO CANCELLED'),1, 0) AS po_auto_cancelled_flag,
    IF(cancel_reason IN('PO rejected on site (Quality issue)'),1, 0) AS quality_inbound_flag,
  FROM(
    SELECT 
      sku,
      dc_warehouse_id,
      date_day_less_stock_available_cd,
      po_number,
      po_creation_timestamp,
      cancel_reason,
      ordered_qty,
      ROW_NUMBER() OVER (PARTITION BY sku_id, dc_warehouse_id ORDER BY promised_timestamp DESC, (cancel_reason IS NULL) DESC, po_creation_timestamp DESC) AS row_num
    FROM inventario_cd_day_less_available_stock inv
    LEFT JOIN base_po pos
      ON inv.sku = pos.sku_id
      AND inv.dc_warehouse_id = pos.warehouse_id
    WHERE promised_timestamp <= date_day_less_stock_available_cd
    AND po_status NOT IN ('confirmed','pending','in_progress')
    AND (cancel_reason IS NULL OR cancel_reason NOT IN ('User error / Test PO','Picker opened PO by mistake'))
  )
  WHERE row_num = 1
),

last_po_completed_cd_last_day AS(
  SELECT
    pos.*,
    recommendation_1.quantity AS first_run_quantity,
    recommendation_2.quantity AS second_run_quantity,
    CASE
      WHEN external_recommendation_id = recommendation_1.recommendation_id THEN recommendation_1.quantity
      WHEN external_recommendation_id = recommendation_2.recommendation_id THEN recommendation_2.quantity
      WHEN recommendation_1.quantity = ordered_qty THEN recommendation_1.quantity
      WHEN recommendation_2.quantity = ordered_qty THEN recommendation_2.quantity
      ELSE recommendation_1.quantity
    END AS quantity_selected,
    inv.dc_warehouse_id,
    inv.date_day_less_stock_available_cd,
    MAX(DATE(pos.receiving_timestamp)) OVER (PARTITION BY pos.sku_id, pos.warehouse_id) AS last_receiving_date
  FROM inventario_cd_day_less_available_stock inv
  LEFT JOIN base_po pos
    ON inv.sku = pos.sku_id
    AND inv.dc_warehouse_id = pos.warehouse_id
  LEFT JOIN base_recommendation_po_cd recommendation_1
    ON pos.sku_id = recommendation_1.sku
    AND pos.warehouse_id = recommendation_1.target_id
    AND DATE(pos.po_creation_timestamp) = recommendation_1.order_date
    AND recommendation_1.recommendation_type = "1st Run"
  LEFT JOIN base_recommendation_po_cd recommendation_2
    ON pos.sku_id = recommendation_2.sku
    AND pos.warehouse_id = recommendation_1.target_id
    AND DATE(pos.po_creation_timestamp) = recommendation_2.order_date
    AND recommendation_2.recommendation_type = "2nd Run"
  LEFT JOIN base_po_matching
    ON pos.po_number = base_po_matching.po_order_id
  WHERE pos.po_status = 'done'
  AND inv.date_day_less_stock_available_cd >= DATE(pos.receiving_timestamp)
),

last_po_completed_cd AS(
  SELECT
    sku_id,
    dc_warehouse_id,
    ARRAY_AGG(DATE(po_creation_timestamp) ORDER BY ordered_qty - received_qty DESC LIMIT 1)[OFFSET(0)] AS last_po_completed_creation_date,
    ARRAY_AGG(DATE(promised_timestamp) ORDER BY ordered_qty - received_qty DESC LIMIT 1)[OFFSET(0)] AS last_po_completed_promised_date,
    last_receiving_date AS last_po_completed_receiving_date,
    ARRAY_AGG(po_number ORDER BY ordered_qty - received_qty DESC LIMIT 1)[OFFSET(0)] AS last_po_completed_po_number,
    SUM(first_run_quantity) AS last_po_completed_first_recommendation_qty,
    SUM(second_run_quantity) AS last_po_completed_second_recommendation_qty,
    SUM(quantity_selected) AS last_po_completed_selected_recommendation_qty,
    SUM(ordered_qty) AS last_po_completed_ordered_qty,
    SUM(received_qty) AS last_po_completed_received_qty,
    COALESCE(SAFE_DIVIDE(SUM(received_qty), SUM(ordered_qty)), 0) AS last_po_fill_rate
  FROM last_po_completed_cd_last_day
  WHERE DATE(receiving_timestamp) = last_receiving_date
  GROUP BY sku_id, dc_warehouse_id, last_receiving_date
),

fillrate_0_30_days_cd AS(
  SELECT
    po.sku_id,
    dc_warehouse_id,
    SUM(COALESCE(ordered_qty,0)) AS last_30_days_ordered_qty,
    SUM(COALESCE(received_qty,0)) AS last_30_days_received_qty,
    CASE WHEN (SUM(COALESCE(ordered_qty,0)) > 0 AND SUM(COALESCE(received_qty,0)) = 0) THEN 1 ELSE 0 END AS flag_fillrate_0_30_days_cd
  FROM base_po po
  LEFT JOIN inventario_cd_day_less_available_stock inv
    ON inv.sku = po.sku_id
    AND inv.dc_warehouse_id = po.warehouse_id
  WHERE promised_timestamp BETWEEN fecha_run - 30 AND fecha_run
  AND po_status IN('done','partially_inbounded','completion_requested')
  AND distribution_channel = "Centralized"
  GROUP BY 1,2
),

fillrate_0_60_days_cd AS(
  SELECT
    sku_id,
    dc_warehouse_id,
    SUM(COALESCE(ordered_qty,0)) AS last_60_days_ordered_qty,
    SUM(COALESCE(received_qty,0)) AS last_60_days_received_qty,
    CASE WHEN (SUM(COALESCE(ordered_qty,0)) > 0 AND SUM(COALESCE(received_qty,0)) = 0) THEN 1 ELSE 0 END AS flag_fillrate_0_60_days_cd
  FROM base_po po
  LEFT JOIN inventario_cd_day_less_available_stock inv
    ON inv.sku = po.sku_id
    AND inv.dc_warehouse_id = po.warehouse_id
  WHERE promised_timestamp BETWEEN fecha_run - 60 AND fecha_run
  AND po_status IN('done','partially_inbounded','completion_requested')
  AND distribution_channel = "Centralized"
  GROUP BY 1,2
),

no_po_cd AS(
  SELECT
    sku_id,
    dc_warehouse_id,
    COUNT(DISTINCT CASE WHEN DATE(po_creation_timestamp) BETWEEN DATE_SUB(date_day_less_stock_available_cd, INTERVAL 2 * exp_time_cd DAY) AND date_day_less_stock_available_cd THEN po_number END) AS po_generated_qty,
    COUNT(DISTINCT CASE WHEN order_date BETWEEN DATE_SUB(date_day_less_stock_available_cd, INTERVAL 2 * exp_time_cd DAY) AND date_day_less_stock_available_cd THEN recommendation_id END) AS po_recommendation_qty
  FROM inventario_cd_day_less_available_stock inv
  LEFT JOIN base_po pos
    ON inv.sku = pos.sku_id 
    AND inv.dc_warehouse_id = pos.warehouse_id
  LEFT JOIN base_recommendation_po_cd
    ON inv.sku = base_recommendation_po_cd.sku
    AND inv.dc_warehouse_id = base_recommendation_po_cd.target_id
  GROUP BY 1,2
),


## Store Transfers ##

on_time_st AS(
  SELECT
    reple.sku,
    reple.warehouse_id,
    IF(COUNT(transfer_id) > 0,1,0) AS st_delay_flag,
    ARRAY_AGG(transfer_id ORDER BY expected_delivery_at ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_st_transfer_id,
    ARRAY_AGG(transfer_status ORDER BY expected_delivery_at ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_st_transfer_status,
    ARRAY_AGG(DATE(created_at) ORDER BY expected_delivery_at ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_st_created_date,
    ARRAY_AGG(DATE(expected_delivery_at) ORDER BY expected_delivery_at ASC LIMIT 1)[SAFE_OFFSET(0)] AS top_delay_st_expected_delivery_date,
    ARRAY_AGG(STRUCT(transfer_id,DATE(expected_delivery_at) AS promised_date,DATE_DIFF(fecha_run, DATE(expected_delivery_at), DAY) AS dias_retraso)
      ORDER BY expected_delivery_at ASC LIMIT 1)[SAFE_OFFSET(0)].dias_retraso + 1 AS top_delay_st_delayed_days
  FROM reple
  LEFT JOIN base_st sts
    ON reple.sku = sts.sku_id 
    AND reple.warehouse_id = sts.destination_warehouse_id
  WHERE transfer_status NOT IN ('COMPLETED','PARTIALLY_INBOUNDED','CANCELED','CANCELLATION')
  AND NOT((transfer_status IN ('PENDING','CONFIRMING','CREATED')) AND (DATE_DIFF(DATE_SUB(fecha_run, INTERVAL 1 DAY), DATE(created_at), DAY) > 30))
  GROUP BY 1,2
),

missing_reception AS(
  SELECT DISTINCT
    transaction_date,
    sku_id,
    warehouse_id,
    reference_id,
    SUM(-quantity) AS last_st_completed_missing_reception_qty
  FROM base_movimientos
  WHERE adjustment_reason = "Missing_Putaway"
  GROUP BY 1,2,3,4
),

last_st_recommendation AS(
  SELECT
    recommendation_1.order_date,
    recommendation_1.expected_delivery_date_1,
    reple.sku,
    reple.warehouse_id,
    recommendation_1.quantity AS st_first_run_quantity,
    recommendation_2.quantity AS st_second_run_quantity,
    recommendation_1.untrimmed_quantity AS st_first_run_untrimmed_quantity,
    recommendation_2.untrimmed_quantity AS st_second_run_untrimmed_quantity,
    recommendation_1.storage_trimmed_quantity AS st_first_run_storage_trimmed_quantity,
    recommendation_2.storage_trimmed_quantity AS st_second_run_storage_trimmed_quantity,
    recommendation_1.flow_trimmed_quantity AS st_first_run_flow_trimmed_quantity,
    recommendation_2.flow_trimmed_quantity AS st_second_run_flow_trimmed_quantity,
  FROM reple
  LEFT JOIN base_recommendation_st recommendation_1
    ON reple.sku = recommendation_1.sku
    AND reple.warehouse_id = recommendation_1.target_id
    AND recommendation_1.recommendation_type = "1st Run"
  LEFT JOIN base_recommendation_st recommendation_2
    ON reple.sku = recommendation_2.sku
    AND reple.warehouse_id = recommendation_2.target_id
    AND recommendation_2.recommendation_type = "2nd Run"
  WHERE recommendation_1.expected_delivery_date_1 BETWEEN fecha_run - exp_time_store AND fecha_run
  AND recommendation_2.expected_delivery_date_1 BETWEEN fecha_run - exp_time_store AND fecha_run
  QUALIFY ROW_NUMBER() OVER (PARTITION BY sku, warehouse_id ORDER BY recommendation_1.expected_delivery_date_1 DESC, recommendation_1.recommendation_id DESC) = 1
),

last_st_completed_last_day AS(
  SELECT
    base_st.*,
    recommendation_1.order_date,
    recommendation_1.quantity AS first_run_quantity,
    recommendation_2.quantity AS second_run_quantity,
    CASE
      WHEN external_recommendation_id = recommendation_1.recommendation_id THEN recommendation_1.quantity
      WHEN external_recommendation_id = recommendation_2.recommendation_id THEN recommendation_2.quantity
      WHEN recommendation_1.quantity = requested_qty THEN recommendation_1.quantity
      WHEN recommendation_2.quantity = requested_qty THEN recommendation_2.quantity
      ELSE recommendation_1.quantity
    END AS quantity_selected,

    recommendation_1.untrimmed_quantity AS first_run_untrimmed_quantity,
    recommendation_2.untrimmed_quantity AS second_run_untrimmed_quantity,
    CASE
      WHEN external_recommendation_id = recommendation_1.recommendation_id THEN recommendation_1.untrimmed_quantity
      WHEN external_recommendation_id = recommendation_2.recommendation_id THEN recommendation_2.untrimmed_quantity
      WHEN recommendation_1.quantity = requested_qty THEN recommendation_1.untrimmed_quantity
      WHEN recommendation_2.quantity = requested_qty THEN recommendation_2.untrimmed_quantity
      ELSE recommendation_1.untrimmed_quantity
    END AS selected_untrimmed_quantity,
    
    recommendation_1.storage_trimmed_quantity AS first_run_storage_trimmed_quantity,
    recommendation_2.storage_trimmed_quantity AS second_run_storage_trimmed_quantity,
    CASE
      WHEN external_recommendation_id = recommendation_1.recommendation_id THEN recommendation_1.storage_trimmed_quantity
      WHEN external_recommendation_id = recommendation_2.recommendation_id THEN recommendation_2.storage_trimmed_quantity
      WHEN recommendation_1.quantity = requested_qty THEN recommendation_1.storage_trimmed_quantity
      WHEN recommendation_2.quantity = requested_qty THEN recommendation_2.storage_trimmed_quantity
      ELSE recommendation_1.storage_trimmed_quantity
    END AS selected_storage_trimmed_quantity,
    
    recommendation_1.flow_trimmed_quantity AS first_run_flow_trimmed_quantity,
    recommendation_2.flow_trimmed_quantity AS second_run_flow_trimmed_quantity,
    CASE
      WHEN external_recommendation_id = recommendation_1.recommendation_id THEN recommendation_1.flow_trimmed_quantity
      WHEN external_recommendation_id = recommendation_2.recommendation_id THEN recommendation_2.flow_trimmed_quantity
      WHEN recommendation_1.quantity = requested_qty THEN recommendation_1.flow_trimmed_quantity
      WHEN recommendation_2.quantity = requested_qty THEN recommendation_2.flow_trimmed_quantity
      ELSE recommendation_1.flow_trimmed_quantity
    END AS selected_flow_trimmed_quantity,

    MAX(DATE(completed_at)) OVER (PARTITION BY sku_id, base_st.destination_warehouse_id) AS last_completed_date
  FROM base_st
  LEFT JOIN base_recommendation_st recommendation_1
    ON base_st.sku_id = recommendation_1.sku
    AND base_st.destination_warehouse_id = recommendation_1.target_id
    AND DATE(base_st.created_at) = recommendation_1.order_date
    AND recommendation_1.recommendation_type = "1st Run"
  LEFT JOIN base_recommendation_st recommendation_2
    ON base_st.sku_id = recommendation_2.sku
    AND base_st.destination_warehouse_id = recommendation_2.target_id
    AND DATE(base_st.created_at) = recommendation_2.order_date
    AND recommendation_2.recommendation_type = "2nd Run"
  LEFT JOIN base_st_matching
    ON base_st.transfer_id = base_st_matching.transfer_reference
  WHERE transfer_status = "COMPLETED"
  AND fecha_run >= DATE(completed_at)
),

last_st_completed AS(
  SELECT
    last_st_completed_last_day.sku_id,
    destination_warehouse_id AS warehouse_id,
    ARRAY_AGG(DATE(created_at) ORDER BY requested_qty - received_qty DESC LIMIT 1)[OFFSET(0)] AS last_st_completed_created_date,
    ARRAY_AGG(DATE(expected_delivery_at) ORDER BY (requested_qty - received_qty) DESC LIMIT 1)[OFFSET(0)] AS last_st_completed_expected_delivery_date,
    last_completed_date AS last_st_completed_completed_date,
    ARRAY_AGG(transfer_id ORDER BY (requested_qty - received_qty) DESC LIMIT 1)[OFFSET(0)] AS last_st_completed_transfer_id,
    SUM(first_run_quantity) AS last_st_completed_first_recommendation_qty,
    SUM(second_run_quantity) AS last_st_completed_second_recommendation_qty,
    SUM(quantity_selected) AS last_st_completed_selected_recommendation_qty,
    SUM(first_run_untrimmed_quantity) AS last_st_completed_first_untrimmed_qty,
    SUM(second_run_untrimmed_quantity) AS last_st_completed_second_untrimmed_qty,
    SUM(selected_untrimmed_quantity) AS last_st_completed_selected_untrimmed_qty,
    SUM(first_run_storage_trimmed_quantity) AS last_st_completed_first_storage_trimmed_qty,
    SUM(second_run_storage_trimmed_quantity) AS last_st_completed_second_storage_trimmed_qty,
    SUM(selected_storage_trimmed_quantity) AS last_st_completed_selected_storage_trimmed_qty,
    SUM(first_run_flow_trimmed_quantity) AS last_st_completed_first_flow_trimmed_qty,
    SUM(second_run_flow_trimmed_quantity) AS last_st_completed_second_flow_trimmed_qty,
    SUM(selected_flow_trimmed_quantity) AS last_st_completed_selected_flow_trimmed_qty,
    SUM(requested_qty) AS last_st_completed_requested_qty,
    SUM(picked_qty) AS last_st_completed_picked_qty,
    SUM(received_qty) AS last_st_completed_received_qty,
    SUM(COALESCE(last_st_completed_missing_reception_qty,0)) AS last_st_completed_missing_reception_qty,
    COALESCE(SAFE_DIVIDE(SUM(picked_qty), SUM(requested_qty)),0) AS last_st_completed_preparation_rate,
    COALESCE(SAFE_DIVIDE(SUM(received_qty) - SUM(COALESCE(last_st_completed_missing_reception_qty,0)),SUM(picked_qty)),0) AS last_st_completed_reception_rate,
    COALESCE(SAFE_DIVIDE(SUM(received_qty) - SUM(COALESCE(last_st_completed_missing_reception_qty,0)),SUM(requested_qty)),0) AS last_st_completed_fill_rate,
    IF(SAFE_DIVIDE(SUM(picked_qty), SUM(requested_qty)) < 0.95,1,0) AS last_st_completed_preparation_rate_flag,
    IF(SAFE_DIVIDE(SUM(received_qty) - SUM(COALESCE(last_st_completed_missing_reception_qty,0)),SUM(picked_qty)) < 0.95,1,0) AS last_st_completed_reception_rate_flag,
    IF(SAFE_DIVIDE(SUM(received_qty) - SUM(COALESCE(last_st_completed_missing_reception_qty,0)),SUM(requested_qty)) < 0.95,1,0) AS last_st_completed_fill_rate_flag
  FROM last_st_completed_last_day
  LEFT JOIN missing_reception
    ON last_st_completed_last_day.sku_id = missing_reception.sku_id
    AND last_st_completed_last_day.destination_warehouse_id = missing_reception.warehouse_id
    AND last_st_completed_last_day.transfer_id = missing_reception.reference_id
  WHERE DATE(completed_at) = last_completed_date
  GROUP BY sku_id, warehouse_id, last_completed_date
),

no_st AS(
  SELECT
    reple.sku,
    reple.warehouse_id,
    MAX(base_recommendation_st.order_date) AS recommendation_date,
    COUNT(DISTINCT CASE WHEN DATE(created_at) BETWEEN DATE_SUB(fecha_run, INTERVAL 2 * exp_time_store DAY) AND fecha_run THEN transfer_id END) AS st_generated_qty,
    COUNT(DISTINCT CASE WHEN order_date BETWEEN DATE_SUB(fecha_run, INTERVAL 2 * exp_time_store DAY) AND fecha_run THEN recommendation_id END) AS st_recommendation_qty
  FROM reple
  LEFT JOIN base_st sts
    ON reple.sku = sts.sku_id 
    AND reple.warehouse_id = sts.destination_warehouse_id
  LEFT JOIN base_recommendation_st
    ON reple.sku = base_recommendation_st.sku
    AND reple.warehouse_id = base_recommendation_st.target_id
  GROUP BY 1,2
),

early_st_day_before AS(
  SELECT
    sku_id,
    destination_warehouse_id AS warehouse_id,
    1 AS st_early_flag
  FROM base_st
  WHERE DATE(expected_delivery_at) > DATE(completed_at)
  AND transfer_status NOT IN ('CANCELED','CANCELLATION')
  AND DATE(expected_delivery_at) = fecha_run
),

early_st_day_actual AS(
  SELECT
    sku_id,
    destination_warehouse_id AS warehouse_id,
    1 AS st_early_flag
  FROM `peya-datamarts-pro.dm_dmarts.store_transfers`
  WHERE created_at_date > fecha_limite_ST
  AND DATE(expected_delivery_at) > DATE(completed_at)
  AND transfer_status NOT IN ('CANCELED','CANCELLATION')
  AND DATE(expected_delivery_at) = fecha_run + 1
),

issues_st AS(
  SELECT DISTINCT
    sku,
    source_warehouse_id,
    source_warehouse,
    destination_warehouse_id
  FROM base_st
  LEFT JOIN on_time_st
    ON base_st.transfer_id = on_time_st.top_delay_st_transfer_id
  LEFT JOIN last_st_completed
    ON base_st.transfer_id = last_st_completed.last_st_completed_transfer_id
  INNER JOIN (
    SELECT DISTINCT
      dc_warehouse_name
    FROM reple) AS r
    ON r.dc_warehouse_name = base_st.source_warehouse
  WHERE (top_delay_st_transfer_id IS NOT NULL OR last_st_completed_reception_rate_flag = 1 OR last_st_completed_fill_rate_flag = 1)
),


## Forecast ##

fcst_store AS(
  SELECT DISTINCT 
    base_forecast.sku,
    base_forecast.warehouse_id, 
    ROUND(SUM(predicted_qty_corrected),0) AS forecast_qty_store,
    ROUND(SUM(CASE WHEN promo_day IS TRUE THEN predicted_qty_corrected ELSE 0 END),0) AS forecast_qty_promo_store,
    ROUND(SUM(predicted_qty_corrected * availability_horario),0) AS unbroken_forecast_qty_store,
    COUNT(DISTINCT forecast_date) AS forecast_days_store,
    ROUND(SUM(CASE WHEN promo_day IS TRUE THEN predicted_qty_corrected * availability_horario ELSE 0 END),0) AS unbroken_forecast_qty_promo_store,
    COUNT(DISTINCT CASE WHEN promo_day IS TRUE THEN forecast_date END) AS forecast_promo_days_store
  FROM base_forecast
  LEFT JOIN reple
    ON reple.sku = base_forecast.sku
    AND reple.warehouse_id = base_forecast.warehouse_id
  LEFT JOIN base_availability_daily
    ON base_availability_daily.sku = base_forecast.sku
    AND base_availability_daily.warehouse_id = base_forecast.warehouse_id
    AND base_availability_daily.period_day = base_forecast.forecast_date
  WHERE forecast_date BETWEEN fecha_run - exp_time_store AND fecha_run
  AND period_day BETWEEN fecha_run - exp_time_store AND fecha_run
  GROUP BY 1,2
),

fcst_store_days AS(
  SELECT
    inv.sku,
    warehouse_id,
    COUNT(DISTINCT forecast_date) AS forecast_days_store,
    COUNT(DISTINCT CASE WHEN promo_day IS TRUE THEN forecast_date END) AS forecast_promo_days_store
  FROM base_forecast
  LEFT JOIN inventario_cd_day_less_available_stock inv
    ON inv.sku = base_forecast.sku
    AND inv.country_code = base_forecast.country_code
  WHERE forecast_date BETWEEN date_day_less_stock_available_cd - exp_time_cd AND date_day_less_stock_available_cd
  GROUP BY 1,2
),

fcst_cd AS(
  SELECT DISTINCT 
    inv.sku,
    inv.dc_warehouse_id, 
    ROUND(SUM(predicted_qty_corrected),0) AS forecast_qty_dc,
    ROUND(SUM(CASE WHEN promo_day IS TRUE THEN predicted_qty_corrected ELSE 0 END),0) AS forecast_qty_promo_dc,
    ROUND(SUM(predicted_qty_corrected) / COUNT(DISTINCT forecast_date),0) AS avg_forecast_qty_dc,
    ROUND(SUM(predicted_qty_corrected * availability_horario),0) AS unbroken_forecast_qty_dc,
    ROUND(SUM(CASE WHEN promo_day IS TRUE THEN predicted_qty_corrected * availability_horario ELSE 0 END),0) AS unbroken_forecast_qty_promo_dc,
    ROUND(AVG(fs.forecast_days_store),2) AS avg_forecast_days_dc,
    ROUND(AVG(fs.forecast_promo_days_store),2) AS avg_forecast_promo_days_dc
  FROM base_forecast
  LEFT JOIN inventario_cd_day_less_available_stock inv
    ON inv.sku = base_forecast.sku
    AND inv.country_code = base_forecast.country_code
  LEFT JOIN base_availability_daily
    ON base_availability_daily.sku = base_forecast.sku
    AND base_availability_daily.warehouse_id = base_forecast.warehouse_id
    AND base_availability_daily.period_day = base_forecast.forecast_date
  LEFT JOIN fcst_store_days fs
    ON fs.sku = base_forecast.sku
    AND fs.warehouse_id = base_forecast.warehouse_id
  WHERE forecast_date BETWEEN date_day_less_stock_available_cd - exp_time_cd AND date_day_less_stock_available_cd
  AND period_day BETWEEN date_day_less_stock_available_cd - exp_time_cd AND date_day_less_stock_available_cd
  GROUP BY 1,2
),


## Campaigns ##

camp_commercial_store AS( 
  SELECT DISTINCT
    reple.sku,
    reple.warehouse_id,
    fecha_run - exp_time_store - 1 AS anticipation_needed_date_store,
    SUM(CASE WHEN DATE(create_date) <= DATE(fecha_run) - exp_time_store - 1 THEN 1 ELSE 0 END) AS expected_commercial_campaign_qty,
    SUM(CASE WHEN DATE(create_date) > DATE(fecha_run) - exp_time_store - 1 THEN 1 ELSE 0 END) AS unexpected_commercial_campaign_qty,
    (ARRAY_AGG(IF(DATE(create_date) > DATE(fecha_run) - exp_time_store - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].campaign_id AS top_unexpected_commercial_campaign_id,
    (ARRAY_AGG(IF(DATE(create_date) > DATE(fecha_run) - exp_time_store - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].create_date AS top_unexpected_commercial_campaign_create_date,
    DATE((ARRAY_AGG(IF(DATE(create_date) > DATE(fecha_run) - exp_time_store - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].start_timestamp) AS top_unexpected_commercial_campaign_start_date,
    DATE((ARRAY_AGG(IF(DATE(create_date) > DATE(fecha_run) - exp_time_store - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].expire_timestamp) AS top_unexpected_commercial_campaign_expire_date,
  FROM reple
  LEFT JOIN base_camp camp
    ON reple.sku = camp.sku
    AND reple.warehouse_id = camp.warehouse_id
  WHERE DATE(expire_timestamp) > fecha_run - exp_time_store
  AND platform_purpose NOT IN ('Expiring Soon', 'Delisting','Overstock')
  GROUP BY 1,2,3
),

camp_operative_store AS(
  SELECT DISTINCT
    reple.sku,
    reple.warehouse_id,
    fecha_run - exp_time_store - 1 AS anticipation_needed_date_store,
    SUM(CASE WHEN DATE(create_date) <= DATE(fecha_run) - exp_time_store - 1 THEN 1 ELSE 0 END) AS expected_operative_campaign_qty,
    SUM(CASE WHEN DATE(create_date) > DATE(fecha_run) - exp_time_store - 1 THEN 1 ELSE 0 END) AS unexpected_operative_campaign_qty,
    (ARRAY_AGG(IF(DATE(create_date) > DATE(fecha_run) - exp_time_store - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].campaign_id AS top_unexpected_operative_campaign_id,
    (ARRAY_AGG(IF(DATE(create_date) > DATE(fecha_run) - exp_time_store - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].create_date AS top_unexpected_operative_campaign_create_date,
    DATE((ARRAY_AGG(IF(DATE(create_date) > DATE(fecha_run) - exp_time_store - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].start_timestamp) AS top_unexpected_operative_campaign_start_date,
    DATE((ARRAY_AGG(IF(DATE(create_date) > DATE(fecha_run) - exp_time_store - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].expire_timestamp) AS top_unexpected_operative_campaign_expire_date,
  FROM reple
  LEFT JOIN base_camp camp
    ON reple.sku = camp.sku
    AND reple.warehouse_id = camp.warehouse_id
  WHERE DATE(expire_timestamp) > fecha_run - exp_time_store
  AND platform_purpose IN ('Expiring Soon', 'Delisting','Overstock')
  GROUP BY 1,2,3
),

camp_commercial_cd AS(
  SELECT
    camp.sku,
    camp.warehouse_id,
    ANY_VALUE(inventario_cd_day_less_available_stock.dc_warehouse_id) AS dc_warehouse_id,
    ANY_VALUE(date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1) AS anticipation_needed_date_cd,
    SUM(CASE WHEN DATE(create_date) <= date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1 THEN 1 ELSE 0 END) AS expected_commercial_campaign_qty,
    SUM(CASE WHEN DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1 THEN 1 ELSE 0 END) AS unexpected_commercial_campaign_qty,
    (ARRAY_AGG(IF(DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].campaign_id AS top_unexpected_commercial_campaign_id,
    (ARRAY_AGG(IF(DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp,  percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].create_date AS top_unexpected_commercial_campaign_create_date,
    DATE((ARRAY_AGG(IF(DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1,STRUCT(campaign_id, create_date, start_timestamp,expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].start_timestamp) AS top_unexpected_commercial_campaign_start_date,
    DATE((ARRAY_AGG(IF(DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].expire_timestamp) AS top_unexpected_commercial_campaign_expire_date,
  FROM inventario_cd_day_less_available_stock
  LEFT JOIN base_camp camp
    ON inventario_cd_day_less_available_stock.sku = camp.sku
    AND inventario_cd_day_less_available_stock.country_code = camp.country_code
  WHERE DATE(expire_timestamp) > date_day_less_stock_available_cd - exp_time_cd
  AND platform_purpose NOT IN ('Expiring Soon', 'Delisting','Overstock')
  GROUP BY 1,2
),

camp_operative_cd AS(
  SELECT
    camp.sku,
    camp.warehouse_id,
    ANY_VALUE(inventario_cd_day_less_available_stock.dc_warehouse_id) AS dc_warehouse_id,
    ANY_VALUE(date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1) AS anticipation_needed_date_cd,
    SUM(CASE WHEN DATE(create_date) <= date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1 THEN 1 ELSE 0 END) AS expected_operative_campaign_qty,
    SUM(CASE WHEN DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1 THEN 1 ELSE 0 END) AS unexpected_operative_campaign_qty,
    (ARRAY_AGG(IF(DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp,  percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].campaign_id AS top_unexpected_operative_campaign_id,
    (ARRAY_AGG(IF(DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp,  percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].create_date AS top_unexpected_operative_campaign_create_date,
    DATE((ARRAY_AGG(IF(DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].start_timestamp) AS top_unexpected_operative_campaign_start_date,
    DATE((ARRAY_AGG(IF(DATE(create_date) > date_day_less_stock_available_cd - exp_time_store - exp_time_cd - 1,STRUCT(campaign_id, create_date, start_timestamp, expire_timestamp, percentage_discount),NULL) IGNORE NULLS ORDER BY percentage_discount DESC, create_date DESC LIMIT 1))[SAFE_OFFSET(0)].expire_timestamp) AS top_unexpected_operative_campaign_expire_date,
  FROM inventario_cd_day_less_available_stock
  LEFT JOIN base_camp camp
    ON inventario_cd_day_less_available_stock.sku = camp.sku
    AND inventario_cd_day_less_available_stock.country_code = camp.country_code
  WHERE DATE(expire_timestamp) > date_day_less_stock_available_cd - exp_time_cd
  AND platform_purpose IN ('Expiring Soon', 'Delisting','Overstock')
  GROUP BY 1,2
),


## Sales ##

sales_store AS(
  SELECT 
    base_sales.sku_id, 
    base_sales.warehouse_id,
    ROUND(SUM(delivered_quantity),0) AS sales_total_store,
    ROUND(SUM(CASE WHEN promo_day IS TRUE THEN delivered_quantity ELSE 0 END),0) AS sales_promo_store,
  FROM base_sales
  LEFT JOIN reple
    ON reple.sku = base_sales.sku_id
    AND reple.warehouse_id = base_sales.warehouse_id
  LEFT JOIN base_forecast
    ON base_forecast.sku = base_sales.sku_id
    AND base_forecast.warehouse_id = base_sales.warehouse_id
    AND base_forecast.forecast_date = base_sales.order_date
  WHERE order_date BETWEEN fecha_run - exp_time_store AND fecha_run
  GROUP BY 1,2
),

sales_cd AS(
  SELECT DISTINCT
    base_sales.sku_id,
    inventario_cd_day_less_available_stock.dc_warehouse_id,
    ROUND(SUM(delivered_quantity),0) AS sales_total_dc,
    ROUND(SUM(CASE WHEN promo_day IS TRUE THEN delivered_quantity ELSE 0 END),0) AS sales_promo_dc,
  FROM base_sales
  LEFT JOIN inventario_cd_day_less_available_stock
    ON inventario_cd_day_less_available_stock.sku = base_sales.sku_id
    AND inventario_cd_day_less_available_stock.country_code = base_sales.country_code
  LEFT JOIN base_forecast
    ON base_forecast.sku = base_sales.sku_id
    AND base_forecast.warehouse_id = base_sales.warehouse_id
    AND base_forecast.forecast_date = base_sales.order_date
  WHERE order_date BETWEEN date_day_less_stock_available_cd - exp_time_cd AND date_day_less_stock_available_cd
  GROUP BY 1,2
),


## Inventory Adjustments ##

ajustes_store AS(
  SELECT
    sku_id,
    warehouse_id,
    ROUND(SUM(CASE WHEN adjustment_reason = "Store Expired" THEN -quantity ELSE 0 END), 0) AS expired_qty_store,
    ROUND(SUM(CASE WHEN adjustment_reason != "Store Expired" THEN -quantity ELSE 0 END), 0) AS other_adjustment_qty_store,
    ARRAY_AGG(adjustment_reason ORDER BY quantity DESC LIMIT 1)[SAFE_OFFSET(0)] AS reason_top_adjustment_store
  FROM(
    SELECT DISTINCT
      base_ajustes.sku_id,
      base_ajustes.warehouse_id,
      adjustment_reason,
      movement_id,
      quantity
    FROM base_ajustes
    LEFT JOIN reple
      ON reple.sku = base_ajustes.sku_id 
      AND reple.warehouse_id = base_ajustes.warehouse_id
    WHERE transaction_date BETWEEN fecha_run - exp_time_store AND fecha_run 
  )
  GROUP BY 1,2
),

ajustes_cd AS(
  SELECT
    sku_id,
    dc_warehouse_id,
    ROUND(SUM(CASE WHEN adjustment_reason = "Store Expired" THEN -quantity ELSE 0 END), 0) AS expired_qty_dc,
    ROUND(SUM(CASE WHEN adjustment_reason != "Store Expired" THEN -quantity ELSE 0 END), 0) AS other_adjustment_qty_dc,
    ARRAY_AGG(adjustment_reason ORDER BY quantity DESC LIMIT 1)[SAFE_OFFSET(0)] AS reason_top_adjustment_dc
  FROM(
    SELECT DISTINCT
      base_ajustes.sku_id,
      dc_warehouse_id,
      adjustment_reason,
      movement_id,
      quantity
    FROM base_ajustes
    LEFT JOIN reple
      ON reple.sku = base_ajustes.sku_id 
      AND reple.dc_warehouse_id = base_ajustes.warehouse_id
    WHERE transaction_date BETWEEN fecha_run - exp_time_cd AND fecha_run 
  )
  GROUP BY 1,2
),


## Capacity Constraint ##

capacity_exo AS(
  SELECT *
  FROM (
    SELECT
      exo.planning_date AS capacity_constraint_planning_date,
      exo.sku,
      exo.warehouse_id,
      capacity_type AS capacity_constraint_type,
      recommended_qty > ordered_qty AS exo_capacity_flag,
      recommended_qty AS capacity_constraint_recommended_qty,
      GREATEST(recommended_qty - ordered_qty,0) AS capacity_constraint_reduced_qty,
      ordered_qty AS capacity_constraint_ordered_qty,
      ROW_NUMBER() OVER (PARTITION BY exo.sku, exo.warehouse_id ORDER BY exo.outbound_date DESC) AS rn
    FROM base_capacity_constraint_exo exo
    LEFT JOIN(
      SELECT *
      FROM(
        SELECT
          reple.*,
          ROW_NUMBER() OVER (PARTITION BY sku, warehouse_id ORDER BY date DESC) AS rn
        FROM reple
      )
      WHERE rn = 1
    ) reple
      ON exo.sku = reple.sku
      AND exo.warehouse_id = reple.warehouse_id
    WHERE recommended_qty IS NOT NULL
    AND exo.outbound_date BETWEEN fecha_run - exp_time_store AND fecha_run - lead_time_store
  )
  WHERE rn = 1
),

capacity_manual_input AS(
  SELECT *
  FROM(
    SELECT
      surfrigo.date AS capacity_constraint_planning_date,
      surfrigo.sku,
      surfrigo.warehouse_id,
      capacity_constraint_type,
      CASE WHEN recommended_qty > 0 THEN TRUE ELSE FALSE END AS manual_input_capacity_flag,
      CAST(ROUND(recommended_qty, 0) AS INT64) AS capacity_constraint_recommended_qty,
      CAST(ROUND(recommended_qty - ordered_qty, 0) AS INT64) AS capacity_constraint_reduced_qty,
      CAST(ROUND(ordered_qty, 0) AS INT64) AS capacity_constraint_ordered_qty,
      ROW_NUMBER() OVER(PARTITION BY surfrigo.sku, surfrigo.warehouse_id ORDER BY surfrigo.date ASC) AS rn
    FROM `peya-delivery-and-support.automated_tables_reports.capacity_constraint_surfrigo` surfrigo
    LEFT JOIN reple
      ON surfrigo.sku = reple.sku
      AND surfrigo.warehouse_id = reple.warehouse_id
    WHERE recommended_qty IS NOT NULL
    AND capacity_constraint_type = "Outbound DC capacity"
    AND surfrigo.date BETWEEN fecha_run - exp_time_store AND fecha_run - lead_time_store
  )
  WHERE rn = 1

  UNION ALL

  SELECT *
  FROM(
    SELECT
      chile.date AS capacity_constraint_planning_date,
      chile.sku,
      chile.warehouse_id,
      capacity_constraint_type,
      CASE WHEN recommended_qty > 0 THEN TRUE ELSE FALSE END AS manual_input_capacity_flag,
      CAST(ROUND(recommended_qty, 0) AS INT64) AS capacity_constraint_recommended_qty,
      CAST(ROUND(recommended_qty - ordered_qty, 0) AS INT64) AS capacity_constraint_reduced_qty,
      CAST(ROUND(ordered_qty, 0) AS INT64) AS capacity_constraint_ordered_qty,
      ROW_NUMBER() OVER(PARTITION BY chile.sku, chile.warehouse_id ORDER BY chile.date ASC) AS rn
    FROM `peya-delivery-and-support.automated_tables_reports.capacity_constraint_chile` chile
    LEFT JOIN reple
      ON chile.sku = reple.sku
      AND chile.warehouse_id = reple.warehouse_id
    WHERE recommended_qty IS NOT NULL
    AND capacity_constraint_type = "Outbound DC capacity"
    AND chile.date BETWEEN fecha_run - exp_time_store AND fecha_run - lead_time_store
  )
  WHERE rn = 1
),


## Others ##

quoted AS(
  SELECT
    ql.country_code,
    ql.sku,
  FROM `peya-delivery-and-support.automated_tables_reports.quoted_limit_loss_tree` ql
  LEFT JOIN reple
    ON ql.sku = reple.sku
    AND ql.country_code = reple.country_code
  WHERE ql.sku IS NOT NULL
  AND fecha_run - exp_time_store BETWEEN start_date AND end_date
),

item_roles AS(
  SELECT
   sku,
   LOWER(SPLIT(global_entity_id, '_')[OFFSET(1)]) AS country_code,
   item_role
  FROM `peya-data-origins-pro.cl_dmarts.pricing_combined_item_roles`
),

stock_in_cd AS(
  SELECT
    inventario_cd_day_less_available_stock_wh_level.sku,
    inventario_cd_day_less_available_stock_wh_level.warehouse_id,
    inventario_cd_day_less_available_stock_wh_level.dc_warehouse_id,
    CASE
      WHEN COALESCE(available_stock_cd_day_less_stock_available_cd,0) > COALESCE(avg_forecast_qty_dc,0) * exposure_time_weighted_avg THEN TRUE
      WHEN COALESCE(available_stock_cd_day_less_stock_available_cd,0) <= COALESCE(avg_forecast_qty_dc,0) * exposure_time_weighted_avg THEN FALSE
      ELSE NULL
    END AS stock_cd_day_less_stock_available_cd_flag,
  FROM inventario_cd_day_less_available_stock_wh_level
  LEFT JOIN fcst_cd
    ON inventario_cd_day_less_available_stock_wh_level.sku = fcst_cd.sku
    AND inventario_cd_day_less_available_stock_wh_level.dc_warehouse_id = fcst_cd.dc_warehouse_id
),


## Algoritmo de Clasificación ##

tabla_logicas AS(
  SELECT DISTINCT
    
    ##General Information##
    reple.date,
    reple.country_code,
    reple.sku,
    product_name,
    reple.warehouse_id,
    warehouse_name,
    
    reple.dc_warehouse_id,
    dc_warehouse_name,
    
    CASE
      WHEN issues_st.sku IS NOT NULL THEN issues_st.source_warehouse_id
      ELSE reple.dc_warehouse_id
    END AS issues_dc_warehouse_id,
    
    CASE
      WHEN issues_st.sku IS NOT NULL THEN issues_st.source_warehouse
      ELSE reple.dc_warehouse_name
    END AS issues_dc_warehouse_name,

    reple.distribution_channel,
    warehouse_region,
    reple.supplier_id,
    reple.supplier_name,
    
    CASE  
      WHEN level_one IN ("Home / Pet","Personal Care / Baby / Health","Smoking / Tobacco") THEN "Non-Food Grocery"
      WHEN level_one IN ("Beverages","Snacks") THEN "Impulse"
      WHEN level_one IN ("Packaged Foods","Frozen") THEN "Packaged Food"
      WHEN level_one IN ("Bread / Bakery","Dairy / Chilled / Eggs") THEN "Fresh"
      WHEN level_one IN ("Meat / Seafood","Produce","Ready To Consume") THEN "Ultra Fresh"
      ELSE level_one
    END AS level_zero,
    
    level_one,
    level_two,
    level_three,
    basket_UF,
    equivalent,
    storage_type,
    is_weightable,
    item_role,
    sku_abc,
    picking_type,
    planner_detected,
    status_final,
    status_final_catalog,
    reple.exp_time_store,
    reple.exp_time_cd,
    filter_looker,
    availability_horario,
    sales_forecast,
    lost_sales,
    
    ##Inventory##
    stock_end_of_day,
    available_stock_end_of_day,
    sales_buffer,
    availability_start_day,
    reserved_stock_end_of_day_before,
    availability_end_day,
    reserved_stock_end_of_day,
    inventario_cd_day_less_available_stock.date_day_less_stock_available_cd,
    stock_cd_day_less_stock_available_cd_flag,
    stock_cd_day_less_stock_available_cd,
    reserved_stock_cd_day_less_stock_available_cd,
    blocked_stock_cd_day_less_stock_available_cd,
    available_stock_cd_day_less_stock_available_cd,

    ##Purchase Orders##
    CASE WHEN reple.distribution_channel = "Direct" THEN no_po_direct.po_generated_qty ELSE no_po_cd.po_generated_qty END AS po_generated_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN no_po_direct.po_recommendation_qty ELSE no_po_cd.po_recommendation_qty END AS po_recommendation_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_supplier_direct.last_po_po_number ELSE last_po_supplier_cd.last_po_po_number END AS last_po_supplier_po_number,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_supplier_direct.last_po_creation_date ELSE last_po_supplier_cd.last_po_creation_date END AS last_po_supplier_creation_date,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_supplier_direct.last_po_cancel_flag ELSE last_po_supplier_cd.last_po_cancel_flag END AS last_po_supplier_cancel_flag,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_supplier_direct.last_po_cancel_reason ELSE last_po_supplier_cd.last_po_cancel_reason END AS last_po_supplier_cancel_reason,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_sku_warehouse_direct.last_po_po_number ELSE last_po_sku_warehouse_cd.last_po_po_number END AS last_po_sku_warehouse_po_number,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_sku_warehouse_direct.last_po_creation_date ELSE last_po_sku_warehouse_cd.last_po_creation_date END AS last_po_sku_warehouse_po_creation_date,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_sku_warehouse_direct.last_po_cancel_flag ELSE last_po_sku_warehouse_cd.last_po_cancel_flag END AS last_po_sku_warehouse_cancel_flag,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_sku_warehouse_direct.last_po_cancel_reason ELSE last_po_sku_warehouse_cd.last_po_cancel_reason END AS last_po_sku_warehouse_cancel_reason,
    CASE WHEN reple.distribution_channel = "Direct" THEN on_time_po_direct.top_delay_po_number ELSE on_time_po_cd.top_delay_po_number END AS top_delay_po_number,
    CASE WHEN reple.distribution_channel = "Direct" THEN on_time_po_direct.top_delay_po_creation_date ELSE on_time_po_cd.top_delay_po_creation_date END AS top_delay_po_creation_date,
    CASE WHEN reple.distribution_channel = "Direct" THEN on_time_po_direct.top_delay_po_promised_date ELSE on_time_po_cd.top_delay_po_promised_date END AS top_delay_po_promised_date,
    CASE WHEN reple.distribution_channel = "Direct" THEN on_time_po_direct.top_delay_po_delayed_days ELSE on_time_po_cd.top_delay_po_delayed_days END AS top_delay_po_delayed_days,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_completed_direct.last_po_completed_po_number ELSE last_po_completed_cd.last_po_completed_po_number END AS last_po_completed_po_number,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_completed_direct.last_po_completed_creation_date ELSE last_po_completed_cd.last_po_completed_creation_date END AS last_po_completed_creation_date,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_completed_direct.last_po_completed_promised_date ELSE last_po_completed_cd.last_po_completed_promised_date END AS last_po_completed_promised_date,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_completed_direct.last_po_completed_receiving_date ELSE last_po_completed_cd.last_po_completed_receiving_date END AS last_po_completed_receiving_date,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_first_recommendation_qty, po_first_run_quantity) ELSE last_po_completed_cd.last_po_completed_first_recommendation_qty END AS last_po_completed_first_recommendation_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_second_recommendation_qty, po_second_run_quantity) ELSE last_po_completed_cd.last_po_completed_second_recommendation_qty END AS last_po_completed_second_recommendation_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_selected_recommendation_qty, po_first_run_quantity) ELSE last_po_completed_cd.last_po_completed_selected_recommendation_qty END AS last_po_completed_selected_recommendation_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_first_untrimmed_qty, po_first_run_untrimmed_quantity) ELSE 0 END AS last_po_completed_first_untrimmed_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_second_untrimmed_qty, po_second_run_untrimmed_quantity) ELSE 0 END AS last_po_completed_second_untrimmed_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_selected_untrimmed_qty, po_first_run_untrimmed_quantity) ELSE 0 END AS last_po_completed_selected_untrimmed_qty,

    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_first_storage_trimmed_qty, po_first_run_storage_trimmed_quantity) ELSE 0 END AS last_po_completed_first_storage_trimmed_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_second_storage_trimmed_qty, po_second_run_storage_trimmed_quantity) ELSE 0 END AS last_po_completed_second_storage_trimmed_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_selected_storage_trimmed_qty, po_first_run_storage_trimmed_quantity) ELSE 0 END AS last_po_completed_selected_storage_trimmed_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_first_flow_trimmed_qty, po_first_run_flow_trimmed_quantity) ELSE 0 END AS last_po_completed_first_flow_trimmed_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_second_flow_trimmed_qty, po_second_run_flow_trimmed_quantity) ELSE 0 END AS last_po_completed_second_flow_trimmed_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN COALESCE(last_po_completed_direct.last_po_completed_selected_flow_trimmed_qty, po_first_run_flow_trimmed_quantity) ELSE 0 END AS last_po_completed_selected_flow_trimmed_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_completed_direct.last_po_completed_ordered_qty ELSE last_po_completed_cd.last_po_completed_ordered_qty END AS last_po_completed_ordered_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_completed_direct.last_po_completed_received_qty ELSE last_po_completed_cd.last_po_completed_received_qty END AS last_po_completed_received_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN last_po_completed_direct.last_po_fill_rate ELSE last_po_completed_cd.last_po_fill_rate END AS last_po_completed_fill_rate,
    CASE WHEN reple.distribution_channel = "Direct" THEN fillrate_0_30_days_direct.last_30_days_ordered_qty ELSE fillrate_0_30_days_cd.last_30_days_ordered_qty END AS last_30_days_ordered_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN fillrate_0_30_days_direct.last_30_days_received_qty ELSE fillrate_0_30_days_cd.last_30_days_received_qty END AS last_30_days_received_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN fillrate_0_60_days_direct.last_60_days_ordered_qty ELSE fillrate_0_60_days_cd.last_60_days_ordered_qty END AS last_60_days_ordered_qty,
    CASE WHEN reple.distribution_channel = "Direct" THEN fillrate_0_60_days_direct.last_60_days_received_qty ELSE fillrate_0_60_days_cd.last_60_days_received_qty END AS last_60_days_received_qty,
    
    ##Store Transfers##
    st_generated_qty,
    st_recommendation_qty,
    top_delay_st_transfer_id,
    top_delay_st_transfer_status,
    top_delay_st_created_date,
    top_delay_st_expected_delivery_date,
    top_delay_st_delayed_days,
    last_st_completed_transfer_id,
    last_st_completed_created_date,
    last_st_completed_expected_delivery_date,
    last_st_completed_completed_date,
    COALESCE(last_st_completed_first_recommendation_qty, st_first_run_quantity) AS last_st_completed_first_recommendation_qty,
    COALESCE(last_st_completed_second_recommendation_qty, st_second_run_quantity) AS last_st_completed_second_recommendation_qty,
    COALESCE(last_st_completed_selected_recommendation_qty, st_first_run_quantity) AS last_st_completed_selected_recommendation_qty,
    COALESCE(last_st_completed_first_untrimmed_qty, st_first_run_untrimmed_quantity) AS last_st_completed_first_untrimmed_qty,
    COALESCE(last_st_completed_second_untrimmed_qty, st_second_run_untrimmed_quantity) AS last_st_completed_second_untrimmed_qty,
    COALESCE(last_st_completed_selected_untrimmed_qty, st_first_run_untrimmed_quantity) AS last_st_completed_selected_untrimmed_qty,
    COALESCE(last_st_completed_first_storage_trimmed_qty, st_first_run_storage_trimmed_quantity) AS last_st_completed_first_storage_trimmed_qty,
    COALESCE(last_st_completed_second_storage_trimmed_qty, st_second_run_storage_trimmed_quantity) AS last_st_completed_second_storage_trimmed_qty,
    COALESCE(last_st_completed_selected_storage_trimmed_qty, st_first_run_storage_trimmed_quantity) AS last_st_completed_selected_storage_trimmed_qty,
    COALESCE(last_st_completed_first_flow_trimmed_qty, st_first_run_flow_trimmed_quantity) AS last_st_completed_first_flow_trimmed_qty,
    COALESCE(last_st_completed_second_flow_trimmed_qty, st_second_run_flow_trimmed_quantity) AS last_st_completed_second_flow_trimmed_qty,
    COALESCE(last_st_completed_selected_flow_trimmed_qty, st_first_run_flow_trimmed_quantity) AS last_st_completed_selected_flow_trimmed_qty,
    last_st_completed_requested_qty,
    last_st_completed_picked_qty,
    last_st_completed_received_qty,
    last_st_completed_missing_reception_qty,
    last_st_completed_preparation_rate,
    last_st_completed_reception_rate,
    last_st_completed_fill_rate,

    ##Forecast##
    forecast_qty_store,
    forecast_qty_promo_store,
    unbroken_forecast_qty_store,
    forecast_days_store,
    unbroken_forecast_qty_promo_store,
    forecast_promo_days_store,
    forecast_qty_dc,
    forecast_qty_promo_dc,
    avg_forecast_qty_dc,
    unbroken_forecast_qty_dc,
    avg_forecast_days_dc,
    unbroken_forecast_qty_promo_dc,
    avg_forecast_promo_days_dc,

    ##Campaigns##
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN COALESCE(camp_commercial_store.anticipation_needed_date_store,camp_operative_store.anticipation_needed_date_store) ELSE COALESCE(camp_commercial_cd.anticipation_needed_date_cd,camp_operative_cd.anticipation_needed_date_cd) END AS anticipation_needed_date,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_commercial_store.expected_commercial_campaign_qty ELSE camp_commercial_cd.expected_commercial_campaign_qty END AS expected_commercial_campaign_qty,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_commercial_store.unexpected_commercial_campaign_qty ELSE camp_commercial_cd.unexpected_commercial_campaign_qty END AS unexpected_commercial_campaign_qty,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_commercial_store.top_unexpected_commercial_campaign_id ELSE camp_commercial_cd.top_unexpected_commercial_campaign_id END AS top_unexpected_commercial_campaign_id,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_commercial_store.top_unexpected_commercial_campaign_create_date ELSE camp_commercial_cd.top_unexpected_commercial_campaign_create_date END AS top_unexpected_commercial_campaign_create_date,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_commercial_store.top_unexpected_commercial_campaign_start_date ELSE camp_commercial_cd.top_unexpected_commercial_campaign_start_date END AS top_unexpected_commercial_campaign_start_date,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_commercial_store.top_unexpected_commercial_campaign_expire_date ELSE camp_commercial_cd.top_unexpected_commercial_campaign_expire_date END AS top_unexpected_commercial_campaign_expire_date,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_operative_store.expected_operative_campaign_qty ELSE camp_operative_cd.expected_operative_campaign_qty END AS expected_operative_campaign_qty,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_operative_store.unexpected_operative_campaign_qty ELSE camp_operative_cd.unexpected_operative_campaign_qty END AS unexpected_operative_campaign_qty,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_operative_store.top_unexpected_operative_campaign_id ELSE camp_operative_cd.top_unexpected_operative_campaign_id END AS top_unexpected_operative_campaign_id,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_operative_store.top_unexpected_operative_campaign_create_date ELSE camp_operative_cd.top_unexpected_operative_campaign_create_date END AS top_unexpected_operative_campaign_create_date,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_operative_store.top_unexpected_operative_campaign_start_date ELSE camp_operative_cd.top_unexpected_operative_campaign_start_date END AS top_unexpected_operative_campaign_start_date,
    CASE WHEN reple.distribution_channel = "Direct" OR (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE) THEN camp_operative_store.top_unexpected_operative_campaign_expire_date ELSE camp_operative_cd.top_unexpected_operative_campaign_expire_date END AS top_unexpected_operative_campaign_expire_date,
    
    ##Sales##
    sales_total_store,
    sales_promo_store,
    sales_total_dc,
    sales_promo_dc,

    ##Inventory Adjustments##
    expired_qty_store,
    other_adjustment_qty_store,
    reason_top_adjustment_store,
    expired_qty_dc,
    other_adjustment_qty_dc,
    reason_top_adjustment_dc,
    
    ##Capacity Constraint##
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.storage_store_capacity_flag,0) = 1 THEN last_po_sku_warehouse_direct.last_po_creation_date
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.inbound_dc_capacity_flag,0) = 1 THEN last_po_sku_warehouse_cd.last_po_creation_date
      WHEN exo_capacity_flag = TRUE THEN capacity_exo.capacity_constraint_planning_date
      WHEN manual_input_capacity_flag = TRUE THEN capacity_manual_input.capacity_constraint_planning_date
      WHEN (COALESCE(st_generated_qty,0) = 0 AND COALESCE(no_st.st_recommendation_qty,0) > 0 AND picking_type IN ("PTR","PU")) THEN no_st.recommendation_date
      WHEN (COALESCE(last_st_completed_requested_qty,0) < 0.95 * COALESCE(last_st_completed_selected_recommendation_qty,0) AND picking_type IN ("PTR","PU")) THEN last_st_completed_created_date
      ELSE NULL
    END AS capacity_constraint_planning_date,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.storage_store_capacity_flag,0) = 1 THEN "Storage store capacity"
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.inbound_dc_capacity_flag,0) = 1 THEN "Inbound DC capacity"
      WHEN exo_capacity_flag = TRUE THEN capacity_exo.capacity_constraint_type
      WHEN manual_input_capacity_flag = TRUE THEN capacity_manual_input.capacity_constraint_type
      WHEN (COALESCE(st_generated_qty,0) = 0 AND COALESCE(no_st.st_recommendation_qty,0) > 0 AND picking_type IN ("PTR","PU")) THEN "Outbound DC capacity"
      WHEN (COALESCE(last_st_completed_requested_qty,0) < 0.95 * COALESCE(last_st_completed_selected_recommendation_qty,0) AND picking_type IN ("PTR","PU")) THEN "Outbound DC capacity"
      ELSE NULL
    END AS capacity_constraint_type,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.storage_store_capacity_flag,0) = 1 THEN "Cancelled PO"
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.inbound_dc_capacity_flag,0) = 1 THEN "Cancelled PO"
      WHEN exo_capacity_flag = TRUE OR manual_input_capacity_flag = TRUE THEN "Planning Reduction"
      WHEN (COALESCE(st_generated_qty,0) = 0 AND COALESCE(no_st.st_recommendation_qty,0) > 0 AND picking_type = "PTR") THEN "Planning Reduction"
      WHEN (COALESCE(last_st_completed_requested_qty,0) < 0.95 * COALESCE(last_st_completed_selected_recommendation_qty,0) AND picking_type = "PTR") THEN "Planning Reduction"
      ELSE NULL
    END AS capacity_constraint_method,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.storage_store_capacity_flag,0) = 1 THEN CAST(last_po_sku_warehouse_direct.ordered_qty AS INT64)
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.inbound_dc_capacity_flag,0) = 1 THEN CAST(last_po_sku_warehouse_cd.ordered_qty AS INT64)
      ELSE COALESCE(capacity_exo.capacity_constraint_recommended_qty,capacity_manual_input.capacity_constraint_recommended_qty,CAST(last_st_completed_selected_recommendation_qty AS INT64))
    END AS capacity_constraint_recommended_qty,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.storage_store_capacity_flag,0) = 1 THEN CAST(last_po_sku_warehouse_direct.ordered_qty AS INT64)
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.inbound_dc_capacity_flag,0) = 1 THEN CAST(last_po_sku_warehouse_cd.ordered_qty AS INT64)
      ELSE COALESCE(capacity_exo.capacity_constraint_reduced_qty,capacity_manual_input.capacity_constraint_reduced_qty,CAST((last_st_completed_selected_recommendation_qty - last_st_completed_requested_qty) AS INT64))
    END AS capacity_constraint_reduced_qty,

    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.storage_store_capacity_flag,0) = 1 THEN CAST(last_po_sku_warehouse_direct.ordered_qty AS INT64)
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.inbound_dc_capacity_flag,0) = 1 THEN CAST(last_po_sku_warehouse_cd.ordered_qty AS INT64)
      ELSE COALESCE(capacity_exo.capacity_constraint_ordered_qty,capacity_manual_input.capacity_constraint_ordered_qty ,CAST(last_st_completed_requested_qty AS INT64))
    END AS capacity_constraint_ordered_qty,

    ##Classification##
    CASE
      WHEN (availability_horario = 1 OR filter_looker = "No filter") THEN "Available"
      
      WHEN reple.distribution_channel = "Direct" THEN CASE
        WHEN ((COALESCE(last_po_completed_selected_storage_trimmed_qty,0) > 0) AND NOT (COALESCE(last_po_completed_selected_untrimmed_qty,0) <= COALESCE(last_po_completed_direct.last_po_completed_ordered_qty,0))) THEN 'Storage store trimming'
        WHEN (COALESCE(last_po_recommendation_direct.po_first_run_storage_trimmed_quantity,0) > 0 AND last_po_recommendation_direct.order_date > last_po_completed_direct.last_po_completed_creation_date) THEN 'Storage store trimming'
        WHEN ((COALESCE(last_po_completed_selected_flow_trimmed_qty,0) > 0) AND NOT (COALESCE(last_po_completed_selected_untrimmed_qty,0) <= COALESCE(last_po_completed_direct.last_po_completed_ordered_qty,0))) THEN 'Flow trimming'
        WHEN (COALESCE(last_po_recommendation_direct.po_first_run_flow_trimmed_quantity,0) > 0 AND last_po_recommendation_direct.order_date > last_po_completed_direct.last_po_completed_creation_date) THEN 'Flow trimming'
        WHEN (COALESCE(no_po_direct.po_recommendation_qty,0) = 0 AND COALESCE(sales_total_store,0) * 0.9 < COALESCE(unbroken_forecast_qty_store,0) AND COALESCE(on_time_po_direct.top_delay_po_delayed_days,0) = 0) AND pc.supplier_name IS NULL THEN "PO not recommended"
        WHEN (COALESCE(no_po_direct.po_generated_qty,0) = 0 AND COALESCE(no_po_direct.po_recommendation_qty,0) > 0) AND pc.supplier_name IS NULL THEN "PO not created"
        WHEN COALESCE(last_po_supplier_direct.payment_supplier_flag,0) = 1 THEN "Negotiation payment supplier"
        WHEN COALESCE(last_po_sku_warehouse_direct.payment_supplier_flag,0) = 1 THEN "Negotiation payment supplier"
        WHEN COALESCE(last_po_sku_warehouse_direct.commercial_masterdata_flag,0) = 1 THEN "Commercial masterdata"
        WHEN COALESCE(last_po_sku_warehouse_direct.moq_not_met_flag,0) = 1 THEN "MOQ not met"
        WHEN COALESCE(last_po_sku_warehouse_direct.storage_store_capacity_flag,0) = 1 THEN "Storage store capacity"
        WHEN COALESCE(last_po_sku_warehouse_direct.non_fulfillment_supplier_flag,0) = 1 THEN "Non fulfillment supplier"
        WHEN COALESCE(last_po_sku_warehouse_direct.po_auto_cancelled_flag,0) = 1 THEN "PO auto-cancelled"
        WHEN COALESCE(last_po_sku_warehouse_direct.quality_inbound_flag,0) = 1 THEN "Quality inbound supplier"
        WHEN COALESCE(on_time_po_direct.top_delay_po_delayed_days,0) > 1 THEN "On time supplier (>1 day)"
        WHEN COALESCE(on_time_po_direct.top_delay_po_delayed_days,0) = 1 THEN "On time supplier (1 day)"
        WHEN COALESCE(fillrate_0_60_days_direct.flag_fillrate_0_60_days_direct,0) = 1 THEN "Fill rate supplier 0% (>60 days)"
        WHEN COALESCE(fillrate_0_30_days_direct.flag_fillrate_0_30_days_direct,0) = 1 THEN "Fill rate supplier 0% (>30 days)"
        WHEN quoted.sku IS NOT NULL THEN "Quoted limit"
        WHEN COALESCE(last_po_completed_direct.last_po_fill_rate,1) < 0.85 THEN "Fill rate supplier"
        WHEN (COALESCE(inventario.reserved_stock_end_of_day,0) > 1 AND availability_end_day = "No" AND COALESCE(early_st_day_actual.st_early_flag,0) != 1) OR (COALESCE(inventario_day_before.reserved_stock_end_of_day_before,0) > 1 AND availability_start_day = "No" AND COALESCE(early_st_day_before.st_early_flag,0) != 1) THEN "Reserved stock store"
        WHEN (COALESCE(expired_qty_store,0) + COALESCE(other_adjustment_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25) AND (COALESCE(expired_qty_store,0) >= COALESCE(other_adjustment_qty_store,0)) THEN "Expired store"
        WHEN (COALESCE(expired_qty_store,0) + COALESCE(other_adjustment_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25) AND (COALESCE(expired_qty_store,0) < COALESCE(other_adjustment_qty_store,0)) THEN "Inventory adjustment store"
        WHEN COALESCE(last_po_completed_direct.last_po_completed_ordered_qty,0) < 0.95 * COALESCE(last_po_completed_direct.last_po_completed_selected_recommendation_qty,0) THEN "Sub-ordered"
        WHEN COALESCE(camp_commercial_store.unexpected_commercial_campaign_qty,0) >= 1 THEN "Unexpected commercial campaign"
        WHEN COALESCE(camp_operative_store.unexpected_operative_campaign_qty,0) >= 1 THEN "Unexpected operative campaign"
        WHEN COALESCE(sales_promo_store,0) * 0.95 > COALESCE(unbroken_forecast_qty_promo_store,0) THEN "Underforecasted promotion"
        WHEN COALESCE(sales_total_store,0) * 0.95 > COALESCE(unbroken_forecast_qty_store,0) THEN "Underforecasted"
        WHEN buffer_flag IS TRUE THEN "Blocked by sales buffer"
        ELSE "Other issue"
      END
      
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE THEN CASE

        WHEN ((COALESCE(last_st_completed_selected_storage_trimmed_qty,0) > 0) AND NOT (COALESCE(last_st_completed_selected_untrimmed_qty,0) <= COALESCE(last_st_completed_requested_qty,0))) THEN 'Storage store trimming'
        WHEN (COALESCE(last_st_recommendation.st_first_run_storage_trimmed_quantity,0) > 0 AND last_st_recommendation.order_date > last_st_completed.last_st_completed_created_date) THEN 'Storage store trimming'
        WHEN ((COALESCE(last_st_completed_selected_flow_trimmed_qty,0) > 0) AND NOT (COALESCE(last_st_completed_selected_untrimmed_qty,0) <= COALESCE(last_st_completed_requested_qty,0))) THEN 'Flow trimming'
        WHEN (COALESCE(last_st_recommendation.st_first_run_flow_trimmed_quantity,0) > 0 AND last_st_recommendation.order_date > last_st_completed.last_st_completed_created_date) THEN 'Flow trimming'
        WHEN exo_capacity_flag = TRUE AND capacity_exo.capacity_constraint_type = "Outbound DC capacity" THEN "Outbound DC capacity"
        WHEN manual_input_capacity_flag = TRUE AND capacity_manual_input.capacity_constraint_type = "Outbound DC capacity" THEN "Outbound DC capacity"
        WHEN (COALESCE(st_generated_qty,0) = 0 AND COALESCE(no_st.st_recommendation_qty,0) > 0 AND picking_type IN ("PTR","PU")) THEN "Outbound DC capacity"
        WHEN (COALESCE(last_st_completed_requested_qty,0) < 0.95 * COALESCE(last_st_completed_selected_recommendation_qty,0) AND picking_type IN ("PTR","PU")) THEN "Outbound DC capacity"
        WHEN (exo_capacity_flag = TRUE AND capacity_exo.capacity_constraint_type = "Inbound store capacity") THEN "Inbound store capacity"
        WHEN (exo_capacity_flag = TRUE AND capacity_exo.capacity_constraint_type = "Storage store capacity") THEN "Storage store capacity"
        WHEN (COALESCE(no_st.st_recommendation_qty,0) = 0 AND COALESCE(sales_total_store,0) * 0.9 < COALESCE(unbroken_forecast_qty_store,0) AND COALESCE(on_time_st.top_delay_st_delayed_days,0) = 0) THEN "Transfer not recommended"
        WHEN (COALESCE(st_generated_qty,0) = 0 AND COALESCE(no_st.st_recommendation_qty,0) > 0) THEN "Transfer not created"
        WHEN COALESCE(st_delay_flag,0) > 0 THEN "On time DC + reception delay"
        WHEN COALESCE(last_st_completed_preparation_rate,1) < 0.85 THEN "Preparation rate DC"
        WHEN COALESCE(last_st_completed_reception_rate,1) < 0.85 THEN "Reception rate DC"
        WHEN (COALESCE(inventario.reserved_stock_end_of_day,0) > 1 AND availability_end_day = "No" AND COALESCE(early_st_day_actual.st_early_flag,0) != 1) OR (COALESCE(inventario_day_before.reserved_stock_end_of_day_before,0) > 1 AND availability_start_day = "No" AND COALESCE(early_st_day_before.st_early_flag,0) != 1) THEN "Reserved stock store"
        WHEN (COALESCE(expired_qty_store,0) + COALESCE(other_adjustment_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25) AND (COALESCE(expired_qty_store,0) >= COALESCE(other_adjustment_qty_store,0)) THEN "Expired store"
        WHEN (COALESCE(expired_qty_store,0) + COALESCE(other_adjustment_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25) AND (COALESCE(expired_qty_store,0) < COALESCE(other_adjustment_qty_store,0)) THEN "Inventory adjustment store"
        WHEN COALESCE(last_st_completed_requested_qty,0) < 0.95 * COALESCE(last_st_completed_selected_recommendation_qty,0) THEN "Sub-transferred"
        WHEN COALESCE(camp_commercial_store.unexpected_commercial_campaign_qty,0) >= 1 THEN "Unexpected commercial campaign"
        WHEN COALESCE(camp_operative_store.unexpected_operative_campaign_qty,0) >= 1 THEN "Unexpected operative campaign"
        WHEN COALESCE(sales_promo_store,0) * 0.95 > COALESCE(unbroken_forecast_qty_promo_store,0) THEN "Underforecasted promotion"
        WHEN COALESCE(sales_total_store,0) * 0.95 > COALESCE(unbroken_forecast_qty_store,0) THEN "Underforecasted"
        WHEN buffer_flag IS TRUE THEN "Blocked by sales buffer"
        ELSE "Other issue"
      END
      
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE THEN CASE
        WHEN ((COALESCE(last_st_completed_selected_storage_trimmed_qty,0) > 0) AND NOT (COALESCE(last_st_completed_selected_untrimmed_qty,0) <= COALESCE(last_st_completed_requested_qty,0))) THEN 'Storage store trimming'
        WHEN (COALESCE(last_st_recommendation.st_first_run_storage_trimmed_quantity,0) > 0 AND last_st_recommendation.order_date > last_st_completed.last_st_completed_created_date) THEN 'Storage store trimming'
        WHEN ((COALESCE(last_st_completed_selected_flow_trimmed_qty,0) > 0) AND NOT (COALESCE(last_st_completed_selected_untrimmed_qty,0) <= COALESCE(last_st_completed_requested_qty,0))) THEN 'Flow trimming'
        WHEN (COALESCE(last_st_recommendation.st_first_run_flow_trimmed_quantity,0) > 0 AND last_st_recommendation.order_date > last_st_completed.last_st_completed_created_date) THEN 'Flow trimming'
        WHEN (COALESCE(no_po_cd.po_recommendation_qty,0) = 0 AND COALESCE(sales_total_dc,0) * 0.9 < COALESCE(unbroken_forecast_qty_dc,0) AND COALESCE(on_time_po_cd.top_delay_po_delayed_days,0) = 0) AND pc.supplier_name IS NULL THEN "PO not recommended"
        WHEN (COALESCE(no_po_cd.po_generated_qty,0) = 0 AND COALESCE(no_po_cd.po_recommendation_qty,0) > 0) AND pc.supplier_name IS NULL THEN "PO not created"
        WHEN COALESCE(last_po_supplier_cd.payment_supplier_flag,0) = 1 THEN "Negotiation payment supplier"
        WHEN COALESCE(last_po_sku_warehouse_cd.payment_supplier_flag,0) = 1 THEN "Negotiation payment supplier"
        WHEN COALESCE(last_po_sku_warehouse_cd.commercial_masterdata_flag,0) = 1 THEN "Commercial masterdata"
        WHEN COALESCE(last_po_sku_warehouse_cd.moq_not_met_flag,0) = 1 THEN "MOQ not met"
        WHEN COALESCE(last_po_sku_warehouse_cd.inbound_dc_capacity_flag,0) = 1 THEN "Inbound DC capacity"
        WHEN COALESCE(last_po_sku_warehouse_cd.non_fulfillment_supplier_flag,0) = 1 THEN "Non fulfillment supplier"
        WHEN COALESCE(last_po_sku_warehouse_cd.po_auto_cancelled_flag,0) = 1 THEN "PO auto-cancelled"
        WHEN COALESCE(last_po_sku_warehouse_cd.quality_inbound_flag,0) = 1 THEN "Quality inbound supplier"
        WHEN COALESCE(on_time_po_cd.top_delay_po_delayed_days,0) > 1 THEN "On time supplier (>1 day)"
        WHEN COALESCE(on_time_po_cd.top_delay_po_delayed_days,0) = 1 THEN "On time supplier (1 day)"
        WHEN COALESCE(fillrate_0_60_days_cd.flag_fillrate_0_60_days_cd,0) = 1 THEN "Fill rate supplier 0% (>60 days)"
        WHEN COALESCE(fillrate_0_30_days_cd.flag_fillrate_0_30_days_cd,0) = 1 THEN "Fill rate supplier 0% (>30 days)"
        WHEN quoted.sku IS NOT NULL THEN "Quoted limit"
        WHEN COALESCE(last_po_completed_cd.last_po_fill_rate,1) < 0.85 THEN "Fill rate supplier"
        WHEN (COALESCE(expired_qty_dc,0) + COALESCE(other_adjustment_qty_dc,0) > COALESCE(forecast_qty_dc,0) * 0.25) AND (COALESCE(expired_qty_dc,0) >= COALESCE(other_adjustment_qty_dc,0)) THEN "Expired DC"
        WHEN (COALESCE(expired_qty_dc,0) + COALESCE(other_adjustment_qty_dc,0) > COALESCE(forecast_qty_dc,0) * 0.25) AND (COALESCE(expired_qty_dc,0) < COALESCE(other_adjustment_qty_dc,0)) THEN "Inventory adjustment DC"
        WHEN (COALESCE(blocked_stock_cd_day_less_stock_available_cd,0) > 0.5 * COALESCE(available_stock_cd_day_less_stock_available_cd,0)) AND (COALESCE(blocked_stock_cd_day_less_stock_available_cd,0) > COALESCE(avg_forecast_qty_dc,0)) THEN "Stock blocked DC"
        WHEN (COALESCE(inventario.reserved_stock_end_of_day,0) > 1 AND availability_end_day = "No" AND COALESCE(early_st_day_actual.st_early_flag,0) != 1) OR (COALESCE(inventario_day_before.reserved_stock_end_of_day_before,0) > 1 AND availability_start_day = "No" AND COALESCE(early_st_day_before.st_early_flag,0) != 1) THEN "Reserved stock store"
        WHEN (COALESCE(expired_qty_store,0) + COALESCE(other_adjustment_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25) AND (COALESCE(expired_qty_store,0) >= COALESCE(other_adjustment_qty_store,0)) THEN "Expired store"
        WHEN (COALESCE(expired_qty_store,0) + COALESCE(other_adjustment_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25) AND (COALESCE(expired_qty_store,0) < COALESCE(other_adjustment_qty_store,0)) THEN "Inventory adjustment store"
        WHEN COALESCE(last_po_completed_cd.last_po_completed_ordered_qty,0) < 0.95 * COALESCE(last_po_completed_cd.last_po_completed_selected_recommendation_qty,0) THEN "Sub-ordered"
        WHEN COALESCE(camp_commercial_cd.unexpected_commercial_campaign_qty,0) >= 1 THEN "Unexpected commercial campaign"
        WHEN COALESCE(camp_operative_cd.unexpected_operative_campaign_qty,0) >= 1 THEN "Unexpected operative campaign"
        WHEN COALESCE(sales_promo_dc,0) * 0.95 > COALESCE(unbroken_forecast_qty_promo_dc,0) THEN "Underforecasted promotion"
        WHEN COALESCE(sales_total_dc,0) * 0.95 > COALESCE(unbroken_forecast_qty_dc,0) THEN "Underforecasted"
        WHEN buffer_flag IS TRUE THEN "Blocked by sales buffer"
        ELSE "Other issue"
      END
    END AS loss_tree_lvl3,

    ##Booleanos##
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_completed_selected_storage_trimmed_qty,0) > 0 AND NOT COALESCE(last_po_completed_selected_untrimmed_qty,0) <= COALESCE(last_po_completed_direct.last_po_completed_ordered_qty,0) THEN TRUE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_recommendation_direct.po_first_run_storage_trimmed_quantity,0) > 0 AND last_po_recommendation_direct.order_date > last_po_completed_direct.last_po_completed_creation_date THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(last_st_completed_selected_storage_trimmed_qty,0) > 0 AND NOT COALESCE(last_st_completed_selected_untrimmed_qty,0) <= COALESCE(last_st_completed_requested_qty,0) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(last_st_recommendation.st_first_run_storage_trimmed_quantity,0) > 0 AND last_st_recommendation.order_date > last_st_completed.last_st_completed_created_date THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_st_completed_selected_storage_trimmed_qty,0) > 0 AND NOT COALESCE(last_st_completed_selected_untrimmed_qty,0) <= COALESCE(last_st_completed_requested_qty,0) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_st_recommendation.st_first_run_storage_trimmed_quantity,0) > 0 AND last_st_recommendation.order_date > last_st_completed.last_st_completed_created_date THEN TRUE
      ELSE FALSE
    END AS Storage_store_trimming_Flag,

    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_completed_selected_flow_trimmed_qty,0) > 0 AND NOT COALESCE(last_po_completed_selected_untrimmed_qty,0) <= COALESCE(last_po_completed_direct.last_po_completed_ordered_qty,0) THEN TRUE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_recommendation_direct.po_first_run_flow_trimmed_quantity,0) > 0 AND last_po_recommendation_direct.order_date > last_po_completed_direct.last_po_completed_creation_date THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(last_st_completed_selected_flow_trimmed_qty,0) > 0 AND NOT COALESCE(last_st_completed_selected_untrimmed_qty,0) <= COALESCE(last_st_completed_requested_qty,0) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(last_st_recommendation.st_first_run_flow_trimmed_quantity,0) > 0 AND last_st_recommendation.order_date > last_st_completed.last_st_completed_created_date THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_st_completed_selected_flow_trimmed_qty,0) > 0 AND NOT COALESCE(last_st_completed_selected_untrimmed_qty,0) <= COALESCE(last_st_completed_requested_qty,0) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_st_recommendation.st_first_run_flow_trimmed_quantity,0) > 0 AND last_st_recommendation.order_date > last_st_completed.last_st_completed_created_date THEN TRUE
      ELSE FALSE
    END AS Flow_trimming_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND exo_capacity_flag = TRUE AND capacity_exo.capacity_constraint_type = "Outbound DC capacity" THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND manual_input_capacity_flag = TRUE AND capacity_manual_input.capacity_constraint_type = "Outbound DC capacity" THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND (COALESCE(st_generated_qty,0) = 0 AND COALESCE(no_st.st_recommendation_qty,0) > 0 AND picking_type IN ("PTR","PU")) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND (COALESCE(last_st_completed_requested_qty,0) < 0.95 * COALESCE(last_st_completed_selected_recommendation_qty,0) AND picking_type IN ("PTR","PU")) THEN TRUE
      ELSE FALSE
    END AS Outbound_DC_capacity_Flag,

    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND exo_capacity_flag = TRUE AND capacity_exo.capacity_constraint_type = "Inbound store capacity" THEN TRUE
      ELSE FALSE
    END AS Inbound_store_capacity_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND exo_capacity_flag = TRUE AND capacity_exo.capacity_constraint_type = "Storage store capacity" THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_direct.storage_store_capacity_flag,0) >= 1 THEN TRUE
      ELSE FALSE
    END AS Storage_store_capacity_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(no_po_direct.po_recommendation_qty,0) = 0 AND COALESCE(sales_total_store,0) * 0.9 < COALESCE(unbroken_forecast_qty_store,0) AND COALESCE(on_time_po_direct.top_delay_po_delayed_days,0) = 0 AND pc.supplier_name IS NULL THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(no_po_cd.po_recommendation_qty,0) = 0 AND COALESCE(sales_total_dc,0) * 0.9 < COALESCE(unbroken_forecast_qty_dc,0) AND COALESCE(on_time_po_cd.top_delay_po_delayed_days,0) = 0 AND pc.supplier_name IS NULL THEN TRUE
      ELSE FALSE
    END AS PO_not_recommended_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(no_st.st_recommendation_qty,0) = 0 AND COALESCE(sales_total_store,0) * 0.9 < COALESCE(unbroken_forecast_qty_store,0) AND COALESCE(on_time_st.top_delay_st_delayed_days,0) = 0 THEN TRUE
      ELSE FALSE
    END AS Transfer_not_recommended_Flag,

    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(no_po_direct.po_generated_qty,0) = 0 AND COALESCE(no_po_direct.po_recommendation_qty,0) > 0 AND pc.supplier_name IS NULL THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(no_po_cd.po_generated_qty,0) = 0 AND COALESCE(no_po_cd.po_recommendation_qty,0) > 0 AND pc.supplier_name IS NULL THEN TRUE
      ELSE FALSE
    END AS PO_not_created_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(st_generated_qty,0) = 0 AND COALESCE(no_st.st_recommendation_qty,0) > 0 THEN TRUE
      ELSE FALSE
    END AS Transfer_not_created_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_supplier_direct.payment_supplier_flag,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_supplier_cd.payment_supplier_flag,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.payment_supplier_flag,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.payment_supplier_flag,0) = 1 THEN TRUE
      ELSE FALSE
    END AS Payment_supplier_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.commercial_masterdata_flag,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.commercial_masterdata_flag,0) = 1 THEN TRUE
      ELSE FALSE
    END AS Commercial_masterdata_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.moq_not_met_flag,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.moq_not_met_flag,0) = 1 THEN TRUE
      ELSE FALSE
    END AS MOQ_not_met_Flag,
    
    CASE
      WHEN (reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.inbound_dc_capacity_flag,0) = 1) THEN TRUE
      ELSE FALSE
    END AS Inbound_DC_capacity_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.non_fulfillment_supplier_flag,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.non_fulfillment_supplier_flag,0) = 1 THEN TRUE
      ELSE FALSE
    END AS Non_fulfillment_supplier_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.po_auto_cancelled_flag,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.po_auto_cancelled_flag,0) = 1 THEN TRUE
      ELSE FALSE
    END AS PO_auto_cancelled_Flag,

    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_sku_warehouse_direct.quality_inbound_flag,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_sku_warehouse_cd.quality_inbound_flag,0) = 1 THEN TRUE
      ELSE FALSE
    END AS Quality_inbound_supplier_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(on_time_po_direct.top_delay_po_delayed_days,0) > 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(on_time_po_cd.top_delay_po_delayed_days,0) > 1 THEN TRUE
      ELSE FALSE
    END AS On_time_supplier_more_1_day_Flag,

    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(on_time_po_direct.top_delay_po_delayed_days,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(on_time_po_cd.top_delay_po_delayed_days,0) = 1 THEN TRUE
      ELSE FALSE
    END AS On_time_supplier_1_day_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(fillrate_0_60_days_direct.flag_fillrate_0_60_days_direct,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(fillrate_0_60_days_cd.flag_fillrate_0_60_days_cd,0) = 1 THEN TRUE
      ELSE FALSE
    END AS Fill_rate_supplier_0_60_days_Flag,

    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(fillrate_0_30_days_direct.flag_fillrate_0_30_days_direct,0) = 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(fillrate_0_30_days_cd.flag_fillrate_0_30_days_cd,0) = 1 THEN TRUE
      ELSE FALSE
    END AS Fill_rate_supplier_0_30_days_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND quoted.sku IS NOT NULL THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND quoted.sku IS NOT NULL THEN TRUE
      ELSE FALSE
    END AS Quoted_limit_Flag,

    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_completed_direct.last_po_fill_rate,1) < 0.85 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_completed_cd.last_po_fill_rate,1) < 0.85 THEN TRUE
      ELSE FALSE
    END AS Fill_rate_supplier_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(expired_qty_dc,0) > COALESCE(forecast_qty_dc,0) * 0.25 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND (COALESCE(expired_qty_dc,0) + COALESCE(other_adjustment_qty_dc,0) > COALESCE(forecast_qty_dc,0) * 0.25) AND (COALESCE(expired_qty_dc,0) >= COALESCE(other_adjustment_qty_dc,0)) THEN TRUE
      ELSE FALSE
    END AS Expired_DC_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(other_adjustment_qty_dc,0) > COALESCE(forecast_qty_dc,0) * 0.25 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND (COALESCE(expired_qty_dc,0) + COALESCE(other_adjustment_qty_dc,0) > COALESCE(forecast_qty_dc,0) * 0.25) AND (COALESCE(expired_qty_dc,0) < COALESCE(other_adjustment_qty_dc,0)) THEN TRUE
      ELSE FALSE
    END AS Inventory_adjustment_DC_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND (COALESCE(blocked_stock_cd_day_less_stock_available_cd,0) > 0.5 * COALESCE(available_stock_cd_day_less_stock_available_cd,0)) AND (COALESCE(blocked_stock_cd_day_less_stock_available_cd,0) > COALESCE(avg_forecast_qty_dc,0)) THEN TRUE
      ELSE FALSE
    END AS Stock_blocked_DC_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(on_time_st.st_delay_flag,0) > 0 THEN TRUE
      ELSE FALSE
    END AS On_time_DC_reception_delay_Flag,

    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(last_st_completed.last_st_completed_preparation_rate,1) < 0.85 THEN TRUE
      ELSE FALSE
    END AS Preparation_rate_DC_Flag,

    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(last_st_completed.last_st_completed_reception_rate,1) < 0.85 THEN TRUE
      ELSE FALSE
    END AS Reception_rate_DC_Flag,
    
    CASE
      WHEN (COALESCE(inventario.reserved_stock_end_of_day,0) > 1 AND availability_end_day = "No" AND COALESCE(early_st_day_actual.st_early_flag,0) != 1) OR (COALESCE(inventario_day_before.reserved_stock_end_of_day_before,0) > 1 AND availability_start_day = "No" AND COALESCE(early_st_day_before.st_early_flag,0) != 1) THEN TRUE
      ELSE FALSE
    END AS Reserved_stock_store_Flag,
    
    CASE
      WHEN COALESCE(expired_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25 THEN TRUE
      WHEN (COALESCE(expired_qty_store,0) + COALESCE(other_adjustment_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25) AND (COALESCE(expired_qty_store,0) >= COALESCE(other_adjustment_qty_store,0)) THEN TRUE
      ELSE FALSE
    END AS Expired_store_Flag,
    
    CASE
      WHEN COALESCE(other_adjustment_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25 THEN TRUE
      WHEN (COALESCE(expired_qty_store,0) + COALESCE(other_adjustment_qty_store,0) > COALESCE(forecast_qty_store,0) * 0.25) AND (COALESCE(expired_qty_store,0) < COALESCE(other_adjustment_qty_store,0)) THEN TRUE
      ELSE FALSE
    END AS Inventory_adjustment_store_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(last_po_completed_direct.last_po_completed_ordered_qty,0) < 0.95 * COALESCE(last_po_completed_direct.last_po_completed_selected_recommendation_qty,0) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(last_po_completed_cd.last_po_completed_ordered_qty,0) < 0.95 * COALESCE(last_po_completed_cd.last_po_completed_selected_recommendation_qty,0) THEN TRUE
      ELSE FALSE
    END AS Sub_ordered_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(last_st_completed_requested_qty,0) < 0.95 * COALESCE(last_st_completed_selected_recommendation_qty,0) THEN TRUE
      ELSE FALSE
    END AS Sub_transferred_Flag,

    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(camp_commercial_store.unexpected_commercial_campaign_qty,0) >= 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(camp_commercial_store.unexpected_commercial_campaign_qty,0) >= 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(camp_commercial_cd.unexpected_commercial_campaign_qty,0) >= 1 THEN TRUE
      ELSE FALSE
    END AS Unexpected_commercial_campaign_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(camp_operative_store.unexpected_operative_campaign_qty,0) >= 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(camp_operative_store.unexpected_operative_campaign_qty,0) >= 1 THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(camp_operative_cd.unexpected_operative_campaign_qty,0) >= 1 THEN TRUE
      ELSE FALSE
    END AS Unexpected_operative_campaign_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(sales_promo_store,0) * 0.95 > COALESCE(unbroken_forecast_qty_promo_store,0) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(sales_promo_store,0) * 0.95 > COALESCE(unbroken_forecast_qty_promo_store,0) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(sales_promo_dc,0) * 0.95 > COALESCE(unbroken_forecast_qty_promo_dc,0) THEN TRUE
      ELSE FALSE
    END AS Underforecasted_promotion_Flag,
    
    CASE
      WHEN reple.distribution_channel = "Direct" AND COALESCE(sales_total_store,0) * 0.95 > COALESCE(unbroken_forecast_qty_store,0) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS TRUE AND COALESCE(sales_total_store,0) * 0.95 > COALESCE(unbroken_forecast_qty_store,0) THEN TRUE
      WHEN reple.distribution_channel = "Centralized" AND stock_cd_day_less_stock_available_cd_flag IS NOT TRUE AND COALESCE(sales_total_dc,0) * 0.95 > COALESCE(unbroken_forecast_qty_dc,0) THEN TRUE
      ELSE FALSE
    END AS Underforecasted_Flag,
    
    CASE
      WHEN buffer_flag IS TRUE THEN TRUE
      ELSE FALSE
    END AS Blocked_by_sales_buffer_Flag

  FROM reple
  
  ## Availability ##
  LEFT JOIN availability_daily
    ON availability_daily.sku = reple.sku
    AND availability_daily.warehouse_id = reple.warehouse_id
  LEFT JOIN availability_hourly
    ON availability_hourly.sku = reple.sku
    AND availability_hourly.warehouse_id = reple.warehouse_id

  ## Inventory ##
  LEFT JOIN inventario
    ON inventario.sku_id = reple.sku
    AND inventario.warehouse_id = reple.warehouse_id
  LEFT JOIN inventario_day_before
    ON inventario_day_before.sku_id = reple.sku
    AND inventario_day_before.warehouse_id = reple.warehouse_id
  LEFT JOIN inventario_cd_day_less_available_stock
    ON inventario_cd_day_less_available_stock.sku = reple.sku 
    AND inventario_cd_day_less_available_stock.dc_warehouse_id = reple.dc_warehouse_id  
  LEFT JOIN stock_in_cd
    ON stock_in_cd.sku = reple.sku
    AND stock_in_cd.warehouse_id = reple.warehouse_id
    AND stock_in_cd.dc_warehouse_id = reple.dc_warehouse_id

  ## Purchase Orders (Direct Suppliers) ##
  LEFT JOIN last_po_recommendation_direct
    ON last_po_recommendation_direct.sku = reple.sku
    AND last_po_recommendation_direct.warehouse_id = reple.warehouse_id
  LEFT JOIN no_po_direct
    ON no_po_direct.sku = reple.sku
    AND no_po_direct.warehouse_id = reple.warehouse_id
  LEFT JOIN last_po_supplier_direct
      ON last_po_supplier_direct.supplier_id = reple.supplier_id
      AND last_po_supplier_direct.warehouse_id = reple.warehouse_id
  LEFT JOIN on_time_po_direct
    ON on_time_po_direct.sku = reple.sku
    AND on_time_po_direct.warehouse_id = reple.warehouse_id
  LEFT JOIN last_po_sku_warehouse_direct
    ON last_po_sku_warehouse_direct.sku_id = reple.sku 
    AND last_po_sku_warehouse_direct.warehouse_id = reple.warehouse_id
  LEFT JOIN last_po_completed_direct
    ON last_po_completed_direct.sku_id = reple.sku
    AND last_po_completed_direct.warehouse_id = reple.warehouse_id
  LEFT JOIN fillrate_0_30_days_direct
    ON fillrate_0_30_days_direct.sku_id = reple.sku
    AND fillrate_0_30_days_direct.warehouse_id = reple.warehouse_id
  LEFT JOIN fillrate_0_60_days_direct
    ON fillrate_0_60_days_direct.sku_id = reple.sku
    AND fillrate_0_60_days_direct.warehouse_id = reple.warehouse_id
  
  ## Purchase Orders (Centralized Suppliers) ##
  LEFT JOIN no_po_cd
    ON no_po_cd.sku_id = reple.sku
    AND no_po_cd.dc_warehouse_id = reple.dc_warehouse_id
  LEFT JOIN last_po_supplier_cd
    ON last_po_supplier_cd.supplier_id = reple.supplier_id
    AND last_po_supplier_cd.dc_warehouse_id = reple.dc_warehouse_id
  LEFT JOIN on_time_po_cd
    ON on_time_po_cd.sku_id = reple.sku
    AND on_time_po_cd.dc_warehouse_id = reple.dc_warehouse_id
  LEFT JOIN last_po_sku_warehouse_cd
    ON last_po_sku_warehouse_cd.sku = reple.sku
    AND last_po_sku_warehouse_cd.dc_warehouse_id = reple.dc_warehouse_id
  LEFT JOIN last_po_completed_cd
    ON last_po_completed_cd.sku_id = reple.sku
    AND last_po_completed_cd.dc_warehouse_id = reple.dc_warehouse_id
  LEFT JOIN fillrate_0_30_days_cd
    ON fillrate_0_30_days_cd.sku_id = reple.sku
    AND fillrate_0_30_days_cd.dc_warehouse_id = reple.dc_warehouse_id
  LEFT JOIN fillrate_0_60_days_cd
    ON fillrate_0_60_days_cd.sku_id = reple.sku
    AND fillrate_0_60_days_cd.dc_warehouse_id = reple.dc_warehouse_id

  ## Store Transfers ##
  LEFT JOIN last_st_recommendation
    ON last_st_recommendation.sku = reple.sku
    AND last_st_recommendation.warehouse_id = reple.warehouse_id
  LEFT JOIN no_st
    ON no_st.sku = reple.sku
    AND no_st.warehouse_id = reple.warehouse_id
  LEFT JOIN on_time_st
    ON on_time_st.sku = reple.sku 
    AND on_time_st.warehouse_id = reple.warehouse_id
  LEFT JOIN last_st_completed
    ON last_st_completed.sku_id = reple.sku
    AND last_st_completed.warehouse_id = reple.warehouse_id
  LEFT JOIN early_st_day_before
    ON early_st_day_before.sku_id = reple.sku
    AND early_st_day_before.warehouse_id = reple.warehouse_id
  LEFT JOIN early_st_day_actual
    ON early_st_day_actual.sku_id = reple.sku
    AND early_st_day_actual.warehouse_id = reple.warehouse_id
  LEFT JOIN issues_st
    ON issues_st.sku = reple.sku
    AND issues_st.destination_warehouse_id = reple.warehouse_id

  ## Forecast ##
  LEFT JOIN fcst_store
    ON fcst_store.sku = reple.sku 
    AND fcst_store.warehouse_id = reple.warehouse_id
  LEFT JOIN fcst_cd
    ON fcst_cd.sku = reple.sku
    AND fcst_cd.dc_warehouse_id = reple.dc_warehouse_id

  ## Campaigns ##
  LEFT JOIN camp_commercial_store
    ON camp_commercial_store.sku = reple.sku
    AND camp_commercial_store.warehouse_id = reple.warehouse_id
  LEFT JOIN camp_commercial_cd
    ON camp_commercial_cd.sku = reple.sku
    AND camp_commercial_cd.warehouse_id = reple.warehouse_id
  LEFT JOIN camp_operative_store
    ON camp_operative_store.sku = reple.sku
    AND camp_operative_store.warehouse_id = reple.warehouse_id
  LEFT JOIN camp_operative_cd
    ON camp_operative_cd.sku = reple.sku
    AND camp_operative_cd.warehouse_id = reple.warehouse_id

  ## Sales ##
  LEFT JOIN sales_store
    ON sales_store.sku_id = reple.sku
    AND sales_store.warehouse_id = reple.warehouse_id
  LEFT JOIN sales_cd 
    ON sales_cd.sku_id = reple.sku
    AND sales_cd.dc_warehouse_id = reple.dc_warehouse_id

  ## Inventory Adjustments ##
  LEFT JOIN ajustes_store
    ON ajustes_store.sku_id = reple.sku
    AND ajustes_store.warehouse_id = reple.warehouse_id
  LEFT JOIN ajustes_cd
    ON ajustes_cd.sku_id = reple.sku
    AND ajustes_cd.dc_warehouse_id = reple.dc_warehouse_id

  ## Capacity Constraint ##
  LEFT JOIN capacity_exo
    ON capacity_exo.sku = reple.sku
    AND capacity_exo.warehouse_id = reple.warehouse_id
  LEFT JOIN capacity_manual_input
    ON capacity_manual_input.sku = reple.sku
    AND capacity_manual_input.warehouse_id = reple.warehouse_id

  ## Others ##
  LEFT JOIN quoted
    ON quoted.sku = reple.sku
    AND quoted.country_code = reple.country_code
  LEFT JOIN item_roles
    ON item_roles.sku = reple.sku
    AND item_roles.country_code = reple.country_code
  LEFT JOIN proveedores_crossdocking pc
    ON CAST(pc.supplier_id AS STRING) = reple.supplier_id
    AND pc.country_code = reple.country_code

  WHERE (warehouse_is_dc IS NULL OR warehouse_is_dc IS NOT TRUE)
  AND availability_daily.sales_forecast > 0
)

SELECT 
  * EXCEPT(last_po_completed_first_flow_trimmed_qty,last_po_completed_second_flow_trimmed_qty,last_po_completed_selected_flow_trimmed_qty,last_st_completed_first_flow_trimmed_qty,last_st_completed_second_flow_trimmed_qty,last_st_completed_selected_flow_trimmed_qty,Flow_trimming_Flag),
  
  CASE
    WHEN loss_tree_lvl3 IN ('Available','Available BIS') THEN "Available"
    WHEN loss_tree_lvl3 IN ('PO not recommended','Transfer not recommended','PO not created','Transfer not created','MOQ not met','Expired DC','Expired store','Sub-ordered','Sub-transferred','Unexpected operative campaign') THEN "Planning Operative Issues"
    WHEN loss_tree_lvl3 IN ('Outbound DC capacity','Inbound DC capacity','Inventory adjustment DC','Stock blocked DC','Preparation rate DC','Reception rate DC') THEN "DC Operative Issues"
    WHEN loss_tree_lvl3 IN ('On time DC + reception delay') THEN "On Time DC / Reception Delay Issues"
    WHEN loss_tree_lvl3 IN ('Inbound store capacity','Storage store capacity','Reserved stock store','Inventory adjustment store','Blocked by sales buffer') THEN "Store Operative Issues"
    WHEN loss_tree_lvl3 IN ('Storage store trimming','Flow trimming') THEN "Capacity Trimming Issues"
    WHEN loss_tree_lvl3 IN ('Unexpected commercial campaign') THEN "Campaign Forecasting Issues"
    WHEN loss_tree_lvl3 IN ('Underforecasted promotion','Underforecasted') THEN "Underforecasting Issues"
    WHEN loss_tree_lvl3 IN ('Negotiation payment supplier') THEN "Payment Issues"
    WHEN loss_tree_lvl3 IN ('Commercial masterdata') THEN "Masterdata Issues"
    WHEN loss_tree_lvl3 IN ('Non fulfillment supplier','Fill rate supplier 0% (>60 days)','Fill rate supplier 0% (>30 days)','Fill rate supplier','Quoted limit') THEN "Fulfillment Supplier Issues"
    WHEN loss_tree_lvl3 IN ('PO auto-cancelled','On time supplier (>1 day)','On time supplier (1 day)') THEN "Delay Supplier Issues"
    WHEN loss_tree_lvl3 IN ('Quality inbound supplier') THEN "Quality Supplier Issues"
    WHEN loss_tree_lvl3 IN ('Other issue') THEN "Other Issues"
  END AS loss_tree_lvl2,

  CASE
    WHEN loss_tree_lvl3 IN ('Available','Available BIS') THEN "Available"
    WHEN loss_tree_lvl3 IN ('Storage store trimming','Flow trimming','PO not recommended','Transfer not recommended','PO not created','Transfer not created','MOQ not met','Expired DC','Expired store','Sub-ordered','Sub-transferred','Unexpected operative campaign','Outbound DC capacity','Inbound DC capacity','Inventory adjustment DC','Stock blocked DC','Preparation rate DC','Reception rate DC','On time DC + reception delay','Inbound store capacity','Storage store capacity','Reserved stock store','Inventory adjustment store','Blocked by sales buffer') THEN "Operative Issues"
    WHEN loss_tree_lvl3 IN ('Unexpected commercial campaign','Underforecasted promotion','Underforecasted') THEN "Forecasting Issues"
    WHEN loss_tree_lvl3 IN ('Negotiation payment supplier','Commercial masterdata') THEN "Negotiation or Adm. Issues"
    WHEN loss_tree_lvl3 IN ('Non fulfillment supplier','Fill rate supplier 0% (>60 days)','Fill rate supplier 0% (>30 days)','Fill rate supplier','Quoted limit','PO auto-cancelled','On time supplier (>1 day)','On time supplier (1 day)','Quality inbound supplier') THEN "Supplier Issues"
    WHEN loss_tree_lvl3 IN ('Other issue') THEN "Other Issues"
  END AS loss_tree_lvl1,
  
  CASE
    WHEN loss_tree_lvl3 IN ('Available','Available BIS') THEN "Available"
    WHEN loss_tree_lvl3 IN ('Storage store trimming','Flow trimming','PO not recommended','Transfer not recommended','PO not created','Transfer not created','MOQ not met','Expired DC','Expired store','Sub-ordered','Sub-transferred','Unexpected operative campaign','Outbound DC capacity','Inbound DC capacity','Inventory adjustment DC','Stock blocked DC','Preparation rate DC','Reception rate DC','On time DC + reception delay','Inbound store capacity','Storage store capacity','Reserved stock store','Inventory adjustment store','Blocked by sales buffer','Unexpected commercial campaign','Underforecasted promotion','Underforecasted') THEN "Peya Issues"
    WHEN loss_tree_lvl3 IN ('Negotiation payment supplier','Commercial masterdata','Non fulfillment supplier','Fill rate supplier 0% (>60 days)','Fill rate supplier 0% (>30 days)','Fill rate supplier','Quoted limit','PO auto-cancelled','On time supplier (>1 day)','On time supplier (1 day)','Quality inbound supplier') THEN "Supplier + P&N Issues"
    WHEN loss_tree_lvl3 IN ('Other issue') THEN "Other Issues"
  END AS loss_tree_lvl0,

  CURRENT_DATETIME("America/Sao_Paulo") last_update,

  last_po_completed_first_flow_trimmed_qty,
  last_po_completed_second_flow_trimmed_qty,
  last_po_completed_selected_flow_trimmed_qty,
  last_st_completed_first_flow_trimmed_qty,
  last_st_completed_second_flow_trimmed_qty,
  last_st_completed_selected_flow_trimmed_qty,
  Flow_trimming_Flag,

FROM tabla_logicas
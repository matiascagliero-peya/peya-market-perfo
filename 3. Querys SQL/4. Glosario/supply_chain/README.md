# Glosario Técnico de Métricas — Supply Chain PeYa Market

> **Owner:** Ivo Wood (`ivo.wood@pedidosya.com`)  
> **Área:** Supply Chain Regional — Dmarts PeYa Market  
> **Objetivo:** Documentar exhaustivamente las 10 métricas operativas y estratégicas de Supply Chain: definición de negocio, fórmulas matemáticas, consultas SQL auditables (tanto desde fuentes primarias crudas como desde capas intermedias preprocesadas) y la conciliación entre los diferentes tableros corporativos.

---

## 1. Matriz de las 10 Métricas Principales

| Nº | Métrica | Bloque Temático | Fórmulas Clave | Tableros Principales | Archivo SQL | Estado |
|:--:|:--------|:----------------|:---------------|:---------------------|:-----------:|:------:|
| **01** | **WIS %** | Disponibilidad | `SUM(forecast * avail_horario) / SUM(forecast)` | OKRs Monthly, Loss Tree, SC Scorecard | `01. WIS.sql` | **Completo** |
| **02** | **WIS UF %** | Disponibilidad | WIS acotado a Produce, Meat/Seafood y RTC | OKRs Monthly, Loss Tree, SC Scorecard | `02. WIS UF.sql` | **Completo** |
| **03** | **Supplier Fill Rate** | Cumplimiento | `SUM(rec_qty_capped) / SUM(ord_qty)` (77.94%) | SC Scorecard, Tablero Looker SC Fill Rate | `03. Supplier Fill Rate.sql` | **Completo** |
| **04** | **W&D Fill Rate** | Cumplimiento | `SUM(st_received_qty) / SUM(st_requested_qty)` (85.3%) | SC Scorecard | `04. W&D Fill Rate.sql` | **Completo** |
| **05** | **InStock %** | Disponibilidad | `AVG(availability_horario)` (80.7% Gral / 80.2% Produce / 79.1% Meat) | SC Scorecard, Dmarts Perf. Comercial | `05. InStock.sql` | **Completo** |
| **06** | **DOH** | Salud Inventario | `Stock Total / Costo de Venta diario` | OKRs Monthly, SC Scorecard | `06. DOH.sql` | Pendiente |
| **07** | **Active Stock Value SZM %** | Rotación | `Stock Slow + Zero Movers / Stock Activo` | OKRs Monthly, SC Scorecard, Nielsen | `07. Active Stock Value SZM.sql` | Pendiente |
| **08** | **Inactive Stock Value %** | Rotación | `Stock Inactivo Tiendas+CDs / Total Inv` | OKRs Monthly, SC Scorecard, Nielsen | `08. Inactive Stock Value.sql` | Pendiente |
| **09** | **W&DC Cost / CMT** | Costos | `Costo Neto W&DC / Contribución Marginal` | OKRs Monthly (Finanzas / SC) | `09. W&DC Cost CMT.sql` | Pendiente |
| **10** | **Shrinkage %** | Mermas | `Pérdida por merma (EUR) / Ventas Netas` | OKRs Monthly, Planning Monitor | `10. Shrinkage.sql` | Pendiente |

---

## 2. Tableros Corporativos Monitoreados

1. **OKRs Monthly / Weekly (Regional Performance):**
   * [Google Sheets - OKRs Monthly 2026](https://docs.google.com/spreadsheets/d/1H_gDXL9IQ9HCHSAzzDT8oGBNwPIw4rHmbjtqcqKJikc/edit?gid=1047564822#gid=1047564822)
   * Pestañas clave: `5 - Supply Chain`, `7 - Market Coverage`, `9 - Sustainability / Finance`.
2. **Loss Tree Looker Studio (Árbol de Pérdidas Operativas):**
   * [Looker Studio - Loss Tree Dashboard](https://datastudio.google.com/u/0/reporting/7c2e48ce-4d12-4688-999e-e5640418e44c/page/p_4brtpbod6c)
   * Base de datos: `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree`.
3. **Supply Chain Scorecard (Métricas operativas directas de SC):**
   * [Google Sheets - Supply Chain Scorecard](https://docs.google.com/spreadsheets/d/14yjg9Vx6uwgaba-JOECa6sqaNYkh48m2pJax2Om5Rlw/edit?pli=1&gid=1796587096#gid=1796587096)

---

## 3. Principales Fuentes de Datos Utilizadas

* **Disponibilidad & Loss Tree:**
  * Cruda: `fulfillment-dwh-production.curated_data_shared_dmart.availability_data`
  * Intermedia: `peya-delivery-and-support.automated_tables_reports.dmarts_loss_tree`
  * Consolidada: `peya-food-and-groceries.automated_tables_reports.absolute_okrs_supply`
* **Inventario & Stock Health (SZM / Inactivos / DOH):**
  * Cruda: `peya-datamarts-pro.dm_dmarts.inventory`
  * Asignación: `fulfillment-dwh-production.curated_data_shared_dmart.report_looker_sku_assortment_explore`
  * Catálogo Histórico: `peya-bi-tools-pro.il_qcommerce.supplier_portal_historical`
  * Unificada L28D: `peya-food-and-groceries.automated_tables_reports.vw_inventory_health_category_l28d`
* **Órdenes de Compra & Fill Rate:**
  * `peya-data-origins-pro.cl_dmarts.purchase_orders`
  * `peya-datamarts-pro.dm_dmarts.purchase_orders`

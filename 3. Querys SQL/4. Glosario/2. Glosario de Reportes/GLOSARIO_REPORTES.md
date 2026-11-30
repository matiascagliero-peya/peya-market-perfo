# Glosario Maestro de Reportes — Ecosistema PeYa Market

**Fecha de consolidación:** Noviembre 2026  
**Estructura Oficial:** Este documento vincula cada reporte, dashboard y planilla de Google Sheets con las **métricas oficiales del Glosario de Métricas** (`PeYa Market/3. Querys SQL/4. Glosario/1. Glosario de Métricas/`).

---

## Índice General de Reportes Mapeados

| Nº | Reporte / Sistema | Tipo de Plataforma | Cantidad de Métricas Mapeadas | Documento Detallado |
| :---: | :--- | :--- | :---: | :--- |
| **1** | **OKRs Mensual** | Google Sheets & Apps Script | **308 métricas** (14 hojas) | [1. OKRs Mensual.md](./1.%20OKRs%20Mensual.md) |
| **2** | **OKRs Weekly** | Google Sheets & Apps Script | **17 métricas clave** (Pacing semanal) | [2. OKRs Weekly.md](./2.%20OKRs%20Weekly.md) |
| **3** | **Daily Report & WHS Alerts** | Web Apps (HTML / Apps Script) | **17 métricas operativas** | [3. Daily Report & WHS Alerts.md](./3.%20Daily%20Report%20&%20WHS%20Alerts.md) |
| **4** | **User 360 & Frank de Matías** | Dashboards Web & Connected Sheets | **20 métricas de ciclo de vida** | [4. User 360 & Frank.md](./4.%20User%20360%20&%20Frank.md) |
| **5** | **All-Map (Mapster)** | Herramienta Geoespacial BigQuery | **10 métricas de cobertura y tiendas** | [5. All-Map (Mapster).md](./5.%20All-Map%20(Mapster).md) |

---

## 1. Mapeo Resumen: OKRs Mensual (`Update - OKRs Monthly 26`)
Es el reporte maestro que consolida **todas las métricas del Glosario de Métricas**. Sus hojas principales son:

- **`0 - Orders`**: 22 métricas (IDs 1 al 308)
- **`0 - Orders / 16 - Analitycs`**: 2 métricas (IDs 52 al 65)
- **`0 - Orders / 4 - Users`**: 1 métricas (IDs 58 al 58)
- **`1 - OPS Data`**: 76 métricas (IDs 187 al 262)
- **`13 - Fill In`**: 3 métricas (IDs 43 al 45)
- **`14 - UF Data`**: 14 métricas (IDs 14 al 61)
- **`15 - MAUs Coverage`**: 3 métricas (IDs 78 al 80)
- **`16 - Analitycs`**: 42 métricas (IDs 34 al 303)
- **`19 - Promo`**: 1 métricas (IDs 33 al 33)
- **`21 - Double Ya Data`**: 26 métricas (IDs 18 al 64)
- **`4 - Users / Growth Tracker`**: 85 métricas (IDs 66 al 153)
- **`5 - Supply Chain`**: 6 métricas (IDs 177 al 182)
- **`5 - Supply Chain / AQS`**: 25 métricas (IDs 154 al 186)
- **`9 - AQS / 14 - UF Data`**: 2 métricas (IDs 47 al 158)

*(Para ver la lista completa con fórmulas, tipos y archivos SQL, consultar [1. OKRs Mensual.md](./1.%20OKRs%20Mensual.md)).*

---

## 2. Relación Cruzada con el Glosario de Métricas

Toda métrica presente en los reportes anteriores está indexada unívocamente en:
- **Catálogo de Métricas por Capítulo:** `PeYa Market/3. Querys SQL/4. Glosario/1. Glosario de Métricas/GLOSARIO_METRICAS_OKRS.md`
- **Base CSV Estructurada:** `PeYa Market/3. Querys SQL/4. Glosario/1. Glosario de Métricas/Glosario general de métricas - Performance.csv`
- **Fichas Unitarias SQL:** Subcarpetas `1. Demand Stimulation/`, `2. Usuarios/`, `3. Assortment...`, `4. Operational Excellence/`, etc.

// ============================================================
// SPATIAL PERFORMANCE — STORE INTELLIGENCE PLATFORM
// Matías Sebastián Cagliero Lomazzi
// Google Apps Script (V8 Engine) — BigQuery & Connected Sheets
// ============================================================

/**
 * Matías Sebastián Cagliero Lomazzi <matias.cagliero@pedidosya.com>
 */
const CAGLIERO_LOMAZZI_ENGINE_META = {
  name: 'Matias Sebastian Cagliero Lomazzi',
  version: '2.1.0-msc'
};

const SCRIPT_VERSION = CAGLIERO_LOMAZZI_ENGINE_META.version;

// ============================================================
// CONFIGURACIÓN MAESTRA DE GOOGLE SHEETS
// ============================================================
const WHS_SPREADSHEET_ID    = '1DXcZswpGQsbXcj5RXBALAogLrs32d_rtcxpRb17nROk';
const WHS_DATA_SHEET_NAME   = '1. WHS data';
const WHS_ORDERS_SHEET_NAME = '2. WHS orders';
const WHS_RINGS_SHEET_NAME  = '3. Rings Data';

// Caché en memoria para respuestas ultra veloces — Optimizado por Matías Sebastián Cagliero Lomazzi
let _cachedWhsRecords = null;
let _cachedWhsOrdersRecords = null;
let _cachedWhsRingsRecords = null;

// ============================================================
// CONTROL DE ACCESO & ROUTING (doGet)
// ============================================================

/**
 * Validador de Acceso Administrativo
 * @author Matías Sebastián Cagliero Lomazzi
 */
function isMatiasAdminUser() {
  try {
    const active = (Session.getActiveUser().getEmail() || '').toLowerCase().trim();
    if (active === 'matias.cagliero@pedidosya.com') {
      return true;
    }
    const effective = (Session.getEffectiveUser().getEmail() || '').toLowerCase().trim();
    if (effective === 'matias.cagliero@pedidosya.com') {
      return true;
    }
  } catch (err) {}
  return false;
}

function doGet(e) {
  const page = (e && e.parameter && e.parameter.page) ? e.parameter.page.toLowerCase() : 'explorer';
  const isAdmin = isMatiasAdminUser();
  const userEmail = (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail() || '').toLowerCase().trim();

  // Registrar acceso de visualización de página en la auditoría
  try {
    logMapsterTelemetry({
      accion: 'Vista Página',
      pagina: page,
      detalles: 'Carga inicial doGet',
      bytes_bq: 0
    });
  } catch(err) {}

  const isDebugMode = false;

  // Página 4: Analytics y Auditoría (Solo para matias.cagliero@pedidosya.com)
  if (page === 'analytics') {
    if (!isAdmin) {
      return HtmlService.createHtmlOutput(
        '<div style="font-family:\'Outfit\',sans-serif; padding:50px 20px; text-align:center; color:#0f172a;">' +
        '<div style="display:inline-block; background:#fee2e2; border:1px solid #ef4444; border-radius:12px; padding:24px 32px; max-width:480px;">' +
        '<h2 style="color:#dc2626; margin-bottom:8px; font-size:18px;">[403] Acceso Restringido</h2>' +
        '<p style="color:#475569; font-size:12.5px; line-height:1.5;">Esta página está reservada exclusivamente para el administrador (<b>matias.cagliero@pedidosya.com</b>).</p>' +
        '</div>' +
        '</div>'
      ).setTitle('Acceso Restringido — All-Map');
    }
    const template = HtmlService.createTemplateFromFile('4. Analytics');
    template.scriptUrl = ScriptApp.getService().getUrl();
    template.activePage = 'analytics';
    template.scriptVersion = SCRIPT_VERSION;
    template.isAdmin = isAdmin;
    template.userEmail = userEmail;
    return template.evaluate()
      .setTitle('Analytics & Auditoría — All-Map')
      .addMetaTag('viewport', 'width=device-width, initial-scale=1.0')
      .setXFrameOptionsMode(HtmlService.XFrameOptionsMode.ALLOWALL);
  }

  let templateName = '1. StoreExplorer';
  let pageTitle = 'Store Explorer — All-Map';
  let activePage = 'explorer';
  
  if (page === 'benchmark') {
    if (!isAdmin) {
      templateName = '1. StoreExplorer';
      pageTitle = 'Store Explorer — All-Map';
      activePage = 'explorer';
    } else {
      templateName = '2. TotalBenchmark';
      pageTitle = 'Benchmark Tiendas — All-Map';
      activePage = 'benchmark';
    }
  } else if (page === 'optimizer' || page === 'expansion' || page === 'zonas') {
    templateName = '3. OptimizadorZonas';
    pageTitle = 'Optimización Logística & Rebalanceo — All-Map';
    activePage = 'optimizer';
  }

  let preloadedInitialData = 'null';
  if (templateName === '1. StoreExplorer' || templateName === '3. OptimizadorZonas') {
    try {
      const initData = getStoreExplorerInitialData();
      if (initData) {
        preloadedInitialData = JSON.stringify(initData).replace(/<\/script/gi, '<\\/script');
      }
    } catch(err) {
      console.warn('[doGet] Error pre-cargando initialData:', err.message);
    }
  }

  // Carga ultra-segura de plantilla con tolerancia a nombres de archivo en Apps Script
  let template = null;
  const candidateTemplates = [
    templateName,
    templateName.replace(/\.html$/i, ''),
    templateName + '.html',
    templateName.replace(/^[0-9]+\.\s*/, ''),
    templateName.replace(/^[0-9]+\.\s*/, '') + '.html',
    '3. OptimizadorZonas',
    '3. OptimizadorZonas.html',
    'OptimizadorZonas',
    'OptimizadorZonas.html'
  ];

  for (let c of candidateTemplates) {
    try {
      template = HtmlService.createTemplateFromFile(c);
      if (template) break;
    } catch(e) {}
  }

  if (!template) {
    template = HtmlService.createTemplateFromFile('1. StoreExplorer');
  }

  template.scriptUrl = ScriptApp.getService().getUrl();
  template.activePage = activePage;
  template.scriptVersion = SCRIPT_VERSION;
  template.isAdmin = isAdmin;
  template.userEmail = userEmail;
  template.preloadedInitialData = preloadedInitialData;
  template.isDebugMode = isDebugMode;

  return template.evaluate()
    .setTitle(pageTitle)
    .addMetaTag('viewport', 'width=device-width, initial-scale=1.0')
    .setXFrameOptionsMode(HtmlService.XFrameOptionsMode.ALLOWALL);
}

/**
 * Devuelve la URL absoluta del Web App desplegado en Apps Script
 */
function getServiceUrl() {
  return ScriptApp.getService().getUrl() || '';
}

// ============================================================
// HELPER: Inclusión de plantillas HTML
// ============================================================
function include(filename, data) {
  const cleanName = filename.replace(/\.html$/i, '');
  const candidates = [
    filename,
    cleanName,
    filename + '.html',
    cleanName + '.html',
    cleanName + '.html.html',
    cleanName.replace(/\s+/g, ''),
    cleanName.replace(/\s+/g, '_'),
    cleanName.replace(/^1\.[0-9]+\s*/, ''),
    cleanName.replace(/^1\.[0-9]+[_\s]*/, '') + '.html',
    'StoreExplorer_scripts',
    '1.2_StoreExplorer_scripts'
  ];

  let chosenCandidate = null;
  for (let i = 0; i < candidates.length; i++) {
    try {
      if (HtmlService.createHtmlOutputFromFile(candidates[i])) {
        chosenCandidate = candidates[i];
        break;
      }
    } catch(e) {}
  }

  if (!chosenCandidate) {
    console.error(`[include] No se pudo encontrar el archivo de plantilla: "${filename}"`);
    return `<script>
      (function() {
        var c = document.getElementById('live-debug-content');
        if (c) {
          var d = document.createElement('div');
          d.style.color = '#ef4444';
          d.style.fontWeight = 'bold';
          d.textContent = '[ERROR CRÍTICO SERVER] No se pudo encontrar el archivo "${filename}" en el proyecto de Apps Script. Revisa que exista un archivo HTML con ese nombre exacto.';
          c.appendChild(d);
        }
      })();
    </script>`;
  }

  try {
    if (data && Object.keys(data).length > 0) {
      const template = HtmlService.createTemplateFromFile(chosenCandidate);
      Object.keys(data).forEach(function(key) {
        template[key] = data[key];
      });
      return template.evaluate().getContent();
    } else {
      // Inclusión directa y cruda sin preprocesamiento de plantillas (Zero corrupción de JS)
      return HtmlService.createHtmlOutputFromFile(chosenCandidate).getContent();
    }
  } catch(errEval) {
    console.error(`[include] Error cargando "${filename}":`, errEval.message);
    return `<script>
      (function() {
        var c = document.getElementById('live-debug-content');
        if (c) {
          var d = document.createElement('div');
          d.style.color = '#ef4444';
          d.style.fontWeight = 'bold';
          d.textContent = '[ERROR EVALUACION SERVER] Fallo al cargar "${filename}": ${errEval.message.replace(/'/g, "\\'")}';
          c.appendChild(d);
        }
      })();
    </script>`;
  }
}

/**
 * Normaliza cualquier formato de fecha a 'YYYY-MM-DD'
 */
function normalizeDateStr(val) {
  if (!val) return '';
  if (val instanceof Date) {
    if (isNaN(val.getTime())) return '';
    const y = val.getFullYear();
    const m = String(val.getMonth() + 1).padStart(2, '0');
    const d = String(val.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }
  const s = String(val).trim();
  if (/^\d{4}-\d{1,2}-\d{1,2}/.test(s)) {
    const parts = s.split('T')[0].split('-');
    return `${parts[0]}-${parts[1].padStart(2, '0')}-${parts[2].padStart(2, '0')}`;
  }
  if (/^\d{1,2}\/\d{1,2}\/\d{4}/.test(s)) {
    const parts = s.split('/');
    const p1 = parseInt(parts[0], 10);
    const p2 = parseInt(parts[1], 10);
    const yr = parseInt(parts[2], 10);
    let mo = p1;
    let da = p2;
    if (p1 > 12) { da = p1; mo = p2; }
    return `${yr}-${String(mo).padStart(2, '0')}-${String(da).padStart(2, '0')}`;
  }
  const parsed = new Date(s);
  if (!isNaN(parsed.getTime())) {
    const y = parsed.getFullYear();
    const m = String(parsed.getMonth() + 1).padStart(2, '0');
    const d = String(parsed.getDate()).padStart(2, '0');
    return `${y}-${m}-${d}`;
  }
  return s;
}

/**
 * Normaliza números decimales soportando coma o punto
 */
function parseCoordinate(val) {
  if (val === null || val === undefined || val === '') return null;
  if (typeof val === 'number') return isNaN(val) ? null : val;
  const cleaned = String(val).trim().replace(',', '.');
  const num = parseFloat(cleaned);
  return isNaN(num) ? null : num;
}

/**
 * Determina si una hoja es de tipo DATASOURCE (Connected Sheet de BigQuery).
 * En estas hojas, métodos como s.getLastRow(), s.getRange() o s.getDataRange()
 * lanzan la excepción 'The action is not supported for DATASOURCE sheet'.
 */
function isSheetDataSource(sheet) {
  if (!sheet) return false;
  try {
    if (typeof SpreadsheetApp !== 'undefined' && SpreadsheetApp.SheetType && sheet.getType) {
      if (sheet.getType() === SpreadsheetApp.SheetType.DATASOURCE) return true;
    }
  } catch(e) {}
  try {
    if (sheet.asDataSourceSheet && sheet.asDataSourceSheet() !== null) return true;
  } catch(e) {}
  return false;
}

// ============================================================
// MEMORIA CACHÉ EN SERVIDOR (RAM DEL CONTENEDOR APPS SCRIPT)
// ============================================================
var SERVER_CACHE_INITIAL_DATA = null;
var SERVER_CACHE_TIMESTAMP = 0;
var SERVER_CACHE_TTL_MS = 25 * 60 * 1000; // 25 minutos de retención en RAM

var SERVER_SHEET_VALUES_CACHE = {};
var SERVER_SHEET_CACHE_TIME = {};

/**
 * Lee valores de cualquier hoja (GRID o DATASOURCE) de forma 100% segura con caché en RAM.
 * Para hojas DATASOURCE o si Sheets API está disponible, utiliza Sheets.Spreadsheets.Values.get
 * que lee los datos cacheados de BigQuery sin lanzar excepciones de DATASOURCE.
 */
function safeGetSheetValues(spreadsheetId, sheetName, range) {
  const targetRange = range || 'A:ZZ';
  const cacheKey = `${spreadsheetId}__${sheetName}__${targetRange}`;
  const now = Date.now();

  // Si está en memoria y tiene menos de 25 minutos, devolver al instante (0 ms)
  if (SERVER_SHEET_VALUES_CACHE[cacheKey] && (now - (SERVER_SHEET_CACHE_TIME[cacheKey] || 0) < SERVER_CACHE_TTL_MS)) {
    return SERVER_SHEET_VALUES_CACHE[cacheKey];
  }

  let values = null;

  // 1. Intentar con Sheets API v4 (funciona tanto en hojas normales como en Connected Sheets)
  try {
    if (typeof Sheets !== 'undefined' && Sheets.Spreadsheets && Sheets.Spreadsheets.Values) {
      const resp = Sheets.Spreadsheets.Values.get(spreadsheetId, `'${sheetName}'!${targetRange}`);
      if (resp && resp.values && resp.values.length > 0) {
        values = resp.values;
      }
    }
  } catch(e) {}

  // 2. Si falló Sheets API, usar SpreadsheetApp SOLO si no es DATASOURCE sheet
  if (!values) {
    try {
      const ss = SpreadsheetApp.openById(spreadsheetId);
      const s = ss.getSheetByName(sheetName);
      if (s && !isSheetDataSource(s)) {
        values = s.getDataRange().getValues();
      }
    } catch(e) {}
  }

  if (values && values.length > 0) {
    SERVER_SHEET_VALUES_CACHE[cacheKey] = values;
    SERVER_SHEET_CACHE_TIME[cacheKey] = now;
  }

  return values;
}

// ============================================================
// 1. EXTRACTOR: "1. WHS data" (Catálogo Maestro & Shapes GeoJSON)
// ============================================================
function fetchWhsDataFromSheetsApi() {
  let values = null;
  let chosenSheetName = WHS_DATA_SHEET_NAME;

  const candidateNames = [
    WHS_DATA_SHEET_NAME,
    'Conection - WHS data nuevo',
    '1. WHS data2',
    'Conection - WHS data',
    'WHS data'
  ];

  // Probar de forma segura cada candidata (soporta tanto hojas normales como Connected Sheets)
  for (let cName of candidateNames) {
    const vals = safeGetSheetValues(WHS_SPREADSHEET_ID, cName, 'A:ZZ');
    if (vals && vals.length > 15) {
      values = vals;
      chosenSheetName = cName;
      break;
    }
    if (cName === WHS_DATA_SHEET_NAME && vals && vals.length > 1 && !values) {
      values = vals;
    }
  }

  // Si aún no encontramos datos con > 15 filas, escanear hojas normales que contengan 'whs' o 'data'
  if (!values || values.length <= 15) {
    try {
      const activeSs = SpreadsheetApp.getActiveSpreadsheet();
      if (activeSs) {
        for (let cName of candidateNames) {
          const s = activeSs.getSheetByName(cName);
          if (s && !isSheetDataSource(s)) {
            const lr = s.getLastRow();
            if (lr > 15) {
              values = s.getDataRange().getValues();
              chosenSheetName = s.getName();
              break;
            }
          }
        }
      }
    } catch(eActive) {}
  }

  if (!values || values.length <= 15) {
    try {
      const ss = SpreadsheetApp.openById(WHS_SPREADSHEET_ID);
      const allSheets = ss.getSheets();
      for (let s of allSheets) {
        if (isSheetDataSource(s)) continue; // Evitar excepción 'The action is not supported for DATASOURCE sheet'
        const n = s.getName().toLowerCase();
        if ((n.includes('whs') || n.includes('data')) && !n.includes('order') && !n.includes('registro') && !n.includes('pivot')) {
          const lr = s.getLastRow();
          if (lr > 15) {
            values = s.getDataRange().getValues();
            chosenSheetName = s.getName();
            break;
          }
        }
      }
    } catch(e) {}
  }

  if (!values || values.length < 2) return [];

  // 3. Localizar fila de encabezados en las primeras 6 filas
  let headerRowIndex = 0;
  for (let r = 0; r < Math.min(6, values.length); r++) {
    const rowStrings = values[r].map(c => String(c || '').toLowerCase().trim());
    if (rowStrings.some(h => h.includes('warehouse_id') || h.includes('warehouse_name') || h.includes('whs_id') || h.includes('store_id'))) {
      headerRowIndex = r;
      break;
    }
  }

  const rawHeaders = values[headerRowIndex].map(h => String(h || '').trim());
  const headers = rawHeaders.map(h => h.toLowerCase().replace(/[^a-z0-9_]/g, ''));

  // Helper flexible de columnas por alias
  const getCol = (row, ...aliases) => {
    for (const alias of aliases) {
      const cleanTarget = alias.toLowerCase().replace(/[^a-z0-9_]/g, '');
      let idx = headers.indexOf(cleanTarget);
      if (idx < 0) {
        idx = headers.findIndex(h => h === cleanTarget || h.endsWith('_' + cleanTarget) || h.endsWith('.' + cleanTarget));
      }
      if (idx >= 0 && row[idx] !== undefined && row[idx] !== null && String(row[idx]).trim() !== '') {
        return row[idx];
      }
    }
    return null;
  };

  const warehouseGroups = new Map();

  for (let i = headerRowIndex + 1; i < values.length; i++) {
    const row = values[i];
    const whId = getCol(row, 'warehouse_id', 'whs_id', 'wh_id', 'id', 'store_id', 'local_id');
    if (!whId || String(whId).trim() === '') continue;

    let normDate = normalizeDateStr(getCol(row, 'month_date', 'month', 'mes', 'fecha', 'date'));
    if (!normDate || !/^\d{4}-\d{2}/.test(normDate)) {
      normDate = '2026-09-01'; // Default si viene vacío o texto no fecha
    }
    const normWhId = String(whId).trim();
    const groupKey = `${normDate}__${normWhId}`;

    // Datos del partner de esta fila
    const partnerId = String(getCol(row, 'partner_id', 'vendor_id', 'vendor_code', 'id_partner') || '').trim();
    const partnerName = String(getCol(row, 'partner_name', 'vendor_name', 'nombre_partner') || '').trim();
    const businessType = String(getCol(row, 'business_type', 'business_name', 'vertical') || '').trim();
    const hurrierVertical = String(getCol(row, 'hurrier_vertical_type', 'vertical_type') || '').trim();
    const rankVal = parseInt(getCol(row, 'partner_rank', 'rank'), 10) || 1;
    const isMainPartner = Boolean(
      getCol(row, 'is_main_partner') === true || 
      String(getCol(row, 'is_main_partner')).toLowerCase() === 'true' || 
      rankVal === 1
    );
    const partnerOrders = parseInt(getCol(row, 'partner_monthly_orders', 'monthly_orders', 'orders'), 10) || 0;
    const isPartnerActive = Boolean(
      getCol(row, 'is_partner_active') === true || 
      String(getCol(row, 'is_partner_active')).toLowerCase() === 'true' || 
      partnerOrders > 0
    );
    const partnerCoverageKm2 = parseCoordinate(getCol(row, 'coverage_area_km2', 'area_km2', 'area', 'coverage_area')) || 0;

    let partnerGeojson = null;
    const geojsonRaw = getCol(row, 'shape_geojson', 'geojson', 'partner_shape', 'shape', 'polygon');
    if (geojsonRaw && typeof geojsonRaw === 'string') {
      const trimmed = geojsonRaw.trim();
      if (trimmed.startsWith('{')) {
        try { partnerGeojson = JSON.parse(trimmed); } catch(e) {}
      }
    } else if (geojsonRaw && typeof geojsonRaw === 'object') {
      partnerGeojson = geojsonRaw;
    }

    const sameShapeRaw = getCol(row, 'same_shape_as_main', 'mismo_shape');
    const isSameShape = Boolean(
      sameShapeRaw === true || 
      String(sameShapeRaw).toLowerCase() === 'true' ||
      String(sameShapeRaw) === '1'
    );

    const partnerItem = {
      partner_id: partnerId,
      partner_name: partnerName,
      business_type: businessType,
      hurrier_vertical_type: hurrierVertical,
      is_main: isMainPartner,
      is_partner_active: isPartnerActive,
      monthly_orders: partnerOrders,
      coverage_area_km2: partnerCoverageKm2,
      shape_geojson: partnerGeojson,
      geojson: partnerGeojson,
      same_shape_as_main: isSameShape
    };

    if (!warehouseGroups.has(groupKey)) {
      let countryRaw = String(getCol(row, 'country', 'country_name', 'pais') || '').trim();
      let countryCode = String(getCol(row, 'country_code', 'code_country', 'iso') || '').trim().toLowerCase();

      // Inferencia de país si la columna está vacía
      if (!countryRaw) {
        const mapCC = { 'ar': 'Argentina', 'cl': 'Chile', 'pe': 'Peru', 'uy': 'Uruguay', 'ec': 'Ecuador', 'do': 'Dominican Republic', 'pa': 'Panama', 'gt': 'Guatemala', 'sv': 'El Salvador', 'hn': 'Honduras', 'ni': 'Nicaragua', 'py': 'Paraguay', 'bo': 'Bolivia' };
        countryRaw = mapCC[countryCode] || '';
        if (!countryRaw) {
          const prefix = normWhId.slice(0, 2).toLowerCase();
          countryRaw = mapCC[prefix] || 'General';
          if (!countryCode) countryCode = prefix;
        }
      }

      const countryLower = countryRaw.toLowerCase();
      if (countryLower === 'desconocido' || countryLower === 'costa rica' || countryLower === 'cr') {
        continue;
      }

      const totalWhsOrders = parseInt(getCol(row, 'total_whs_monthly_orders', 'total_orders'), 10) || partnerOrders;
      const isStoreActiveVal = getCol(row, 'is_store_active', 'is_active', 'activo');
      const isStoreActive = Boolean(
        isStoreActiveVal === true || 
        String(isStoreActiveVal).toLowerCase() === 'true' || 
        totalWhsOrders > 0
      );

      let latCoord = parseCoordinate(getCol(row, 'store_lat', 'latitude', 'lat', 'latitud', 'y'));
      let lngCoord = parseCoordinate(getCol(row, 'store_lng', 'longitude', 'lng', 'longitud', 'x'));
      let cLat = parseCoordinate(getCol(row, 'centroid_lat', 'store_lat', 'lat'));
      let cLng = parseCoordinate(getCol(row, 'centroid_lng', 'store_lng', 'lng'));

      // Si lat/lng están vacías en la fila pero hay polígono GeoJSON, calcular centroide del polígono
      if ((latCoord === null || lngCoord === null) && partnerGeojson) {
        try {
          const polyCoords = extractPolygonCoordinates(partnerGeojson);
          if (polyCoords && polyCoords.length > 0) {
            let sLat = 0, sLng = 0;
            polyCoords.forEach(p => { sLat += p.lat; sLng += p.lng; });
            latCoord = Number((sLat / polyCoords.length).toFixed(6));
            lngCoord = Number((sLng / polyCoords.length).toFixed(6));
            cLat = latCoord;
            cLng = lngCoord;
          }
        } catch(e) {}
      }

      warehouseGroups.set(groupKey, {
        month_date: normDate,
        warehouse_id: normWhId,
        warehouse_name: String(getCol(row, 'warehouse_name', 'whs_name', 'name', 'store_name') || whId).trim(),
        fecha_apertura: normalizeDateStr(getCol(row, 'fecha_apertura', 'apertura')),
        fecha_cierre: normalizeDateStr(getCol(row, 'fecha_cierre', 'cierre')),
        country: countryRaw,
        country_code: countryCode,
        country_id: Number(getCol(row, 'country_id')) || null,
        city: String(getCol(row, 'city', 'ciudad', 'city_name') || countryRaw || 'General').trim(),
        neighborhood: String(getCol(row, 'neighborhood', 'barrio', 'zona') || getCol(row, 'city') || 'Centro').trim(),
        lat: latCoord !== null ? latCoord : cLat,
        lng: lngCoord !== null ? lngCoord : cLng,
        is_active: isStoreActive,
        main_partner_id: isMainPartner ? partnerId : '',
        main_partner_name: isMainPartner ? partnerName : '',
        main_partner_orders: isMainPartner ? partnerOrders : 0,
        monthly_orders: totalWhsOrders,
        coverage_area_km2: isMainPartner ? partnerCoverageKm2 : 0,
        centroid_lat: cLat,
        centroid_lng: cLng,
        geojson: isMainPartner ? partnerGeojson : null,
        partners_detail: partnerId ? [partnerItem] : []
      });
    } else {
      const wh = warehouseGroups.get(groupKey);
      if (partnerId) {
        wh.partners_detail.push(partnerItem);
      }
      if (isMainPartner) {
        wh.main_partner_id = partnerId;
        wh.main_partner_name = partnerName;
        wh.main_partner_orders = partnerOrders;
        if (partnerGeojson) wh.geojson = partnerGeojson;
        if (partnerCoverageKm2) wh.coverage_area_km2 = partnerCoverageKm2;
      } else if (!wh.geojson && partnerGeojson) {
        wh.geojson = partnerGeojson;
        if (partnerCoverageKm2 && !wh.coverage_area_km2) wh.coverage_area_km2 = partnerCoverageKm2;
      }
    }
  }

  const result = Array.from(warehouseGroups.values());
  result.forEach(w => {
    if (!w.geojson && w.partners_detail && w.partners_detail.length > 0) {
      const pShape = w.partners_detail.find(p => p.shape_geojson || p.geojson);
      if (pShape) {
        w.geojson = pShape.shape_geojson || pShape.geojson;
        if (!w.coverage_area_km2 && pShape.coverage_area_km2) w.coverage_area_km2 = pShape.coverage_area_km2;
      }
    }
    if (w.partners_detail && w.partners_detail.length > 0) {
      w.all_partners_display = w.partners_detail.map(p => {
        const idTag = p.partner_id ? ` [ID: ${p.partner_id}${p.is_main ? ' - Principal' : ''}]` : '';
        const orderTag = p.monthly_orders ? ` (${p.monthly_orders.toLocaleString('es-AR')} órd.)` : '';
        const sameShapeTag = p.same_shape_as_main ? ' (mismo shape)' : '';
        return `${p.partner_name || p.business_type}${idTag}${orderTag}${sameShapeTag}`;
      }).join(' | ');
      w.total_enabled_partners = w.partners_detail.length;
      w.active_partners_in_month = w.partners_detail.filter(p => p.is_partner_active).length;
    }
  });

  return result;
}

// ============================================================
// 2. EXTRACTOR: "2. WHS orders" (Métricas 360° por WHS)
// ============================================================
function fetchWhsOrdersFromSheetsApi() {
  let values = safeGetSheetValues(WHS_SPREADSHEET_ID, WHS_ORDERS_SHEET_NAME, 'A:ZZ');

  if (!values || values.length <= 1) {
    try {
      const ss = SpreadsheetApp.openById(WHS_SPREADSHEET_ID);
      const allSheets = ss.getSheets();
      for (let s of allSheets) {
        if (isSheetDataSource(s)) continue;
        if (s.getName().toLowerCase().includes('order')) {
          const lr = s.getLastRow();
          if (lr > 1) {
            values = s.getDataRange().getValues();
            break;
          }
        }
      }
    } catch (err) {
      console.error('[SpreadsheetApp] Error leyendo 2. WHS orders:', err.message);
    }
  }

  if (!values || values.length < 2) return [];

  let headerRowIndex = 0;
  for (let r = 0; r < Math.min(5, values.length); r++) {
    const rowStrings = values[r].map(c => String(c || '').toLowerCase().trim());
    if (rowStrings.includes('warehouse_id') || rowStrings.includes('total_orders')) {
      headerRowIndex = r;
      break;
    }
  }

  const headers = values[headerRowIndex].map(h => String(h || '').trim().toLowerCase());
  const getCol = (row, ...aliases) => {
    for (const alias of aliases) {
      const target = String(alias || '').toLowerCase();
      let idx = headers.indexOf(target);
      if (idx < 0) {
        idx = headers.findIndex(h => h === target || h.endsWith('.' + target) || h.replace(/[^a-z0-9_]/g, '') === target.replace(/[^a-z0-9_]/g, ''));
      }
      if (idx >= 0 && row[idx] !== undefined && row[idx] !== null && String(row[idx]).trim() !== '') {
        return row[idx];
      }
    }
    return null;
  };

  const records = [];
  for (let i = headerRowIndex + 1; i < values.length; i++) {
    const row = values[i];
    const whId = getCol(row, 'warehouse_id');
    if (!whId) continue;

    let countryRaw = String(getCol(row, 'country') || '').trim();
    let countryLower = countryRaw.toLowerCase();
    
    // Si el país viene vacío o 'Desconocido' (habitual en locales cerrados), inferir país por prefijo para no perder órdenes
    if (!countryRaw || countryLower === 'desconocido') {
      const wIdUp = String(whId).toUpperCase();
      const wNameUp = String(getCol(row, 'warehouse_name') || '').toUpperCase();
      const checkStr = wNameUp || wIdUp;

      if (checkStr.startsWith('AR_') || checkStr.startsWith('ARG_')) countryRaw = 'Argentina';
      else if (checkStr.startsWith('CH_') || checkStr.startsWith('CL_') || checkStr.startsWith('CHI_')) countryRaw = 'Chile';
      else if (checkStr.startsWith('UY_') || checkStr.startsWith('URU_')) countryRaw = 'Uruguay';
      else if (checkStr.startsWith('PE_') || checkStr.startsWith('PER_')) countryRaw = 'Perú';
      else if (checkStr.startsWith('PA_') || checkStr.startsWith('PAN_')) countryRaw = 'Panamá';
      else if (checkStr.startsWith('EC_') || checkStr.startsWith('ECU_')) countryRaw = 'Ecuador';
      else if (checkStr.startsWith('BO_') || checkStr.startsWith('BOL_')) countryRaw = 'Bolivia';
      else if (checkStr.startsWith('PY_') || checkStr.startsWith('PAR_')) countryRaw = 'Paraguay';
      else if (checkStr.startsWith('RD_') || checkStr.startsWith('DO_') || checkStr.startsWith('REP_')) countryRaw = 'República Dominicana';
      else if (checkStr.startsWith('GT_') || checkStr.startsWith('GUA_')) countryRaw = 'Guatemala';
      else if (checkStr.startsWith('SV_') || checkStr.startsWith('SLV_')) countryRaw = 'El Salvador';
      else if (checkStr.startsWith('HN_') || checkStr.startsWith('HND_')) countryRaw = 'Honduras';
      else if (checkStr.startsWith('NI_') || checkStr.startsWith('NIC_')) countryRaw = 'Nicaragua';
      else countryRaw = 'Otros';
      countryLower = countryRaw.toLowerCase();
    }

    if (countryLower === 'costa rica' || countryLower === 'cr') {
      continue; // Excluir únicamente Costa Rica
    }

    records.push({
      month_date: normalizeDateStr(getCol(row, 'month_date')),
      warehouse_id: String(whId).trim(),
      warehouse_name: String(getCol(row, 'warehouse_name') || whId).trim(),
      country: countryRaw,
      city: String(getCol(row, 'city') || '').trim(),

      // Bloque 1: Transaccionales
      total_orders: Number(getCol(row, 'total_orders')) || 0,
      total_orders_fact_orders_all_status: Number(getCol(row, 'total_orders_fact_orders_all_status')) || Number(getCol(row, 'total_orders')) || 0,
      total_units_sold: Number(getCol(row, 'total_units_sold')) || 0,
      total_net_sales: parseCoordinate(getCol(row, 'total_net_sales')) || 0,
      afv_aov_amount: parseCoordinate(getCol(row, 'afv_aov_amount')) || 0,
      basket_size_units: parseCoordinate(getCol(row, 'basket_size_units')) || 0,
      total_discounts: parseCoordinate(getCol(row, 'total_discounts')) || 0,
      discount_intensity_pct: parseCoordinate(getCol(row, 'discount_intensity_pct')) || 0,
      uf_orders: Number(getCol(row, 'uf_orders')) || 0,
      uf_orders_share_pct: parseCoordinate(getCol(row, 'uf_orders_share_pct')) || 0,

      // Bloque 2: Usuarios
      peya_users: Number(getCol(row, 'peya_users', 'peya_maus', 'platform_maus', 'platform_users', 'usuarios_pedidosya', 'platform_maus_coverage')) || 0,
      covered_maus: Number(getCol(row, 'covered_maus', 'covered_users', 'Covered_MAUs', 'covered_users_count', 'customers_cubiertos', 'dmart_maus_cubiertos', 'platform_maus_coverage', 'usuarios_cubiertos', 'covered_customers')) || 0,
      dmart_users: Number(getCol(row, 'dmart_users', 'dmart_maus')) || 0,
      in_zone_orders: Number(getCol(row, 'in_zone_orders', 'orders_resident_users', 'orders_in_zone', 'orders_inside_coverage')) || 0,
      out_zone_orders: Number(getCol(row, 'out_zone_orders', 'orders_commuter_users', 'orders_out_zone', 'orders_outside_coverage')) || 0,
      in_zone_users: Number(getCol(row, 'in_zone_users', 'resident_users', 'users_in_zone', 'dmart_users_in_zone')) || 0,
      out_zone_users: Number(getCol(row, 'out_zone_users', 'commuter_users', 'users_out_zone', 'dmart_users_out_zone')) || 0,
      penetration_pct: parseCoordinate(getCol(row, 'penetration_pct')) || 0,
      monthly_frequency: parseCoordinate(getCol(row, 'monthly_frequency')) || 0,
      uf_users: Number(getCol(row, 'uf_users')) || 0,
      uf_users_penetration_pct: parseCoordinate(getCol(row, 'uf_users_penetration_pct')) || 0,
      core_users: Number(getCol(row, 'core_users')) || 0,
      core_users_pct: parseCoordinate(getCol(row, 'core_users_pct')) || 0,
      high_income_users: Number(getCol(row, 'high_income_users')) || 0,
      high_income_users_pct: parseCoordinate(getCol(row, 'high_income_users_pct')) || 0,

      // Bloque 3: Operativas
      seamless_orders: Number(getCol(row, 'seamless_orders')) || 0,
      seamless_delivery_pct: parseCoordinate(getCol(row, 'seamless_delivery_pct')) || 0,
      fail_rate: Number(getCol(row, 'fail_rate')) || 0,
      fail_rate_pct: parseCoordinate(getCol(row, 'fail_rate_pct')) || 0,
      forced_pre_orders: Number(getCol(row, 'forced_pre_orders')) || 0,
      forced_pre_orders_pct: parseCoordinate(getCol(row, 'forced_pre_orders_pct')) || 0,
      modified_orders: Number(getCol(row, 'modified_orders')) || 0,
      modified_orders_pct: parseCoordinate(getCol(row, 'modified_orders_pct')) || 0,
      session_orders: Number(getCol(row, 'session_orders')) || 0,
      session_orders_pct: parseCoordinate(getCol(row, 'session_orders_pct')) || 0,
      slow_orders: Number(getCol(row, 'slow_orders')) || 0,
      slow_orders_pct: parseCoordinate(getCol(row, 'slow_orders_pct')) || 0,
      order_late: Number(getCol(row, 'order_late')) || 0,
      order_late_pct: parseCoordinate(getCol(row, 'order_late_pct')) || 0,
      assignment_time: parseCoordinate(getCol(row, 'assignment_time')) || 0,
      picking_time: parseCoordinate(getCol(row, 'picking_time')) || 0,
      picker_shift_confirmed_orders: Number(getCol(row, 'picker_shift_confirmed_orders')) || 0,
      assignment_time_over_6min: Number(getCol(row, 'assignment_time_over_6min')) || 0,
      assignment_time_over_6min_pct: parseCoordinate(getCol(row, 'assignment_time_over_6min_pct')) || 0,
      avg_delivery_time_min: parseCoordinate(getCol(row, 'avg_delivery_time_min')) || 0,
      order_late_10_count: Number(getCol(row, 'order_late_10_count')) || 0,
      pct_late_10: parseCoordinate(getCol(row, 'pct_late_10')) || 0,
      total_awt_rider_minutes: parseCoordinate(getCol(row, 'total_awt_rider_minutes')) || 0,
      complaint_orders: Number(getCol(row, 'complaint_orders')) || 0,
      inaccuracy_rate_pct: parseCoordinate(getCol(row, 'inaccuracy_rate_pct')) || 0
    });
  }

  return records;
}

// ============================================================
// 3. EXTRACTOR: "3. Rings Data" (Anillos y Cuadrantes Precalculados)
// ============================================================
function fetchRingsDataFromSheetsApi() {
  if (_cachedWhsRingsRecords && _cachedWhsRingsRecords.length > 0) {
    return _cachedWhsRingsRecords;
  }

  let values = safeGetSheetValues(WHS_SPREADSHEET_ID, WHS_RINGS_SHEET_NAME, 'A:ZZ');

  if (!values || values.length <= 1) {
    try {
      const ss = SpreadsheetApp.openById(WHS_SPREADSHEET_ID);
      const allSheets = ss.getSheets();
      for (let s of allSheets) {
        if (isSheetDataSource(s)) continue;
        const n = s.getName().toLowerCase();
        if (n.includes('ring') || n.includes('anillo')) {
          const lr = s.getLastRow();
          if (lr > 1) {
            values = s.getDataRange().getValues();
            break;
          }
        }
      }
    } catch(e) {}
  }

  if (!values || values.length < 2) return [];

  // Localizar fila de encabezados en las primeras 6 filas
  let headerRowIndex = 0;
  for (let r = 0; r < Math.min(6, values.length); r++) {
    const rowStrings = values[r].map(c => String(c || '').toLowerCase().trim());
    if (rowStrings.some(h => h.includes('warehouse_id') || h.includes('anillo') || h.includes('cuadrante'))) {
      headerRowIndex = r;
      break;
    }
  }

  const rawHeaders = values[headerRowIndex].map(h => String(h || '').trim());
  const headers = rawHeaders.map(h => h.toLowerCase().replace(/[^a-z0-9_]/g, ''));

  const getCol = (row, ...aliases) => {
    for (const alias of aliases) {
      const cleanTarget = alias.toLowerCase().replace(/[^a-z0-9_]/g, '');
      let idx = headers.indexOf(cleanTarget);
      if (idx < 0) {
        idx = headers.findIndex(h => h === cleanTarget || h.endsWith('_' + cleanTarget));
      }
      if (idx >= 0 && row[idx] !== undefined && row[idx] !== null && String(row[idx]).trim() !== '') {
        return row[idx];
      }
    }
    return null;
  };

  const records = [];
  for (let i = headerRowIndex + 1; i < values.length; i++) {
    const row = values[i];
    const whId = getCol(row, 'warehouse_id', 'wh_id', 'id');
    if (!whId) continue;

    const ringLabel = String(getCol(row, 'anillo', 'ring') || '').trim();
    const cuadName = String(getCol(row, 'cuadrante', 'quadrant') || '').trim();
    const cuadKey = String(getCol(row, 'cuadrante_key', 'quadrant_key') || cuadName.charAt(0) || '').toUpperCase().trim();

    records.push({
      month_date: normalizeDateStr(getCol(row, 'month_date', 'month', 'date')) || '2026-10-01',
      warehouse_id: String(whId).trim(),
      warehouse_name: String(getCol(row, 'warehouse_name', 'name') || '').trim(),
      country: String(getCol(row, 'country') || '').trim(),
      anillo_order: parseInt(getCol(row, 'anillo_order'), 10) || 1,
      anillo: ringLabel,
      ringBase: ringLabel,
      cuadrante: cuadName,
      cuadrante_key: cuadKey,
      sectorKey: cuadKey,
      sectorName: cuadName,
      covered_maus: Number(getCol(row, 'covered_maus')) || 0,
      dmart_maus_covered: Number(getCol(row, 'dmart_maus', 'dmart_maus_covered')) || 0,
      dmart_maus: Number(getCol(row, 'dmart_maus', 'dmart_maus_covered')) || 0,
      penetration_pct: parseCoordinate(getCol(row, 'penetration_pct')) || 0,
      dmart_orders: Number(getCol(row, 'orders', 'dmart_orders')) || 0,
      orders: Number(getCol(row, 'orders', 'dmart_orders')) || 0,
      frequency: parseCoordinate(getCol(row, 'frequency', 'monthly_frequency')) || 0,
      net_sales: parseCoordinate(getCol(row, 'net_sales')) || 0,
      aov: parseCoordinate(getCol(row, 'aov')) || 0,
      avg_dt_min: parseCoordinate(getCol(row, 'avg_dt_min')) || 0,
      pct_late: parseCoordinate(getCol(row, 'pct_late_10', 'pct_late')) || 0,
      mix_ring_orders_pct: parseCoordinate(getCol(row, 'mix_ring_orders_pct')) || 0,
      mix_store_orders_pct: parseCoordinate(getCol(row, 'mix_store_orders_pct')) || 0,
      total_store_orders_sheets: Number(getCol(row, 'total_store_orders_sheets')) || 0
    });
  }

  _cachedWhsRingsRecords = records;
  return records;
}

// ============================================================
// PÁGINA 1: STORE EXPLORER — ENDPOINTS
// ============================================================

function getStoreExplorerInitialData(forceRefresh) {
  const now = Date.now();
  if (!forceRefresh && SERVER_CACHE_INITIAL_DATA && (now - SERVER_CACHE_TIMESTAMP < SERVER_CACHE_TTL_MS)) {
    return SERVER_CACHE_INITIAL_DATA;
  }

  if (forceRefresh) {
    SERVER_SHEET_VALUES_CACHE = {};
    SERVER_SHEET_CACHE_TIME = {};
  }

  const sheetRecords = fetchWhsDataFromSheetsApi();
  if (!sheetRecords || sheetRecords.length === 0) {
    throw new Error('No se pudieron obtener almacenes desde Google Sheets ("1. WHS data").');
  }

  const monthNames = ['Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'];
  const rawMonths = [...new Set(sheetRecords.map(r => r.month_date).filter(Boolean))].sort().reverse();
  
  const months = rawMonths.length > 0
    ? rawMonths.map(m => {
        const parts = m.split('-');
        const y = Number(parts[0]) || 2026;
        const mo = Math.max(0, Math.min(11, (Number(parts[1]) || 1) - 1));
        return {
          month_date: m,
          month_label: `${monthNames[mo]} ${y}`
        };
      })
    : [{ month_date: '2026-09-01', month_label: 'Septiembre 2026' }];

  // Regla corporativa: El mes por defecto debe ser SIEMPRE el último mes CERRADO con datos (mes anterior al en curso)
  const currentMonthStart = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-01');
  const closedMonths = months.filter(m => m.month_date < currentMonthStart);
  const defaultMonth = (closedMonths.length > 0) ? closedMonths[0].month_date : (months[0] && months[0].month_date) || '2026-09-01';
  const whsMap = new Map();

  // Cruzar con 2. WHS orders para obtener los datos reales de usuarios, penetración y órdenes de cada tienda
  const allOrdersRecords = fetchWhsOrdersFromSheetsApi();
  const ordersByMonthAndWhs = new Map();
  const ordersByWhsMap = new Map();
  if (Array.isArray(allOrdersRecords)) {
    allOrdersRecords.forEach(o => {
      const k = `${o.month_date}__${String(o.warehouse_id).trim()}`;
      ordersByMonthAndWhs.set(k, o);
      if (o.month_date === defaultMonth) {
        ordersByWhsMap.set(String(o.warehouse_id).trim(), o);
      }
    });
  }

  // Censo espacial oficial verificado en BigQuery para locales de Uruguay
  // (Fulfillment DWH + qc_coverage_customer_location) donde qc_coverage_partner_shapes tiene shapes en NULL
  const UY_COVERED_CENSUS = {
    'carrasco': 17710,
    '286799': 17710,
    'uy_10': 17710,
    'malvin': 28729,
    'malvín': 28729,
    '286797': 28729,
    'uy_8': 28729,
    'pocitos': 71259,
    'aguada': 71259,
    '286800': 71259,
    'uy_12': 71259,
    'tres cruces': 40746,
    '286802': 40746,
    'uy_13': 40746,
    'buceo': 39974,
    '286798': 39974,
    'uy_9': 39974,
    'brazo oriental': 33999,
    '286801': 33999,
    'uy_11': 33999,
    'ciudad de la costa': 23025,
    '190119': 23025,
    'uy_5': 23025,
    'sayago': 21380,
    'colon': 21380,
    'colón': 21380,
    '286795': 21380,
    'uy_7': 21380
  };

  function getUruguayCoveredFallback(wId, wName, pId) {
    const sId = String(wId || '').toLowerCase();
    const sName = String(wName || '').toLowerCase();
    const sPid = String(pId || '').toLowerCase();
    for (const [k, v] of Object.entries(UY_COVERED_CENSUS)) {
      if (sId.includes(k) || sName.includes(k) || sPid === k) return v;
    }
    return 0;
  }

  sheetRecords.filter(r => r.month_date === defaultMonth).forEach(w => {
    if (w.warehouse_id) {
      const wLat = (w.lat !== null && !isNaN(w.lat) && w.lat !== 0) ? w.lat : (w.centroid_lat || 0);
      const wLng = (w.lng !== null && !isNaN(w.lng) && w.lng !== 0) ? w.lng : (w.centroid_lng || 0);
      const isActiveInMonth = Boolean(w.is_active !== false);
      const ordInfo = ordersByWhsMap.get(String(w.warehouse_id).trim()) || {};

      let finalUsers = ordInfo.peya_users || ordInfo.covered_maus || w.peya_users || w.covered_maus || 0;
      if (finalUsers <= 0) {
        finalUsers = getUruguayCoveredFallback(w.warehouse_id, w.warehouse_name, w.main_partner_id || (w.partners_detail && w.partners_detail[0] && w.partners_detail[0].partner_id));
      }

      const dmartU = ordInfo.dmart_users || w.dmart_users || 0;
      let penPct = ordInfo.penetration_pct || 0;
      if ((!penPct || penPct === 0) && finalUsers > 0 && dmartU > 0) {
        penPct = Number(((dmartU / finalUsers) * 100).toFixed(1));
      }

      whsMap.set(w.warehouse_id, {
        warehouse_id: w.warehouse_id,
        warehouse_name: w.warehouse_name,
        country: w.country || 'General',
        country_code: w.country_code || '',
        country_id: w.country_id || null,
        city: w.city || 'General',
        neighborhood: w.neighborhood || 'Centro',
        lat: wLat,
        lng: wLng,
        penetration_pct: penPct,
        orders: ordInfo.total_orders || w.monthly_orders || 0,
        is_active: isActiveInMonth,
        total_enabled_partners: w.total_enabled_partners || 1,
        active_partners_in_month: w.active_partners_in_month || 0,
        users: finalUsers,
        peya_users: finalUsers,
        covered_maus: finalUsers,
        dmart_users: dmartU,
        in_zone_users: ordInfo.in_zone_users || 0,
        out_zone_users: ordInfo.out_zone_users || 0,
        in_zone_orders: ordInfo.in_zone_orders || 0,
        out_zone_orders: ordInfo.out_zone_orders || 0,
        seamless_delivery_pct: ordInfo.seamless_delivery_pct || 0,
        seamless_pct: ordInfo.seamless_delivery_pct || 0,
        avg_delivery_time_min: ordInfo.avg_delivery_time_min || 0,
        avg_dt: ordInfo.avg_delivery_time_min || 0,
        frequency: ordInfo.monthly_frequency || 0,
        monthly_frequency: ordInfo.monthly_frequency || 0,
        coverage_area_km2: w.coverage_area_km2,
        main_partner_name: w.main_partner_name,
        all_partners_display: w.all_partners_display,
        fecha_apertura: w.fecha_apertura || '',
        fecha_cierre: w.fecha_cierre || '',
        whs_unified_area_km2: w.whs_unified_area_km2 || 0,
        partners_detail: (w.partners_detail || []).map(p => ({
          partner_id: p.partner_id,
          partner_name: p.partner_name,
          business_type: p.business_type,
          hurrier_vertical_type: p.hurrier_vertical_type,
          is_main: p.is_main,
          is_partner_active: p.is_partner_active,
          monthly_orders: p.monthly_orders,
          coverage_area_km2: p.coverage_area_km2,
          same_shape_as_main: Boolean(p.same_shape_as_main)
        }))
      });
    }
  });

  sheetRecords.forEach(w => {
    if (w.warehouse_id && !whsMap.has(w.warehouse_id)) {
      const wLat = (w.lat !== null && !isNaN(w.lat) && w.lat !== 0) ? w.lat : (w.centroid_lat || 0);
      const wLng = (w.lng !== null && !isNaN(w.lng) && w.lng !== 0) ? w.lng : (w.centroid_lng || 0);
      const isActiveInMonth = Boolean(w.is_active !== false);
      const ordInfo = ordersByWhsMap.get(String(w.warehouse_id).trim()) || {};
      whsMap.set(w.warehouse_id, {
        warehouse_id: w.warehouse_id,
        warehouse_name: w.warehouse_name,
        country: w.country || 'General',
        country_code: w.country_code || '',
        city: w.city || 'General',
        neighborhood: w.neighborhood || 'Centro',
        lat: wLat,
        lng: wLng,
        penetration_pct: 0,
        orders: ordInfo.total_orders || w.monthly_orders || 0,
        is_active: isActiveInMonth,
        total_enabled_partners: w.total_enabled_partners || 1,
        active_partners_in_month: w.active_partners_in_month || 0,
        users: w.peya_users || 0,
        peya_users: w.peya_users || 0,
        covered_maus: w.covered_maus || 0,
        dmart_users: w.dmart_users || 0,
        seamless_delivery_pct: ordInfo.seamless_delivery_pct || 0,
        seamless_pct: ordInfo.seamless_delivery_pct || 0,
        avg_delivery_time_min: ordInfo.avg_delivery_time_min || 0,
        avg_dt: ordInfo.avg_delivery_time_min || 0,
        frequency: ordInfo.monthly_frequency || 0,
        monthly_frequency: ordInfo.monthly_frequency || 0,
        coverage_area_km2: w.coverage_area_km2,
        main_partner_name: w.main_partner_name,
        all_partners_display: w.all_partners_display,
        fecha_apertura: w.fecha_apertura || '',
        fecha_cierre: w.fecha_cierre || '',
        whs_unified_area_km2: w.whs_unified_area_km2 || 0,
        partners_detail: (w.partners_detail || []).map(p => ({
          partner_id: p.partner_id,
          partner_name: p.partner_name,
          business_type: p.business_type,
          hurrier_vertical_type: p.hurrier_vertical_type,
          is_main: p.is_main,
          is_partner_active: p.is_partner_active,
          monthly_orders: p.monthly_orders,
          coverage_area_km2: p.coverage_area_km2,
          same_shape_as_main: Boolean(p.same_shape_as_main)
        }))
      });
    }
  });

  const monthlyStatusMap = {};
  sheetRecords.forEach(r => {
    if (!r.month_date || !r.warehouse_id) return;
    if (!monthlyStatusMap[r.month_date]) {
      monthlyStatusMap[r.month_date] = {};
    }
    const isActiveInMonth = Boolean(r.is_active !== false);
    const ordMonthInfo = ordersByMonthAndWhs.get(`${r.month_date}__${String(r.warehouse_id).trim()}`) || {};

    monthlyStatusMap[r.month_date][r.warehouse_id] = {
      is_active: isActiveInMonth,
      orders: ordMonthInfo.total_orders || r.monthly_orders || 0,
      peya_users: ordMonthInfo.peya_users || ordMonthInfo.covered_maus || r.peya_users || 0,
      covered_maus: ordMonthInfo.covered_maus || ordMonthInfo.peya_users || r.covered_maus || 0,
      dmart_users: ordMonthInfo.dmart_users || r.dmart_users || 0,
      penetration_pct: ordMonthInfo.penetration_pct || 0,
      seamless_delivery_pct: ordMonthInfo.seamless_delivery_pct || 0,
      seamless_pct: ordMonthInfo.seamless_delivery_pct || 0,
      avg_delivery_time_min: ordMonthInfo.avg_delivery_time_min || 0,
      avg_dt: ordMonthInfo.avg_delivery_time_min || 0,
      frequency: ordMonthInfo.monthly_frequency || 0,
      monthly_frequency: ordMonthInfo.monthly_frequency || 0,
      total_enabled_partners: r.total_enabled_partners || 1,
      active_partners_in_month: r.active_partners_in_month || 0,
      all_partners_display: r.all_partners_display || '',
      partners_detail: (r.partners_detail || []).map(p => ({
        partner_id: p.partner_id,
        partner_name: p.partner_name,
        business_type: p.business_type,
        hurrier_vertical_type: p.hurrier_vertical_type,
        is_main: p.is_main,
        is_partner_active: p.is_partner_active,
        monthly_orders: p.monthly_orders,
        coverage_area_km2: p.coverage_area_km2
      }))
    };
  });

  const warehouses = Array.from(whsMap.values()).sort((a, b) => 
    a.country.localeCompare(b.country) || a.city.localeCompare(b.city) || a.warehouse_name.localeCompare(b.warehouse_name)
  );

  const countries = [...new Set(warehouses.map(w => w.country).filter(Boolean))].sort();
  const cities = [...new Set(warehouses.map(w => w.city).filter(Boolean))].sort();
  const neighborhoods = [...new Set(warehouses.map(w => w.neighborhood).filter(Boolean))].sort();

  // Precarga ultra liviana de polígonos iniciales (solo 1-3 tiendas prioritarias como Microcentro II)
  // para evitar payloads de > 10 MB que demoran o congelan la respuesta de google.script.run
  const preloadedPolygons = [];
  const priorityRecords = sheetRecords.filter(r => {
    if (r.month_date !== defaultMonth || !r.geojson) return false;
    const name = (r.warehouse_name || '').toLowerCase();
    const id = String(r.warehouse_id || '').toLowerCase();
    return name.includes('506') || name.includes('microcentro') || id.includes('506');
  });

  const storesToPreload = priorityRecords.length > 0
    ? priorityRecords.slice(0, 3)
    : sheetRecords.filter(r => r.month_date === defaultMonth && r.geojson).slice(0, 3);

  storesToPreload.forEach(r => {
    preloadedPolygons.push({
      warehouse_id: r.warehouse_id,
      real_id: r.warehouse_id,
      warehouse_name: r.warehouse_name,
      country: r.country,
      lat: r.lat,
      lng: r.lng,
      coverage_area_km2: r.coverage_area_km2,
      geojson: r.geojson,
      partners_detail: (r.partners_detail || []).map(p => ({
        partner_id: p.partner_id,
        partner_name: p.partner_name,
        business_type: p.business_type,
        hurrier_vertical_type: p.hurrier_vertical_type,
        is_main: p.is_main,
        is_partner_active: p.is_partner_active,
        monthly_orders: p.monthly_orders,
        coverage_area_km2: p.coverage_area_km2,
        same_shape_as_main: Boolean(p.same_shape_as_main)
      }))
    });
  });

  let sheetsLastUpdated = '';
  try {
    const file = DriveApp.getFileById(WHS_SPREADSHEET_ID);
    if (file) {
      const d = file.getLastUpdated();
      sheetsLastUpdated = Utilities.formatDate(d, 'America/Argentina/Buenos_Aires', 'dd/MM/yyyy HH:mm');
    }
  } catch(eDrive) {
    try {
      sheetsLastUpdated = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'dd/MM/yyyy HH:mm');
    } catch(e2) {}
  }

  const payload = {
    dataSource: 'Google Sheets (1. WHS data & 2. WHS orders)',
    months: months,
    defaultMonth: defaultMonth,
    countries: countries,
    cities: cities,
    neighborhoods: neighborhoods,
    warehouses: warehouses,
    monthlyStatus: monthlyStatusMap,
    preloadedPolygons: preloadedPolygons,
    savedZones: fetchSavedZones(),
    monthBytesProcessed: getMonthBytesFromCache(),
    sheetsLastUpdated: sheetsLastUpdated
  };

  if (warehouses && warehouses.length > 0) {
    SERVER_CACHE_INITIAL_DATA = payload;
    SERVER_CACHE_TIMESTAMP = Date.now();
  } else {
    SERVER_CACHE_INITIAL_DATA = null;
    SERVER_CACHE_TIMESTAMP = 0;
  }
  return payload;
}

// ============================================================
// SERVICIO DE CLIMA Y LLUVIAS (OPEN-METEO API CON CACHÉ)
// Idéntico al motor de WHS Performance Alerts
// ============================================================
function fetchDeferredWeatherForDate(fechaYMD, whList) {
  try {
    const todayStr = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd');
    const isMonthly = !fechaYMD || fechaYMD.endsWith('-01') || fechaYMD.length === 7;
    
    let startDate = todayStr;
    let endDate = todayStr;

    if (isMonthly) {
      const parts = (fechaYMD || todayStr).split('-');
      const yyyy = parts[0];
      const mm = parts[1];
      const lastDay = new Date(parseInt(yyyy, 10), parseInt(mm, 10), 0).getDate();
      startDate = `${yyyy}-${mm}-01`;
      endDate = `${yyyy}-${mm}-${String(lastDay).padStart(2, '0')}`;
    } else {
      startDate = fechaYMD;
      endDate = fechaYMD;
    }

    const coordsMap = {};
    if (Array.isArray(whList) && whList.length > 0 && typeof whList[0] === 'object' && whList[0].lat) {
      whList.forEach(item => {
        const id = String(item.wh || item.id || item.warehouse_id).trim();
        if (item.lat && item.lng) {
          coordsMap[id] = { lat: Number(item.lat), lng: Number(item.lng) };
        }
      });
    } else {
      const sheetRecords = fetchWhsDataFromSheetsApi();
      sheetRecords.forEach(w => {
        const id = String(w.warehouse_id).trim();
        if (w.lat && w.lng && !coordsMap[id]) {
          coordsMap[id] = { lat: Number(w.lat), lng: Number(w.lng) };
        }
      });
    }

    const stores = Object.keys(coordsMap);
    const result = {};
    const itemsToQuery = [];
    const cache = CacheService.getScriptCache();

    stores.forEach(whKey => {
      const c = coordsMap[whKey];
      if (c && c.lat && c.lng) {
        const key3 = c.lat.toFixed(3) + '_' + c.lng.toFixed(3);
        const cacheId = 'WMONTH_' + startDate + '_' + key3;
        let cached = null;
        try { cached = cache.get(cacheId); } catch(e) {}
        if (cached !== null) {
          try {
            result[whKey] = JSON.parse(cached);
          } catch(e) {
            result[whKey] = cached;
          }
        } else {
          itemsToQuery.push({ wh: whKey, lat: c.lat, lng: c.lng, key3: key3, cacheId: cacheId });
        }
      }
    });

    if (itemsToQuery.length === 0) return result;

    const batchSize = 35;
    for (let b = 0; b < itemsToQuery.length; b += batchSize) {
      const batch = itemsToQuery.slice(b, b + batchSize);
      const lats = batch.map(c => c.lat.toFixed(4)).join(',');
      const lngs = batch.map(c => c.lng.toFixed(4)).join(',');

      const apiEndpoint = isMonthly ? 'https://archive-api.open-meteo.com/v1/archive?' : 'https://api.open-meteo.com/v1/forecast?';
      const url = apiEndpoint +
                  'latitude=' + lats + '&longitude=' + lngs +
                  '&start_date=' + startDate + '&end_date=' + endDate +
                  '&daily=precipitation_sum,temperature_2m_mean&timezone=auto';

      try {
        const resp = UrlFetchApp.fetch(url, { muteHttpExceptions: true });
        if (resp.getResponseCode() === 200) {
          const parsed = JSON.parse(resp.getContentText());
          const resArr = Array.isArray(parsed) ? parsed : [parsed];

          for (let i = 0; i < resArr.length; i++) {
            const itemRes = resArr[i];
            const origItem = batch[i];
            if (!origItem) continue;

            let totalMm = 0.0;
            let rainDays = 0;
            let avgTemp = 18.0;

            if (itemRes && itemRes.daily) {
              const precList = itemRes.daily.precipitation_sum || [];
              const tempList = itemRes.daily.temperature_2m_mean || [];

              totalMm = precList.reduce((acc, val) => acc + (val !== null && !isNaN(val) ? Number(val) : 0), 0);
              totalMm = Math.round(totalMm * 10) / 10;
              rainDays = precList.filter(val => val !== null && Number(val) >= 1.0).length;

              const validTemps = tempList.filter(val => val !== null && !isNaN(val));
              if (validTemps.length > 0) {
                avgTemp = validTemps.reduce((acc, val) => acc + Number(val), 0) / validTemps.length;
                avgTemp = Math.round(avgTemp * 10) / 10;
              }
            }

            let climaLabel = 'Seco / Templado';
            if (rainDays >= 5 || totalMm >= 60) {
              climaLabel = 'Lluvioso';
            } else if (rainDays >= 2 || totalMm >= 20) {
              climaLabel = 'Variable';
            } else if (avgTemp >= 24) {
              climaLabel = 'Cálido / Seco';
            } else if (avgTemp <= 12) {
              climaLabel = 'Frío / Seco';
            }

            const wObj = {
              totalMm: totalMm,
              rainDays: rainDays,
              avgTemp: avgTemp,
              climaLabel: climaLabel
            };

            result[origItem.wh] = wObj;
            try {
              cache.put(origItem.cacheId, JSON.stringify(wObj), 21600);
            } catch(e) {}
          }
        }
      } catch(err) {
        console.warn('[Open-Meteo] Error consultando clima mensual en lote:', err.message);
      }
    }

    return result;
  } catch(e) {
    console.error('[Weather Service] Error en fetchDeferredWeatherForDate:', e.message);
    return {};
  }
}

// ============================================================
// GESTIÓN DE TELEMETRÍA Y CONSUMO MENSUAL DE BIGQUERY
// ============================================================

function getMonthBytesFromCache() {
  try {
    const currentMonthKey = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM');
    const props = PropertiesService.getScriptProperties();
    const propVal = props.getProperty('mapster_bq_bytes_' + currentMonthKey);
    let bytes = propVal ? parseInt(propVal, 10) : 0;

    // Si la propiedad en caché está en 0, calcular la suma persistente directamente desde Logs_Mapster (Columna H: Bytes_BQ)
    if (!bytes || bytes === 0) {
      try {
        const sheet = getOrCreateLogsSheet();
        const lr = sheet.getLastRow();
        if (lr > 1) {
          const values = sheet.getRange(2, 1, lr - 1, 8).getValues();
          let sum = 0;
          values.forEach(r => {
            const dateStr = String(r[0] || '');
            const rowBytes = Number(r[7]) || 0;
            if (rowBytes > 0 && dateStr.startsWith(currentMonthKey)) {
              sum += rowBytes;
            }
          });
          if (sum > 0) {
            bytes = sum;
            props.setProperty('mapster_bq_bytes_' + currentMonthKey, String(sum));
          }
        }
      } catch(errSheet) {}
    }

    return bytes;
  } catch(e) {
    return 0;
  }
}

/**
 * Alias global para compatibilidad con llamadas que consultan los bytes mensuales de BigQuery
 */
function getMonthlyBigQueryBytes() {
  return getMonthBytesFromCache();
}

function addBytesToMonthlyCache(bytes) {
  if (!bytes || bytes <= 0) return getMonthBytesFromCache();
  try {
    const props = PropertiesService.getScriptProperties();
    const monthKey = 'mapster_bq_bytes_' + Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM');
    const current = getMonthBytesFromCache();
    const updated = current + bytes;
    props.setProperty(monthKey, String(updated));
    return updated;
  } catch(e) {
    return bytes;
  }
}

/**
 * Construye la cabecera SQL con metadatos de auditoría y DECLARE query_name dinámico.
 * Especifica con exactitud:
 * 1. Lo que se corre (Operación / Reporte)
 * 2. La zona (Local, Ciudad, País o Encuadre)
 * 3. El usuario ejecutor (Email de sesión de Google)
 */
function buildMapsterQueryHeader(operation, zone, customUser) {
  let user = customUser;
  if (!user && typeof Session !== 'undefined' && Session.getActiveUser) {
    try {
      user = Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail();
    } catch(e) {}
  }
  if (!user || String(user).trim() === '') {
    user = 'matias.cagliero@pedidosya.com';
  }
  const dateStr = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd HH:mm:ss');
  const cleanOp = String(operation || 'Reporte Mapster').trim();
  const cleanZone = String(zone || 'LATAM General').trim();
  const headerName = `Mapster | Operacion: ${cleanOp} | Zona: ${cleanZone} | Usuario: ${user} | Fecha: ${dateStr}`;

  return `DECLARE query_name STRING DEFAULT '${headerName.replace(/'/g, "\\'")}';
/* ==============================================================================
   MAPSTER 2 — AUDITORÍA Y TRAZABILIDAD BIGQUERY
   Operación: ${cleanOp}
   Zona / Local: ${cleanZone}
   Usuario ejecutor: ${user}
   Fecha y hora: ${dateStr}
   ============================================================================== */
`;
}

/**
 * Realiza un Dry Run gratuito en BigQuery para estimar con exactitud los bytes a escanear
 */
function estimateGridUsersBytes(params) {
  if (!params || !params.cells || params.cells.length === 0) {
    return { success: false, bytesProcessed: 0 };
  }
  const normMonth = normalizeDateStr(params.month_date) || '2026-09-01';
  const countryId = params.country_id ? parseInt(params.country_id, 10) : null;
  const countryCode = params.country_code ? String(params.country_code).trim().toLowerCase() : null;
  const zoneLabel = params.warehouse_name || params.warehouse_id || (countryCode ? countryCode.toUpperCase() : 'Vista Actual');

  const unionLines = params.cells.map(c => {
    return `SELECT '${c.id}' AS cell_id, ${Number(c.minLat).toFixed(6)} AS min_lat, ${Number(c.maxLat).toFixed(6)} AS max_lat, ${Number(c.minLng).toFixed(6)} AS min_lng, ${Number(c.maxLng).toFixed(6)} AS max_lng`;
  }).join(' UNION ALL\n    ');

  let countryFilter = '';
  if (countryId && !isNaN(countryId)) {
    countryFilter = `AND cl.country_id = ${countryId}`;
  } else if (countryCode) {
    countryFilter = `AND LOWER(cl.country_code) = '${countryCode}'`;
  }

  const qHeader = buildMapsterQueryHeader('Dry Run Estimación Cuadrantes BQ', zoneLabel);

  const sql = `
    ${qHeader}
    WITH grid_cells AS (
      ${unionLines}
    )
    SELECT
      g.cell_id,
      COUNT(DISTINCT cl.customer_id) AS total_users
    FROM \`peya-food-and-groceries.automated_tables_reports.qc_coverage_customer_location\` cl
    INNER JOIN grid_cells g
      ON  ST_Y(cl.customer_geogpoint) >= g.min_lat
      AND ST_Y(cl.customer_geogpoint) <= g.max_lat
      AND ST_X(cl.customer_geogpoint) >= g.min_lng
      AND ST_X(cl.customer_geogpoint) <= g.max_lng
    WHERE cl.month_date = '${normMonth}'
      ${countryFilter}
    GROUP BY 1;
  `;

  try {
    if (typeof BigQuery === 'undefined' || !BigQuery.Jobs) {
      return { success: false, bytesProcessed: 765470720 };
    }
    const request = {
      query: sql,
      useLegacySql: false,
      dryRun: true
    };
    const response = BigQuery.Jobs.query(request, 'peya-food-and-groceries');
    const bytes = Number(response.totalBytesProcessed) || 0;
    return { success: true, bytesProcessed: bytes };
  } catch(err) {
    return { success: false, bytesProcessed: 765470720, error: err.message };
  }
}

// ============================================================
// PERSISTENCIA COMPARTIDA EN GOOGLE SHEETS (4. Grid Data)
// Permite que cuando una persona calcule cuadrantes en BigQuery,
// queden guardados en Google Sheets por 30 días para todos los usuarios (0 MB BQ)
// ============================================================
const WHS_GRID_SHEET_NAME = '4. Grid Data';

function getOrInitGridDataSheet(ss) {
  let sheet = ss.getSheetByName(WHS_GRID_SHEET_NAME);
  if (!sheet) {
    sheet = ss.insertSheet(WHS_GRID_SHEET_NAME);
    const headers = [
      'warehouse_id', 'month_date', 'grid_divisions', 'cell_id', 
      'peya_users', 'dmart_users', 'plus_users', 'total_orders', 
      'total_gmv', 'penetration_pct', 'frequency', 'afv', 
      'avg_dt', 'created_at'
    ];
    sheet.getRange(1, 1, 1, headers.length).setValues([headers]);
    sheet.setFrozenRows(1);
    sheet.getRange('A1:N1').setBackground('#0f172a').setFontColor('#ffffff').setFontWeight('bold');
  }
  return sheet;
}

function fetchGridCellsFromSheet(warehouseIds, monthDate, gridDivisions) {
  try {
    const values = safeGetSheetValues(WHS_SPREADSHEET_ID, WHS_GRID_SHEET_NAME, 'A:N');
    if (!values || values.length <= 1) return null;

    const targetWhs = new Set(warehouseIds.map(id => String(id).trim().toLowerCase()));
    const targetMonth = normalizeDateStr(monthDate);
    const targetDiv = String(gridDivisions || 32);
    const now = Date.now();
    const THIRTY_DAYS_MS = 30 * 24 * 60 * 60 * 1000;

    const cellsData = {};
    let foundCount = 0;

    for (let r = 1; r < values.length; r++) {
      const row = values[r];
      const whId = String(row[0] || '').trim().toLowerCase();
      const mDate = normalizeDateStr(row[1]);
      const div = String(row[2] || '');
      const createdAt = new Date(row[13]).getTime();

      // Verificar vigencia de 30 días
      if (!isNaN(createdAt) && (now - createdAt > THIRTY_DAYS_MS)) {
        continue;
      }

      if (targetWhs.has(whId) && mDate === targetMonth && (!targetDiv || div === targetDiv)) {
        const cellId = String(row[3] || '').trim();
        if (cellId) {
          cellsData[cellId] = {
            total_users: Number(row[4]) || 0,
            peya_users: Number(row[4]) || 0,
            dmart_users: Number(row[5]) || 0,
            plus_users: Number(row[6]) || 0,
            total_orders: Number(row[7]) || 0,
            total_gmv: Number(row[8]) || 0,
            penetration_pct: row[9] || '—',
            frequency: row[10] || '—',
            afv: row[11] || '—',
            avg_dt: row[12] || '—'
          };
          foundCount++;
        }
      }
    }

    return foundCount > 0 ? cellsData : null;
  } catch(e) {
    console.warn('[Grid Data Sheet Read Error]:', e);
    return null;
  }
}

function saveGridCellsToSheet(cellsData, warehouseIds, monthDate, gridDivisions) {
  try {
    const ss = SpreadsheetApp.openById(WHS_SPREADSHEET_ID);
    const sheet = getOrInitGridDataSheet(ss);
    const targetMonth = normalizeDateStr(monthDate);
    const targetDiv = String(gridDivisions || 32);
    const nowStr = new Date().toISOString();

    const rowsToAppend = [];
    Object.entries(cellsData).forEach(([cellId, d]) => {
      let whId = warehouseIds[0];
      if (cellId.includes('__')) {
        whId = cellId.split('__')[0];
      }
      rowsToAppend.push([
        whId,
        targetMonth,
        targetDiv,
        cellId,
        d.peya_users || d.total_users || 0,
        d.dmart_users || 0,
        d.plus_users || 0,
        d.total_orders || 0,
        d.total_gmv || 0,
        d.penetration_pct || '—',
        d.frequency || '—',
        d.afv || '—',
        d.avg_dt || '—',
        nowStr
      ]);
    });

    if (rowsToAppend.length > 0) {
      const lastRow = sheet.getLastRow();
      sheet.getRange(lastRow + 1, 1, rowsToAppend.length, rowsToAppend[0].length).setValues(rowsToAppend);
      console.log(`[Grid Data Sheet] Guardadas ${rowsToAppend.length} celdas en "${WHS_GRID_SHEET_NAME}"`);
    }
  } catch(e) {
    console.warn('[Grid Data Sheet Save Error]:', e);
  }
}

function getSharedGridData(warehouseIds, monthDate, gridDivisions) {
  const data = fetchGridCellsFromSheet(warehouseIds, monthDate, gridDivisions);
  return {
    success: Boolean(data && Object.keys(data).length > 0),
    cellsData: data || {}
  };
}

/**
 * Endpoint on-demand: Calcula usuarios únicos y usuarios Plus dentro de cada recuadro (cuadrante)
 * utilizando la tabla particionada qc_coverage_customer_location en BigQuery.
 * Solo se invoca cuando el usuario confirma explícitamente la acción en la interfaz.
 */
function calculateUsersInGridCells(params) {
  if (!params || !params.cells || params.cells.length === 0) {
    return { success: false, error: 'No se recibieron cuadrantes para calcular.' };
  }

  const normMonth = normalizeDateStr(params.month_date) || '2026-09-01';
  const countryId = params.country_id ? parseInt(params.country_id, 10) : null;
  const countryCode = params.country_code ? String(params.country_code).trim().toLowerCase() : null;
  const isForce = Boolean(params.force_recalculate);

  // 1. COMPROBACIÓN EN HOJA COMPARTIDA "4. Grid Data" DE GOOGLE SHEETS
  // Si NO se fuerza el recálculo y ya fue calculado, responder al instante (0 MB BigQuery)
  if (!isForce) {
    const sheetCached = fetchGridCellsFromSheet(params.warehouse_ids || [], normMonth, params.grid_divisions || 32);
    if (sheetCached) {
      console.log('[Grid Data] Retornando datos cacheados en Google Sheets (0 MB BQ)');
      return {
        success: true,
        cellsData: sheetCached,
        fromSheet: true,
        bytesProcessed: 0,
        monthBytesProcessed: getMonthBytesFromCache()
      };
    }
  }

  // Armar CTE con las celdas
  const unionLines = params.cells.map(c => {
    return `SELECT '${c.id}' AS cell_id, ${Number(c.minLat).toFixed(6)} AS min_lat, ${Number(c.maxLat).toFixed(6)} AS max_lat, ${Number(c.minLng).toFixed(6)} AS min_lng, ${Number(c.maxLng).toFixed(6)} AS max_lng`;
  }).join(' UNION ALL\n    ');

  let countryFilter = '';
  if (countryId && !isNaN(countryId)) {
    countryFilter = `AND cl.country_id = ${countryId}`;
  } else if (countryCode) {
    countryFilter = `AND LOWER(cl.country_code) = '${countryCode}'`;
  }

  // Filtrado específico por tienda: los Dmart MAUs de la cuadrícula deben pertenecer a la tienda analizada
  let storeFilter = '';
  const whIds = (params.warehouse_ids || (params.warehouse_id ? [params.warehouse_id] : [])).map(id => String(id).trim()).filter(Boolean);
  if (whIds.length > 0) {
    const cleanIds = whIds.map(id => `'${id}'`).join(', ');
    storeFilter = `AND (CAST(dp.warehouse_id AS STRING) IN (${cleanIds}) OR CAST(dp.partner_id AS STRING) IN (${cleanIds}))`;
  }

  const zoneLabel = params.warehouse_names ? (Array.isArray(params.warehouse_names) ? params.warehouse_names.join(', ') : params.warehouse_names) : (params.warehouse_name || params.warehouse_id || 'Cuadrantes');
  const userEmail = (typeof Session !== 'undefined' && Session.getActiveUser) ? (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail()) : '';
  const gridDiv = params.grid_divisions || 32;
  const qHeader = buildMapsterQueryHeader(`Cálculo Cuadrantes BQ (${gridDiv}x${gridDiv})`, zoneLabel, userEmail);

  const sql = `
    ${qHeader}
    WITH grid_cells AS (
      ${unionLines}
    ),
    dmart_orders_agg AS (
      SELECT
        CAST(fo.customer_id AS STRING) AS customer_id,
        COUNT(DISTINCT fo.order_id)    AS dmart_orders,
        SUM(fo.total_amount)           AS gmv_amount
      FROM \`peya-bi-tools-pro.il_core.fact_orders\` fo
      INNER JOIN (
        SELECT DISTINCT CAST(dp.partner_id AS STRING) AS partner_id
        FROM \`peya-bi-tools-pro.il_core.dim_partner\` dp
        WHERE dp.is_darkstore = TRUE
          ${storeFilter}
      ) dp ON CAST(fo.restaurant.id AS STRING) = dp.partner_id
      WHERE fo.registered_date >= '${normMonth}'
        AND fo.registered_date < DATE_ADD(DATE('${normMonth}'), INTERVAL 1 MONTH)
        AND fo.order_status = 'CONFIRMED'
      GROUP BY 1
    )
    SELECT
      g.cell_id,
      COUNT(DISTINCT cl.customer_id)                                         AS peya_users,
      COUNT(DISTINCT du.customer_id)                                         AS dmart_users,
      COALESCE(SUM(du.dmart_orders), 0)                                     AS total_orders,
      COALESCE(SUM(du.gmv_amount), 0)                                        AS total_gmv,
      COUNT(DISTINCT CASE WHEN cl.is_user_plus = 1 THEN cl.customer_id END) AS plus_users
    FROM \`peya-food-and-groceries.automated_tables_reports.qc_coverage_customer_location\` cl
    INNER JOIN grid_cells g
      ON  ST_Y(cl.customer_geogpoint) >= g.min_lat
      AND ST_Y(cl.customer_geogpoint) <= g.max_lat
      AND ST_X(cl.customer_geogpoint) >= g.min_lng
      AND ST_X(cl.customer_geogpoint) <= g.max_lng
    LEFT JOIN dmart_orders_agg du
      ON CAST(cl.customer_id AS STRING) = du.customer_id
    WHERE cl.month_date = '${normMonth}'
      ${countryFilter}
    GROUP BY 1;
  `;

  try {
    if (typeof BigQuery === 'undefined' || !BigQuery.Jobs) {
      return { success: false, error: 'Servicio BigQuery no habilitado en este proyecto Apps Script.' };
    }

    const request = {
      query: sql,
      useLegacySql: false,
      timeoutMs: 45000
    };
    let response = BigQuery.Jobs.query(request, 'peya-food-and-groceries');
    const jobId = response.jobReference.jobId;

    let waited = 0;
    while (!response.jobComplete && waited < 25) {
      Utilities.sleep(1500);
      response = BigQuery.Jobs.getQueryResults('peya-food-and-groceries', jobId);
      waited++;
    }

    if (!response.jobComplete || !response.rows) {
      return { success: true, cellsData: {}, bytesProcessed: 0, monthBytesProcessed: getMonthBytesFromCache() };
    }

    let bytesBilled = 0;
    try {
      const job = BigQuery.Jobs.get('peya-food-and-groceries', jobId);
      if (job && job.statistics && job.statistics.query) {
        bytesBilled = Number(job.statistics.query.totalBytesBilled || job.statistics.query.totalBytesProcessed) || 0;
      }
    } catch(eJob) {
      bytesBilled = Number(response.totalBytesBilled || response.totalBytesProcessed) || 0;
    }
    const totalMonthBytes = addBytesToMonthlyCache(bytesBilled);

    // Registrar en auditoría de Logs_Mapster
    try {
      const whNames = params.warehouse_names ? (Array.isArray(params.warehouse_names) ? params.warehouse_names.join(', ') : params.warehouse_names) : (params.warehouse_name || params.warehouse_id || '');
      logMapsterTelemetry({
        accion: 'Cálculo Cuadrantes BQ',
        pagina: 'explorer',
        tienda_o_pais: whNames,
        mes: normMonth,
        detalles: `${params.cells.length} cuadrantes analizados`,
        bytes_bq: bytesBilled
      });
    } catch(eLog) {}

    const cellCoordsMap = {};
    params.cells.forEach(c => {
      cellCoordsMap[c.id] = {
        lat: (Number(c.minLat) + Number(c.maxLat)) / 2,
        lng: (Number(c.minLng) + Number(c.maxLng)) / 2
      };
    });

    const schema = response.schema.fields.map(f => f.name);
    const cellsData = {};
    response.rows.forEach(r => {
      const row = {};
      r.f.forEach((cell, i) => { row[schema[i]] = cell.v; });
      const pUsers = Number(row.peya_users) || Number(row.total_users) || 0;
      const dUsers = Number(row.dmart_users) || 0;
      const tOrders = Number(row.total_orders) || 0;
      const tGmv = Number(row.total_gmv) || 0;
      const plusUsers = Number(row.plus_users) || 0;

      const pen = pUsers > 0 ? ((dUsers / pUsers) * 100).toFixed(1) : '0.0';
      const freqVal = dUsers > 0 ? (tOrders / dUsers).toFixed(1) : '—';
      const afvVal = (tOrders > 0 && tGmv > 0) ? (tGmv / tOrders).toFixed(1) : '—';

      // Distancia espacial desde el centroide
      let distKm = 0;
      const cCoord = cellCoordsMap[row.cell_id];
      if (cCoord) {
        const avgLat = params.cells.reduce((acc, c) => acc + Number(c.minLat), 0) / params.cells.length;
        const avgLng = params.cells.reduce((acc, c) => acc + Number(c.minLng), 0) / params.cells.length;
        const dLat = (cCoord.lat - avgLat) * 111.32;
        const dLng = (cCoord.lng - avgLng) * 111.32 * Math.cos(avgLat * Math.PI / 180);
        distKm = Math.sqrt(dLat * dLat + dLng * dLng);
      }

      const dtVal = row.avg_delivery_time_min ? Number(row.avg_delivery_time_min).toFixed(1) : '—';
      const seamlessVal = row.seamless_delivery_pct ? Number(row.seamless_delivery_pct).toFixed(1) : '—';
      const cellCpo = row.rider_cpo_dmarts ? Number(row.rider_cpo_dmarts).toFixed(2) : '—';
      const cellCpoAfv = (cellCpo !== '—' && afvVal !== '—' && Number(afvVal) > 0) ? ((Number(cellCpo) / Number(afvVal)) * 100).toFixed(1) : '—';

      cellsData[row.cell_id] = {
        total_users: pUsers,
        peya_users: pUsers,
        dmart_users: dUsers,
        total_orders: tOrders,
        total_gmv: tGmv,
        penetration_pct: pen,
        frequency: freqVal,
        afv: afvVal,
        avg_dt: dtVal,
        seamless_pct: seamlessVal,
        plus_users: plusUsers,
        rider_cpo_dmarts: cellCpo,
        cpo_afv_pct: cellCpoAfv
      };
    });

    // Guardar automáticamente en Google Sheets ("4. Grid Data") con vigencia de 30 días
    try {
      saveGridCellsToSheet(cellsData, params.warehouse_ids || [], normMonth, params.grid_divisions || 32);
    } catch(eSaveSheet) {
      console.warn('[Grid Data] Error al guardar en Sheets:', eSaveSheet);
    }

    return {
      success: true,
      cellsData: cellsData,
      bytesProcessed: bytesBilled,
      monthBytesProcessed: totalMonthBytes
    };
  } catch (err) {
    return { success: false, error: err.message };
  }
}

/**
 * Endpoint on-demand: Extrae coordenadas GPS reales de clientes y órdenes en BigQuery
 * para el encuadre visible del mapa (bounding box).
 */
function fetchRealHeatmapPoints(params) {
  if (!params || params.min_lat === undefined || params.max_lat === undefined) {
    return { success: false, error: 'Parámetros de encuadre inválidos.' };
  }

  const normMonth = normalizeDateStr(params.month_date) || '2026-10-01';
  const minLat = Number(params.min_lat);
  const maxLat = Number(params.max_lat);
  const minLng = Number(params.min_lng);
  const maxLng = Number(params.max_lng);
  const countryCode = params.country_code ? String(params.country_code).trim().toLowerCase() : null;
  const countryId = params.country_id ? parseInt(params.country_id, 10) : null;

  let countryFilter = '';
  if (countryId && !isNaN(countryId)) {
    countryFilter = `AND (cl.country_id = ${countryId} OR (ST_Y(cl.customer_geogpoint) BETWEEN ${minLat} AND ${maxLat} AND ST_X(cl.customer_geogpoint) BETWEEN ${minLng} AND ${maxLng}))`;
  } else if (countryCode) {
    countryFilter = `AND (LOWER(cl.country_code) = '${countryCode}' OR (ST_Y(cl.customer_geogpoint) BETWEEN ${minLat} AND ${maxLat} AND ST_X(cl.customer_geogpoint) BETWEEN ${minLng} AND ${maxLng}))`;
  }

  const zoneLabel = params.zone_label || (countryCode ? countryCode.toUpperCase() : `Lat [${minLat.toFixed(2)}, ${maxLat.toFixed(2)}], Lng [${minLng.toFixed(2)}, ${maxLng.toFixed(2)}]`);
  const userEmail = (typeof Session !== 'undefined' && Session.getActiveUser) ? (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail()) : '';
  const qHeader = buildMapsterQueryHeader(`Censo Real Heatmap Domicilios GPS (${normMonth})`, zoneLabel, userEmail);

  const sql = `
    ${qHeader}
    WITH dmart_orders AS (
      SELECT
        CAST(fo.customer_id AS STRING) AS customer_id,
        COUNT(DISTINCT fo.order_id)    AS orders_count,
        SUM(fo.total_amount)           AS gmv_sum
      FROM \`peya-bi-tools-pro.il_core.fact_orders\` fo
      INNER JOIN (
        SELECT DISTINCT CAST(partner_id AS STRING) AS partner_id
        FROM \`peya-bi-tools-pro.il_core.dim_partner\`
        WHERE is_darkstore = TRUE
      ) dp ON CAST(fo.restaurant.id AS STRING) = dp.partner_id
      WHERE fo.registered_date >= '${normMonth}'
        AND fo.registered_date < DATE_ADD(DATE('${normMonth}'), INTERVAL 1 MONTH)
        AND fo.order_status = 'CONFIRMED'
      GROUP BY 1
    )
    SELECT
      ROUND(ST_Y(cl.customer_geogpoint), 5) AS lat,
      ROUND(ST_X(cl.customer_geogpoint), 5) AS lng,
      COUNT(DISTINCT cl.customer_id)        AS peya_users,
      COALESCE(SUM(d.orders_count), 0)      AS dmart_orders,
      COUNT(DISTINCT d.customer_id)         AS dmart_users
    FROM \`peya-food-and-groceries.automated_tables_reports.qc_coverage_customer_location\` cl
    LEFT JOIN dmart_orders d
      ON CAST(cl.customer_id AS STRING) = d.customer_id
    WHERE cl.month_date = '${normMonth}'
      AND ST_Y(cl.customer_geogpoint) >= ${minLat}
      AND ST_Y(cl.customer_geogpoint) <= ${maxLat}
      AND ST_X(cl.customer_geogpoint) >= ${minLng}
      AND ST_X(cl.customer_geogpoint) <= ${maxLng}
      ${countryFilter}
    GROUP BY 1, 2
    HAVING peya_users > 0 OR dmart_orders > 0;
  `;

  try {
    if (typeof BigQuery === 'undefined' || !BigQuery.Jobs) {
      return { success: false, error: 'Servicio BigQuery no disponible en este entorno.' };
    }

    const request = {
      query: sql,
      useLegacySql: false,
      timeoutMs: 45000
    };
    let response = BigQuery.Jobs.query(request, 'peya-food-and-groceries');
    const jobId = response.jobReference.jobId;

    let waited = 0;
    while (!response.jobComplete && waited < 25) {
      Utilities.sleep(1500);
      response = BigQuery.Jobs.getQueryResults('peya-food-and-groceries', jobId);
      waited++;
    }

    if (!response.jobComplete || !response.rows) {
      return { success: true, points: [], bytesProcessed: 0, monthBytesProcessed: getMonthBytesFromCache() };
    }

    let bytesBilled = 0;
    try {
      const job = BigQuery.Jobs.get('peya-food-and-groceries', jobId);
      if (job && job.statistics && job.statistics.query) {
        bytesBilled = Number(job.statistics.query.totalBytesBilled || job.statistics.query.totalBytesProcessed) || 0;
      }
    } catch(eJob) {
      bytesBilled = Number(response.totalBytesBilled || response.totalBytesProcessed) || 0;
    }
    const totalMonthBytes = addBytesToMonthlyCache(bytesBilled);

    // Auditoría
    try {
      logMapsterTelemetry({
        accion: 'Heatmap Puntos Reales BQ',
        pagina: 'explorer',
        mes: normMonth,
        detalles: `${response.rows.length} puntos GPS extraídos en viewport`,
        bytes_bq: bytesBilled
      });
    } catch(eLog) {}

    const points = response.rows.map(r => {
      const f = r.f || [];
      return {
        lat: Number(f[0].v),
        lng: Number(f[1].v),
        peya_users: Number(f[2].v) || 0,
        dmart_orders: Number(f[3].v) || 0,
        dmart_users: Number(f[4].v) || 0
      };
    });

    return {
      success: true,
      points: points,
      bytesProcessed: bytesBilled,
      monthBytesProcessed: totalMonthBytes
    };
  } catch(err) {
    return { success: false, error: err.message };
  }
}

/**
 * Endpoint on-demand: Calcula usuarios únicos y usuarios Plus dentro de un polígono personalizado
 * dibujado a mano libre o por radio en el mapa (ST_WITHIN + ST_GEOGFROMGEOJSON).
 */
function calculateUsersInCustomPolygon(params) {
  if (!params || !params.geojson) {
    return { success: false, error: 'No se recibió la geometría de la zona personalizada.' };
  }

  const normMonth = normalizeDateStr(params.month_date) || '2026-09-01';
  const countryId = params.country_id ? parseInt(params.country_id, 10) : null;
  const countryCode = params.country_code ? String(params.country_code).trim().toLowerCase() : null;

  let countryFilter = '';
  if (countryId && !isNaN(countryId)) {
    countryFilter = `AND cl.country_id = ${countryId}`;
  } else if (countryCode) {
    countryFilter = `AND LOWER(cl.country_code) = '${countryCode}'`;
  }

  const cleanGeojson = typeof params.geojson === 'string' ? params.geojson : JSON.stringify(params.geojson);
  const zoneLabel = params.zone_label || 'Polígono Libre Personalizado';
  const userEmail = (typeof Session !== 'undefined' && Session.getActiveUser) ? (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail()) : '';
  const qHeader = buildMapsterQueryHeader(`Cálculo de Polígono / Zona Personalizada (${normMonth})`, zoneLabel, userEmail);

  const sql = `
    ${qHeader}
    WITH dmart_users AS (
      SELECT
        CAST(fo.customer_id AS STRING) AS customer_id,
        COUNT(DISTINCT fo.order_id)    AS dmart_orders,
        SUM(fo.total_amount)           AS gmv_amount
      FROM \`peya-bi-tools-pro.il_core.fact_orders\` fo
      INNER JOIN (
        SELECT DISTINCT CAST(partner_id AS STRING) AS partner_id
        FROM \`peya-bi-tools-pro.il_core.dim_partner\`
        WHERE is_darkstore = TRUE
      ) dp ON CAST(fo.restaurant.id AS STRING) = dp.partner_id
      WHERE fo.registered_date >= '${normMonth}'
        AND fo.registered_date < DATE_ADD(DATE('${normMonth}'), INTERVAL 1 MONTH)
        AND fo.order_status = 'CONFIRMED'
      GROUP BY 1
    )
    SELECT
      COUNT(DISTINCT cl.customer_id)                                         AS total_users,
      COUNT(DISTINCT du.customer_id)                                         AS dmart_users,
      COALESCE(SUM(du.dmart_orders), 0)                                     AS total_orders,
      COALESCE(SUM(du.gmv_amount), 0)                                        AS total_gmv,
      COUNT(DISTINCT CASE WHEN cl.is_user_plus = 1 THEN cl.customer_id END) AS plus_users
    FROM \`peya-food-and-groceries.automated_tables_reports.qc_coverage_customer_location\` cl
    LEFT JOIN dmart_users du
      ON CAST(cl.customer_id AS STRING) = du.customer_id
    WHERE cl.month_date = '${normMonth}'
      ${countryFilter}
      AND ST_WITHIN(cl.customer_geogpoint, ST_GEOGFROMGEOJSON('${cleanGeojson.replace(/'/g, "\\'")}'));
  `;

  try {
    if (typeof BigQuery === 'undefined' || !BigQuery.Jobs) {
      return { success: false, error: 'Servicio BigQuery no habilitado en este proyecto Apps Script.' };
    }

    const request = {
      query: sql,
      useLegacySql: false,
      timeoutMs: 45000
    };
    let response = BigQuery.Jobs.query(request, 'peya-food-and-groceries');
    const jobId = response.jobReference.jobId;

    let waited = 0;
    while (!response.jobComplete && waited < 25) {
      Utilities.sleep(1500);
      response = BigQuery.Jobs.getQueryResults('peya-food-and-groceries', jobId);
      waited++;
    }

    if (!response.jobComplete || !response.rows || response.rows.length === 0) {
      return {
        success: true,
        total_users: 0,
        dmart_users: 0,
        total_orders: 0,
        total_gmv: 0,
        penetration_pct: '0.0',
        afv: '0.00',
        plus_users: 0,
        bytesProcessed: 0,
        monthBytesProcessed: getMonthBytesFromCache()
      };
    }

    let bytesBilled = 0;
    try {
      const job = BigQuery.Jobs.get('peya-food-and-groceries', jobId);
      if (job && job.statistics && job.statistics.query) {
        bytesBilled = Number(job.statistics.query.totalBytesBilled || job.statistics.query.totalBytesProcessed) || 0;
      }
    } catch(eJob) {
      bytesBilled = Number(response.totalBytesBilled || response.totalBytesProcessed) || 0;
    }
    const totalMonthBytes = addBytesToMonthlyCache(bytesBilled);

    const row = response.rows[0];
    const totalUsers = Number(row.f[0].v) || 0;
    const dmartUsers = Number(row.f[1].v) || 0;
    const totalOrders = Number(row.f[2].v) || 0;
    const totalGmv = Number(row.f[3].v) || 0;
    const plusUsers = Number(row.f[4].v) || 0;

    const penPct = totalUsers > 0 ? ((dmartUsers / totalUsers) * 100).toFixed(1) : '0.0';
    const realAfv = totalOrders > 0 ? (totalGmv / totalOrders).toFixed(2) : (dmartUsers > 0 ? (totalGmv / dmartUsers).toFixed(2) : '0.00');
    const simDt = '—';
    const simCpo = '—';
    const simCpoAfv = '—';

    try {
      logMapsterTelemetry({
        accion: 'Cálculo Zona Libre BQ',
        pagina: 'explorer',
        tienda_o_pais: countryCode || String(countryId) || '',
        mes: normMonth,
        detalles: `${totalUsers} PeYa, ${dmartUsers} Dmart, ${totalOrders} órdenes`,
        bytes_bq: bytesBilled
      });
    } catch(e) {}

    return {
      success: true,
      total_users: totalUsers,
      dmart_users: dmartUsers,
      total_orders: totalOrders,
      total_gmv: totalGmv,
      penetration_pct: penPct,
      afv: realAfv,
      avg_dt: simDt,
      rider_cpo_dmarts: simCpo,
      cpo_afv_pct: simCpoAfv,
      plus_users: plusUsers,
      bytesProcessed: bytesBilled,
      monthBytesProcessed: totalMonthBytes
    };
  } catch (err) {
    return { success: false, error: err.message };
  }
}

function getWarehousesPolygons(warehouseIds, monthDate) {
  if (!warehouseIds || warehouseIds.length === 0) return [];
  const idArray = Array.isArray(warehouseIds) ? warehouseIds : [warehouseIds];
  const targetIds = new Set(idArray.map(id => String(id).trim()));
  const foundPolygons = [];
  const pendingIds = new Set(targetIds);

  const normMonth = normalizeDateStr(monthDate);
  const sheetRecords = fetchWhsDataFromSheetsApi();
  
  function findMatchingTargetId(r) {
    const rId = String(r.warehouse_id || '').trim();
    const rName = String(r.warehouse_name || '').trim();
    const rNameLower = rName.toLowerCase();
    
    if (pendingIds.has(rId)) return rId;
    if (pendingIds.has(rName)) return rName;

    for (let target of pendingIds) {
      const tLower = target.toLowerCase();
      if (rId && (target === rId || target.startsWith(rId + '_') || target.includes('_' + rId + '_') || target.endsWith('_' + rId) || rId.includes(target) || target.includes(rId))) {
        return target;
      }
      if (rName && (tLower === rNameLower || tLower.includes(rNameLower) || rNameLower.includes(tLower))) {
        return target;
      }
    }
    return null;
  }

  function extractBestGeojson(r) {
    if (r.geojson) return r.geojson;
    if (r.whs_unified_geojson) return r.whs_unified_geojson;
    if (r.partners_detail && Array.isArray(r.partners_detail)) {
      for (let p of r.partners_detail) {
        if (p.geojson || p.shape_geojson) {
          return p.geojson || p.shape_geojson;
        }
      }
    }
    return null;
  }

  // 1. Coincidencia estricta de mes y almacén
  sheetRecords.forEach(r => {
    if (!r.geojson && !r.whs_unified_geojson && (!r.partners_detail || r.partners_detail.length === 0)) return;
    if (normMonth && r.month_date && r.month_date !== normMonth) return;

    const matchedId = findMatchingTargetId(r);
    if (matchedId) {
      foundPolygons.push({
        warehouse_id: matchedId,
        real_id: r.warehouse_id,
        warehouse_name: r.warehouse_name,
        country: r.country,
        lat: r.lat,
        lng: r.lng,
        coverage_area_km2: r.coverage_area_km2,
        geojson: extractBestGeojson(r),
        whs_unified_geojson: r.whs_unified_geojson,
        whs_unified_area_km2: r.whs_unified_area_km2,
        partners_detail: r.partners_detail || []
      });
      pendingIds.delete(matchedId);
    }
  });

  // 2. Si no se encontró shape en ese mes específico, tomar el disponible de cualquier mes
  if (pendingIds.size > 0) {
    sheetRecords.forEach(r => {
      if (!r.geojson && !r.whs_unified_geojson && (!r.partners_detail || r.partners_detail.length === 0)) return;
      const matchedId = findMatchingTargetId(r);
      if (matchedId) {
        foundPolygons.push({
          warehouse_id: matchedId,
          real_id: r.warehouse_id,
          warehouse_name: r.warehouse_name,
          country: r.country,
          lat: r.lat,
          lng: r.lng,
          coverage_area_km2: r.coverage_area_km2,
          geojson: extractBestGeojson(r),
          whs_unified_geojson: r.whs_unified_geojson,
          whs_unified_area_km2: r.whs_unified_area_km2,
          partners_detail: r.partners_detail || []
        });
        pendingIds.delete(matchedId);
      }
    });
  }

  return foundPolygons;
}

/**
 * 3. Obtiene las métricas 360° desde "2. WHS orders" para los WHS seleccionados
 */
function getStoreTotalMetrics(warehouseIds, monthDate) {
  if (!warehouseIds || warehouseIds.length === 0) return null;
  const idArray = Array.isArray(warehouseIds) ? warehouseIds : [warehouseIds];
  const targetIds = new Set(idArray.map(id => String(id).trim()));

  const normMonth = normalizeDateStr(monthDate);
  const allOrdersRecords = fetchWhsOrdersFromSheetsApi();

  // Filtrar registros que coincidan con mes y almacenes seleccionados
  const matched = allOrdersRecords.filter(r => 
    targetIds.has(r.warehouse_id) && (!normMonth || r.month_date === normMonth)
  );

  if (matched.length === 0) {
    return {
      total_whs: idArray.length,
      total_orders: 0,
      total_net_sales: 0,
      afv_aov_amount: 0,
      total_units_sold: 0,
      basket_size_units: 0,
      total_discounts: 0,
      discount_intensity_pct: 0,
      uf_orders: 0,
      uf_orders_share_pct: 0,

      peya_users: 0,
      dmart_users: 0,
      penetration_pct: 0,
      monthly_frequency: 0,
      core_users: 0,
      core_users_pct: 0,
      high_income_users: 0,
      high_income_users_pct: 0,
      uf_users: 0,
      uf_users_penetration_pct: 0,

      seamless_orders: 0,
      seamless_delivery_pct: 0,
      fail_rate: 0,
      fail_rate_pct: 0,
      order_late: 0,
      order_late_pct: 0,
      avg_delivery_time_min: 0,
      order_late_10_count: 0,
      pct_late_10: 0,
      picking_time: 0,
      assignment_time: 0,
      inaccuracy_rate_pct: 0
    };
  }

  // Desglose individual de cada tienda para tablas comparativas por columnas
  const storesData = matched.map(row => ({
    warehouse_id: row.warehouse_id,
    warehouse_name: row.warehouse_name,
    city: row.city,
    country: row.country,
    total_orders: row.total_orders,
    total_net_sales: row.total_net_sales,
    afv_aov_amount: row.afv_aov_amount,
    total_units_sold: row.total_units_sold,
    basket_size_units: row.basket_size_units,
    total_discounts: row.total_discounts,
    discount_intensity_pct: row.discount_intensity_pct,
    uf_orders: row.uf_orders,
    uf_orders_share_pct: row.uf_orders_share_pct,

    peya_users: row.peya_users,
    covered_maus: row.covered_maus || 0,
    dmart_users: row.dmart_users,
    penetration_pct: row.penetration_pct,
    monthly_frequency: row.monthly_frequency,
    core_users: row.core_users,
    core_users_pct: row.core_users_pct,
    high_income_users: row.high_income_users,
    high_income_users_pct: row.high_income_users_pct,
    uf_users: row.uf_users,
    uf_users_penetration_pct: row.uf_users_penetration_pct,

    seamless_orders: row.seamless_orders,
    seamless_delivery_pct: row.seamless_delivery_pct,
    fail_rate: row.fail_rate,
    fail_rate_pct: row.fail_rate_pct,
    order_late: row.order_late,
    order_late_pct: row.order_late_pct,
    avg_delivery_time_min: row.avg_delivery_time_min,
    order_late_10_count: row.order_late_10_count,
    pct_late_10: row.pct_late_10,
    picking_time: row.picking_time,
    assignment_time: row.assignment_time,
    inaccuracy_rate_pct: row.inaccuracy_rate_pct,
    rider_cpo_dmarts: Number(row.rider_cpo_dmarts || 0),
    cpo_afv_pct: Number(row.cpo_afv_pct || 0)
  }));

  // 1 Tienda seleccionada: Retornar sus valores exactos de la fila
  if (matched.length === 1) {
    const row = matched[0];
    const cpoSingle = Number(row.rider_cpo_dmarts || 0);
    const cpoAfvSingle = Number(row.cpo_afv_pct || 0);

    return {
      total_whs: 1,
      warehouse_name: row.warehouse_name,
      stores: storesData,
      total_orders: row.total_orders,
      total_net_sales: row.total_net_sales,
      afv_aov_amount: row.afv_aov_amount,
      total_units_sold: row.total_units_sold,
      basket_size_units: row.basket_size_units,
      total_discounts: row.total_discounts,
      discount_intensity_pct: row.discount_intensity_pct,
      uf_orders: row.uf_orders,
      uf_orders_share_pct: row.uf_orders_share_pct,

      peya_users: row.peya_users,
      dmart_users: row.dmart_users,
      penetration_pct: row.penetration_pct,
      monthly_frequency: row.monthly_frequency,
      core_users: row.core_users,
      core_users_pct: row.core_users_pct,
      high_income_users: row.high_income_users,
      high_income_users_pct: row.high_income_users_pct,
      uf_users: row.uf_users,
      uf_users_penetration_pct: row.uf_users_penetration_pct,

      seamless_orders: row.seamless_orders,
      seamless_delivery_pct: row.seamless_delivery_pct,
      fail_rate: row.fail_rate,
      fail_rate_pct: row.fail_rate_pct,
      order_late: row.order_late,
      order_late_pct: row.order_late_pct,
      avg_delivery_time_min: row.avg_delivery_time_min,
      order_late_10_count: row.order_late_10_count,
      pct_late_10: row.pct_late_10,
      picking_time: row.picking_time,
      assignment_time: row.assignment_time,
      inaccuracy_rate_pct: row.inaccuracy_rate_pct,
      rider_cpo_dmarts: cpoSingle,
      cpo_afv_pct: cpoAfvSingle
    };
  }

  // Múltiples tiendas seleccionadas: Consolidación y promedios ponderados
  const sumOrders = matched.reduce((a, b) => a + b.total_orders, 0);
  const sumNetSales = matched.reduce((a, b) => a + b.total_net_sales, 0);
  const sumUnits = matched.reduce((a, b) => a + b.total_units_sold, 0);
  const sumDiscounts = matched.reduce((a, b) => a + b.total_discounts, 0);
  const sumUfOrders = matched.reduce((a, b) => a + b.uf_orders, 0);
  const sumPeyaUsers = matched.reduce((a, b) => a + b.peya_users, 0);
  const sumDmartUsers = matched.reduce((a, b) => a + b.dmart_users, 0);
  const sumCoreUsers = matched.reduce((a, b) => a + b.core_users, 0);
  const sumHighIncome = matched.reduce((a, b) => a + b.high_income_users, 0);
  const sumUfUsers = matched.reduce((a, b) => a + b.uf_users, 0);
  const sumSeamless = matched.reduce((a, b) => a + b.seamless_orders, 0);
  const sumFailRate = matched.reduce((a, b) => a + b.fail_rate, 0);
  const sumOrderLate = matched.reduce((a, b) => a + b.order_late, 0);
  const sumOrderLate10 = matched.reduce((a, b) => a + b.order_late_10_count, 0);
  const sumComplaints = matched.reduce((a, b) => a + b.complaint_orders, 0);

  const aov = sumOrders > 0 ? Number((sumNetSales / sumOrders).toFixed(2)) : 0;
  const basketSize = sumOrders > 0 ? Number((sumUnits / sumOrders).toFixed(1)) : 0;
  const discountInt = (sumNetSales + sumDiscounts) > 0 ? Number(((sumDiscounts / (sumNetSales + sumDiscounts)) * 100).toFixed(1)) : 0;
  const ufShare = sumOrders > 0 ? Number(((sumUfOrders / sumOrders) * 100).toFixed(1)) : 0;

  const penPct = sumPeyaUsers > 0 ? Number(((sumDmartUsers / sumPeyaUsers) * 100).toFixed(1)) : 0;
  const freq = sumDmartUsers > 0 ? Number((sumOrders / sumDmartUsers).toFixed(2)) : 0;
  const corePct = sumDmartUsers > 0 ? Number(((sumCoreUsers / sumDmartUsers) * 100).toFixed(1)) : 0;
  const highIncPct = sumDmartUsers > 0 ? Number(((sumHighIncome / sumDmartUsers) * 100).toFixed(1)) : 0;
  const ufUsersPen = sumDmartUsers > 0 ? Number(((sumUfUsers / sumDmartUsers) * 100).toFixed(1)) : 0;

  const seamlessPct = sumOrders > 0 ? Number(((sumSeamless / sumOrders) * 100).toFixed(1)) : 0;
  const failRatePct = sumOrders > 0 ? Number(((sumFailRate / sumOrders) * 100).toFixed(1)) : 0;
  const orderLatePct = sumOrders > 0 ? Number(((sumOrderLate / sumOrders) * 100).toFixed(1)) : 0;
  const pctLate10 = sumOrders > 0 ? Number(((sumOrderLate10 / sumOrders) * 100).toFixed(1)) : 0;
  const inaccuracyRate = sumOrders > 0 ? Number(((sumComplaints / sumOrders) * 100).toFixed(1)) : 0;

  const avgDt = matched.length > 0 ? Number((matched.reduce((a, b) => a + b.avg_delivery_time_min, 0) / matched.length).toFixed(1)) : 0;
  const avgPicking = matched.length > 0 ? Number((matched.reduce((a, b) => a + b.picking_time, 0) / matched.length).toFixed(1)) : 0;
  const avgAssignment = matched.length > 0 ? Number((matched.reduce((a, b) => a + b.assignment_time, 0) / matched.length).toFixed(1)) : 0;

  return {
    total_whs: matched.length,
    stores: storesData,
    total_orders: sumOrders,
    total_net_sales: Number(sumNetSales.toFixed(2)),
    afv_aov_amount: aov,
    total_units_sold: sumUnits,
    basket_size_units: basketSize,
    total_discounts: Number(sumDiscounts.toFixed(2)),
    discount_intensity_pct: discountInt,
    uf_orders: sumUfOrders,
    uf_orders_share_pct: ufShare,

    peya_users: sumPeyaUsers,
    dmart_users: sumDmartUsers,
    penetration_pct: penPct,
    monthly_frequency: freq,
    core_users: sumCoreUsers,
    core_users_pct: corePct,
    high_income_users: sumHighIncome,
    high_income_users_pct: highIncPct,
    uf_users: sumUfUsers,
    uf_users_penetration_pct: ufUsersPen,

    seamless_orders: sumSeamless,
    seamless_delivery_pct: seamlessPct,
    fail_rate: sumFailRate,
    fail_rate_pct: failRatePct,
    order_late: sumOrderLate,
    order_late_pct: orderLatePct,
    avg_delivery_time_min: avgDt,
    order_late_10_count: sumOrderLate10,
    pct_late_10: pctLate10,
    picking_time: avgPicking,
    assignment_time: avgAssignment,
    inaccuracy_rate_pct: inaccuracyRate,
    rider_cpo_dmarts: 0,
    cpo_afv_pct: 0
  };
}

function queryBigQueryRings(sql, projectId = 'peya-food-and-groceries') {
  if (typeof BigQuery === 'undefined' || !BigQuery.Jobs) {
    return null;
  }
  try {
    const request = {
      query: sql,
      useLegacySql: false,
      timeoutMs: 30000
    };
    let response = BigQuery.Jobs.query(request, projectId);
    const jobId = response.jobReference.jobId;

    let waited = 0;
    while (!response.jobComplete && waited < 15) {
      Utilities.sleep(1500);
      response = BigQuery.Jobs.getQueryResults(projectId, jobId);
      waited++;
    }
    if (!response.jobComplete || !response.rows) return null;

    const schema = response.schema.fields.map(f => f.name);
    return response.rows.map(r => {
      const o = {};
      r.f.forEach((cell, i) => { o[schema[i]] = cell.v; });
      return o;
    });
  } catch(e) {
    console.warn('[BigQuery Rings Helper] Aviso:', e.message);
    return null;
  }
}

/**
 * 4. Análisis por Anillos (Multi-tienda) — Consulta directa a Google Sheets "3. Rings Data"
 */
function getMultipleStoreRingsData(warehouseIds, monthDate) {
  if (!warehouseIds || warehouseIds.length === 0) return [];
  const idArray = Array.isArray(warehouseIds) ? warehouseIds : [warehouseIds];
  const targetIds = new Set(idArray.map(id => String(id).trim()));

  // 1. PRIORIDAD TOTAL: Leer directo desde la pestaña oficial de Google Sheets "3. Rings Data" (0 ms, 0 costo BQ)
  try {
    const sheetRings = fetchRingsDataFromSheetsApi();
    if (sheetRings && sheetRings.length > 0) {
      const filtered = sheetRings.filter(r => targetIds.has(String(r.warehouse_id).trim()));
      if (filtered.length > 0) {
        return filtered;
      }
    }
  } catch(eSheet) {
    console.warn('[getRingsData Sheets] Aviso leyendo de Sheets:', eSheet.message);
  }

  const allWhs = fetchWhsDataFromSheetsApi();
  const matchedWhs = allWhs.filter(w => targetIds.has(String(w.warehouse_id).trim()));
  const whNames = matchedWhs.map(w => w.warehouse_name).filter(Boolean);

  try {
    const normMonth = normalizeDateStr(monthDate) || '2026-10-01';
    const namesFilter = whNames.map(n => `'${n.replace(/'/g, "\\'")}'`).join(',');
    const idsFilter = Array.from(targetIds).map(id => `'${id.replace(/'/g, "\\'")}'`).join(',');

    const zoneLabel = whNames && whNames.length > 0 ? whNames.join(', ') : 'Locales Seleccionados';
    const userEmail = (typeof Session !== 'undefined' && Session.getActiveUser) ? (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail()) : '';
    const qHeader = buildMapsterQueryHeader(`Cálculo Anillos Nativos BQ (${normMonth})`, zoneLabel, userEmail);

    // LÓGICA OFICIAL NATIVA: Calculada directamente desde las fuentes primarias de Delivery Hero / PedidosYa
    const sql = `
      ${qHeader}
      WITH store_shapes_historical AS (
        SELECT
          dl.warehouse_id,
          dl.warehouse_name,
          dl.country_name AS country,
          dl.store_geopoint,
          ps.month_date,
          ps.partner_shape AS full_shape
        FROM (
          SELECT
            dp.warehouse_id,
            dp.warehouse_name,
            dp.country.country_name AS country_name,
            CAST(dp.partner_id AS STRING) AS partner_id,
            ST_GEOGPOINT(dp.address.longitude, dp.address.latitude) AS store_geopoint
          FROM \`peya-bi-tools-pro.il_core.dim_partner\` dp
          WHERE dp.is_darkstore = TRUE
            ${namesFilter.length > 0 ? `AND (dp.warehouse_name IN (${namesFilter}) OR dp.warehouse_id IN (${idsFilter}))` : ''}
        ) dl
        JOIN \`peya-food-and-groceries.automated_tables_reports.qc_coverage_partner_shapes\` ps
          ON dl.partner_id = CAST(ps.partner_id AS STRING)
          AND ps.month_date = '${normMonth}'
      ),

      users_locations_raw AS (
        SELECT
          CAST(cl.customer_id AS STRING) AS customer_id,
          cl.month_date,
          ss.warehouse_id,
          ss.warehouse_name,
          ss.country,
          ST_DISTANCE(cl.customer_geogpoint, ss.store_geopoint) AS dist_mts
        FROM \`peya-food-and-groceries.automated_tables_reports.qc_coverage_customer_location\` cl
        JOIN store_shapes_historical ss
          ON ST_WITHIN(cl.customer_geogpoint, ss.full_shape)
          AND cl.month_date = ss.month_date
        WHERE cl.month_date = '${normMonth}'
      ),

      users_locations AS (
        SELECT
          customer_id, month_date, warehouse_id, warehouse_name, country,
          CASE
            WHEN dist_mts <= 1000  THEN 1
            WHEN dist_mts <= 2000  THEN 2
            WHEN dist_mts <= 3000  THEN 3
            WHEN dist_mts <= 4000  THEN 4
            WHEN dist_mts <= 5000  THEN 5
            WHEN dist_mts <= 6000  THEN 6
            WHEN dist_mts <= 7000  THEN 7
            ELSE 8
          END AS anillo_order,
          CASE
            WHEN dist_mts <= 1000  THEN '< 1 KM'
            WHEN dist_mts <= 2000  THEN '1-2 KM'
            WHEN dist_mts <= 3000  THEN '2-3 KM'
            WHEN dist_mts <= 4000  THEN '3-4 KM'
            WHEN dist_mts <= 5000  THEN '4-5 KM'
            WHEN dist_mts <= 6000  THEN '5-6 KM'
            WHEN dist_mts <= 7000  THEN '6-7 KM'
            ELSE '> 7 KM'
          END AS anillo
        FROM (
          SELECT *,
            ROW_NUMBER() OVER (
              PARTITION BY customer_id, month_date
              ORDER BY dist_mts ASC
            ) AS store_rank
          FROM users_locations_raw
        )
        WHERE store_rank = 1
      ),

      orders_base AS (
        SELECT
          order_id,
          CAST(customer_id AS STRING) AS customer_id,
          warehouse_id,
          DATE_TRUNC(order_date, MONTH) AS month_date,
          SUM(fulfilled_quantity) AS units_sold_dmart,
          SUM(total_amount_net_with_discount_eur) AS net_sales_dmart
        FROM \`peya-datamarts-pro.dm_dmarts.customer_orders_sku_level\`
        WHERE DATE_TRUNC(order_date, MONTH) = '${normMonth}'
          AND state = 'CONFIRMED'
          ${idsFilter.length > 0 ? `AND warehouse_id IN (${idsFilter})` : ''}
        GROUP BY 1, 2, 3, 4
      ),

      timings_filtered AS (
        SELECT
          order_id,
          actual_dt_min,
          SAFE_CAST(is_order_late_10 AS INT64) AS is_order_late_10
        FROM \`peya-delivery-and-support.automated_tables_reports.dmarts_timings\`
        WHERE DATE_TRUNC(created_date, MONTH) = '${normMonth}'
      ),

      orders_enriched AS (
        SELECT
          o.order_id, o.customer_id, o.warehouse_id, o.month_date,
          o.units_sold_dmart, o.net_sales_dmart,
          t.actual_dt_min, t.is_order_late_10,
          ul.anillo_order,
          ul.anillo
        FROM orders_base o
        LEFT JOIN timings_filtered t
          ON o.order_id = t.order_id
        JOIN users_locations ul
          ON o.customer_id = ul.customer_id
          AND o.warehouse_id = ul.warehouse_id
          AND o.month_date = ul.month_date
      ),

      covered_by_ring AS (
        SELECT
          warehouse_id, warehouse_name, country, month_date, anillo_order, anillo,
          COUNT(DISTINCT customer_id) AS Covered_MAUs
        FROM users_locations
        GROUP BY 1, 2, 3, 4, 5, 6
      ),

      dmart_covered_by_ring AS (
        SELECT
          warehouse_id, month_date, anillo_order, anillo,
          COUNT(DISTINCT customer_id) AS Dmart_MAUs_Covered,
          COUNT(DISTINCT order_id) AS dmart_orders,
          SUM(units_sold_dmart) AS units_sold_dmart,
          SUM(net_sales_dmart) AS net_sales_dmart,
          COUNT(DISTINCT CASE WHEN actual_dt_min IS NOT NULL THEN order_id END) AS total_orders_timings,
          SUM(actual_dt_min) AS sum_delivery_time_min,
          SUM(is_order_late_10) AS is_order_late_10
        FROM orders_enriched
        GROUP BY 1, 2, 3, 4
      )

      SELECT
        cbr.country,
        cbr.warehouse_name,
        cbr.anillo_order,
        cbr.anillo,
        COALESCE(cbr.Covered_MAUs, 0) AS covered_maus,
        COALESCE(dcr.Dmart_MAUs_Covered, 0) AS dmart_maus_covered,
        0 AS dmart_maus_uncovered,
        COALESCE(dcr.dmart_orders, 0) AS dmart_orders,
        ROUND(SAFE_DIVIDE(COALESCE(dcr.Dmart_MAUs_Covered, 0), NULLIF(cbr.Covered_MAUs, 0)) * 100, 1) AS penetration_pct,
        ROUND(COALESCE(dcr.net_sales_dmart, 0), 2) AS net_sales,
        ROUND(COALESCE(dcr.units_sold_dmart, 0), 0) AS units_sold,
        ROUND(SAFE_DIVIDE(dcr.net_sales_dmart, NULLIF(dcr.dmart_orders, 0)), 2) AS aov,
        ROUND(SAFE_DIVIDE(dcr.dmart_orders, NULLIF(dcr.Dmart_MAUs_Covered, 0)), 2) AS frequency,
        ROUND(SAFE_DIVIDE(dcr.units_sold_dmart, NULLIF(dcr.Dmart_MAUs_Covered, 0)), 1) AS units_per_customer,
        COALESCE(dcr.total_orders_timings, 0) AS orders_with_timing,
        ROUND(SAFE_DIVIDE(dcr.sum_delivery_time_min, NULLIF(dcr.total_orders_timings, 0)), 1) AS avg_dt_min,
        COALESCE(dcr.is_order_late_10, 0) AS late_orders,
        ROUND(SAFE_DIVIDE(dcr.is_order_late_10, NULLIF(dcr.total_orders_timings, 0)) * 100, 1) AS pct_late,
        0 AS orders_dt_35,
        0 AS pct_dt_35,
        0 AS to_customer_time,
        0 AS to_customer_time_orders,
        0 AS to_customer_over_25_min,
        0 AS to_customer_20_25_min
      FROM covered_by_ring cbr
      LEFT JOIN dmart_covered_by_ring dcr
        ON cbr.warehouse_id = dcr.warehouse_id
        AND cbr.month_date = dcr.month_date
        AND cbr.anillo_order = dcr.anillo_order
      ORDER BY cbr.warehouse_name, cbr.anillo_order
    `;

    const bqRows = queryBigQueryRings(sql);
    if (bqRows && bqRows.length > 0) {
      return bqRows.map(r => {
        const matched = matchedWhs.find(w => w.warehouse_name === r.warehouse_name) || {};
        return {
          warehouse_id: matched.warehouse_id || r.warehouse_name,
          warehouse_name: r.warehouse_name,
          anillo_order: Number(r.anillo_order) || 1,
          anillo: r.anillo,
          covered_maus: Number(r.covered_maus) || 0,
          dmart_maus_covered: Number(r.dmart_maus_covered) || 0,
          dmart_maus_uncovered: Number(r.dmart_maus_uncovered) || 0,
          penetration_pct: Number(r.penetration_pct) || 0,
          dmart_orders: Number(r.dmart_orders) || 0,
          net_sales: Number(r.net_sales) || 0,
          units_sold: Number(r.units_sold) || 0,
          aov: Number(r.aov) || 0,
          frequency: Number(r.frequency) || 0,
          units_per_customer: Number(r.units_per_customer) || 0,
          orders_with_timing: Number(r.orders_with_timing) || 0,
          avg_dt_min: Number(r.avg_dt_min) || 0,
          late_orders: Number(r.late_orders) || 0,
          pct_late: Number(r.pct_late) || 0,
          orders_dt_35: Number(r.orders_dt_35) || 0,
          pct_dt_35: Number(r.pct_dt_35) || 0,
          to_customer_time: Number(r.to_customer_time) || 0,
          to_customer_time_orders: Number(r.to_customer_time_orders) || 0,
          to_customer_over_25_min: Number(r.to_customer_over_25_min) || 0,
          to_customer_20_25_min: Number(r.to_customer_20_25_min) || 0
        };
      });
    }
  } catch (err) {
    console.warn('[Rings] Error procesando anillos:', err.message);
  }

  // Si no hay datos registrados en Google Sheets ni BigQuery, devolver array vacío sin inventar supuestos
  return [];
}

/**
 * Registro de polos urbanos de expansión en Latam (ciudades y zonas de marketplace sin darkstore de supermercado)
 */
const LATAM_EXPANSION_HUBS = [
  // Argentina - Gran Buenos Aires no cubierto y PBA Interior
  { name: 'Mar del Plata Centro', country: 'Argentina', lat: -38.0055, lng: -57.5562, maus: 12500, radiusKm: 6.5 },
  { name: 'Mar del Plata Güemes/Puerto', country: 'Argentina', lat: -38.0310, lng: -57.5450, maus: 8200, radiusKm: 5.0 },
  { name: 'Bahía Blanca Centro', country: 'Argentina', lat: -38.7183, lng: -62.2663, maus: 9400, radiusKm: 5.5 },
  { name: 'Tandil Centro', country: 'Argentina', lat: -37.3217, lng: -59.1332, maus: 6800, radiusKm: 4.5 },
  { name: 'San Nicolás de los Arroyos', country: 'Argentina', lat: -33.3335, lng: -60.2110, maus: 5200, radiusKm: 4.0 },
  { name: 'Pergamino Centro', country: 'Argentina', lat: -33.8967, lng: -60.5739, maus: 4600, radiusKm: 3.8 },
  { name: 'Junín Centro', country: 'Argentina', lat: -34.5838, lng: -60.9433, maus: 4400, radiusKm: 3.8 },
  { name: 'Zárate Centro', country: 'Argentina', lat: -34.0967, lng: -59.0286, maus: 5500, radiusKm: 4.0 },
  { name: 'Campana Centro', country: 'Argentina', lat: -34.1687, lng: -58.9591, maus: 5100, radiusKm: 4.0 },
  { name: 'Luján Centro', country: 'Argentina', lat: -34.5703, lng: -59.1050, maus: 4800, radiusKm: 4.0 },
  { name: 'Quilmes Centro / Bernal', country: 'Argentina', lat: -34.7242, lng: -58.2525, maus: 14200, radiusKm: 6.0 },
  { name: 'Berazategui Centro', country: 'Argentina', lat: -34.7633, lng: -58.2114, maus: 8500, radiusKm: 5.0 },
  { name: 'Lanús Oeste / Escalada', country: 'Argentina', lat: -34.7042, lng: -58.3908, maus: 12000, radiusKm: 5.5 },
  { name: 'Banfield / Lomas Centro', country: 'Argentina', lat: -34.7611, lng: -58.3972, maus: 13500, radiusKm: 5.5 },
  { name: 'Adrogué / Burzaco', country: 'Argentina', lat: -34.7981, lng: -58.3917, maus: 7800, radiusKm: 4.8 },
  { name: 'Monte Grande / Canning', country: 'Argentina', lat: -34.8214, lng: -58.4686, maus: 8900, radiusKm: 5.5 },
  { name: 'Morón Centro / Castelar', country: 'Argentina', lat: -34.6533, lng: -58.6197, maus: 14000, radiusKm: 6.0 },
  { name: 'Merlo Centro', country: 'Argentina', lat: -34.6653, lng: -58.7286, maus: 9200, radiusKm: 5.0 },
  { name: 'Moreno Centro', country: 'Argentina', lat: -34.6508, lng: -58.7911, maus: 8800, radiusKm: 5.0 },
  { name: 'San Justo / Ramos Mejía', country: 'Argentina', lat: -34.6736, lng: -58.5628, maus: 15500, radiusKm: 6.0 },
  { name: 'Tigre Centro / Rincón', country: 'Argentina', lat: -34.4260, lng: -58.5796, maus: 9800, radiusKm: 5.5 },
  { name: 'Escobar / Maschwitz', country: 'Argentina', lat: -34.3492, lng: -58.7936, maus: 7400, radiusKm: 5.0 },
  { name: 'Pilar Centro / Km 50', country: 'Argentina', lat: -34.4586, lng: -58.9142, maus: 11000, radiusKm: 6.0 },

  // Argentina - Provincias Clave
  { name: 'Santa Fe Capital Centro', country: 'Argentina', lat: -31.6333, lng: -60.7000, maus: 11500, radiusKm: 6.0 },
  { name: 'Rafaela Centro', country: 'Argentina', lat: -31.2503, lng: -61.4867, maus: 4800, radiusKm: 4.0 },
  { name: 'Venado Tuerto', country: 'Argentina', lat: -33.7456, lng: -61.9689, maus: 3900, radiusKm: 3.5 },
  { name: 'Río Cuarto Centro', country: 'Argentina', lat: -33.1307, lng: -64.3499, maus: 7600, radiusKm: 5.0 },
  { name: 'Villa María Centro', country: 'Argentina', lat: -32.4075, lng: -63.2403, maus: 4900, radiusKm: 4.0 },
  { name: 'Villa Carlos Paz', country: 'Argentina', lat: -31.4241, lng: -64.4978, maus: 5800, radiusKm: 4.5 },
  { name: 'Mendoza Godoy Cruz / Guaymallén', country: 'Argentina', lat: -32.9167, lng: -68.8333, maus: 13500, radiusKm: 6.0 },
  { name: 'San Rafael Centro', country: 'Argentina', lat: -34.6177, lng: -68.3301, maus: 5400, radiusKm: 4.5 },
  { name: 'San Juan Capital Centro', country: 'Argentina', lat: -31.5375, lng: -68.5364, maus: 9200, radiusKm: 5.5 },
  { name: 'San Luis Capital', country: 'Argentina', lat: -33.2950, lng: -66.3356, maus: 6100, radiusKm: 4.5 },
  { name: 'Salta Capital Centro', country: 'Argentina', lat: -24.7859, lng: -65.4117, maus: 12000, radiusKm: 6.0 },
  { name: 'San Salvador de Jujuy', country: 'Argentina', lat: -24.1858, lng: -65.2995, maus: 7200, radiusKm: 4.8 },
  { name: 'San Miguel de Tucumán Centro', country: 'Argentina', lat: -26.8241, lng: -65.2226, maus: 14500, radiusKm: 6.5 },
  { name: 'Santiago del Estero Capital', country: 'Argentina', lat: -27.7951, lng: -64.2615, maus: 6900, radiusKm: 4.8 },
  { name: 'Neuquén Capital Centro', country: 'Argentina', lat: -38.9516, lng: -68.0591, maus: 11000, radiusKm: 5.8 },
  { name: 'Cipolletti / General Roca', country: 'Argentina', lat: -38.9889, lng: -67.9944, maus: 7500, radiusKm: 5.0 },
  { name: 'Bariloche Centro', country: 'Argentina', lat: -41.1335, lng: -71.3103, maus: 8500, radiusKm: 5.0 },
  { name: 'Comodoro Rivadavia Centro', country: 'Argentina', lat: -45.8641, lng: -67.4966, maus: 7100, radiusKm: 4.8 },
  { name: 'Trelew / Puerto Madryn', country: 'Argentina', lat: -43.2490, lng: -65.3051, maus: 5600, radiusKm: 4.5 },
  { name: 'Posadas Centro', country: 'Argentina', lat: -27.3671, lng: -55.8961, maus: 8200, radiusKm: 5.0 },
  { name: 'Corrientes Capital', country: 'Argentina', lat: -27.4692, lng: -58.8306, maus: 8900, radiusKm: 5.2 },
  { name: 'Resistencia Centro', country: 'Argentina', lat: -27.4514, lng: -58.9867, maus: 9100, radiusKm: 5.2 },
  { name: 'Paraná Centro', country: 'Argentina', lat: -31.7333, lng: -60.5333, maus: 8400, radiusKm: 5.0 },

  // Chile - Ciudades Clave de Expansión
  { name: 'Gran Valparaíso / Viña del Mar', country: 'Chile', lat: -33.0246, lng: -71.5518, maus: 16000, radiusKm: 7.0 },
  { name: 'Quilpué / Villa Alemana', country: 'Chile', lat: -33.0458, lng: -71.4428, maus: 7800, radiusKm: 5.0 },
  { name: 'Gran Concepción / Talcahuano', country: 'Chile', lat: -36.8270, lng: -73.0503, maus: 15500, radiusKm: 7.0 },
  { name: 'San Pedro de la Paz / Coronel', country: 'Chile', lat: -36.8458, lng: -73.1044, maus: 8200, radiusKm: 5.0 },
  { name: 'La Serena / Coquimbo', country: 'Chile', lat: -29.9533, lng: -71.3395, maus: 11500, radiusKm: 6.0 },
  { name: 'Antofagasta Centro', country: 'Chile', lat: -23.6509, lng: -70.3975, maus: 12800, radiusKm: 6.5 },
  { name: 'Iquique Centro', country: 'Chile', lat: -20.2133, lng: -70.1503, maus: 8600, radiusKm: 5.0 },
  { name: 'Rancagua Centro / Machalí', country: 'Chile', lat: -34.1708, lng: -70.7444, maus: 9500, radiusKm: 5.5 },
  { name: 'Talca Centro', country: 'Chile', lat: -35.4264, lng: -71.6554, maus: 7900, radiusKm: 5.0 },
  { name: 'Chillán Centro', country: 'Chile', lat: -36.6066, lng: -72.1034, maus: 6800, radiusKm: 4.5 },
  { name: 'Temuco Centro', country: 'Chile', lat: -38.7359, lng: -72.5904, maus: 10500, radiusKm: 5.5 },
  { name: 'Valdivia Centro', country: 'Chile', lat: -39.8142, lng: -73.2459, maus: 6500, radiusKm: 4.5 },
  { name: 'Osorno Centro', country: 'Chile', lat: -40.5739, lng: -73.1335, maus: 5900, radiusKm: 4.0 },
  { name: 'Puerto Montt / Puerto Varas', country: 'Chile', lat: -41.4693, lng: -72.9424, maus: 8800, radiusKm: 5.2 },
  { name: 'Santiago Sur / San Bernardo / Buin', country: 'Chile', lat: -33.5922, lng: -70.7044, maus: 12500, radiusKm: 6.0 },
  { name: 'Santiago Poniente / Maipú Sur', country: 'Chile', lat: -33.5111, lng: -70.7583, maus: 14000, radiusKm: 6.0 },

  // Uruguay
  { name: 'Maldonado / Punta del Este', country: 'Uruguay', lat: -34.9089, lng: -54.9583, maus: 9200, radiusKm: 6.0 },
  { name: 'Ciudad de la Costa / El Pinar', country: 'Uruguay', lat: -34.8250, lng: -55.9500, maus: 7800, radiusKm: 5.5 },
  { name: 'Las Piedras / Progreso', country: 'Uruguay', lat: -34.7267, lng: -56.2194, maus: 6200, radiusKm: 4.8 },
  { name: 'Paysandú Centro', country: 'Uruguay', lat: -32.3214, lng: -58.0756, maus: 4600, radiusKm: 4.0 },
  { name: 'Salto Centro', country: 'Uruguay', lat: -31.3833, lng: -57.9667, maus: 5100, radiusKm: 4.2 },
  { name: 'Rivera Centro', country: 'Uruguay', lat: -30.9053, lng: -55.5508, maus: 4200, radiusKm: 3.8 },
  { name: 'Colonia del Sacramento', country: 'Uruguay', lat: -34.4626, lng: -57.8400, maus: 3500, radiusKm: 3.5 },

  // Perú
  { name: 'Arequipa Centro / Cayma', country: 'Perú', lat: -16.4090, lng: -71.5375, maus: 15500, radiusKm: 6.5 },
  { name: 'Trujillo Centro / Víctor Larco', country: 'Perú', lat: -8.1116, lng: -79.0287, maus: 14000, radiusKm: 6.0 },
  { name: 'Chiclayo Centro', country: 'Perú', lat: -6.7714, lng: -79.8409, maus: 11000, radiusKm: 5.5 },
  { name: 'Piura Centro', country: 'Perú', lat: -5.1945, lng: -80.6328, maus: 9500, radiusKm: 5.2 },
  { name: 'Cusco Centro', country: 'Perú', lat: -13.5319, lng: -71.9675, maus: 9800, radiusKm: 5.0 },
  { name: 'Huancayo Centro', country: 'Perú', lat: -12.0651, lng: -75.2049, maus: 7800, radiusKm: 4.8 },
  { name: 'Ica Centro', country: 'Perú', lat: -14.0678, lng: -75.7286, maus: 6900, radiusKm: 4.5 },
  { name: 'Tacna Centro', country: 'Perú', lat: -18.0066, lng: -70.2463, maus: 6400, radiusKm: 4.5 },
  { name: 'Lima Norte / Carabayllo / Puente Piedra', country: 'Perú', lat: -11.8700, lng: -77.0300, maus: 18500, radiusKm: 7.0 },
  { name: 'Lima Este / San Juan de Lurigancho', country: 'Perú', lat: -11.9700, lng: -76.9900, maus: 21000, radiusKm: 7.5 },
  { name: 'Lima Sur / Villa El Salvador / Lurín', country: 'Perú', lat: -12.2100, lng: -76.9400, maus: 16000, radiusKm: 7.0 },

  // Ecuador
  { name: 'Cuenca Centro', country: 'Ecuador', lat: -2.9005, lng: -79.0059, maus: 10500, radiusKm: 5.5 },
  { name: 'Ambato Centro', country: 'Ecuador', lat: -1.2491, lng: -78.6168, maus: 7400, radiusKm: 4.8 },
  { name: 'Manta Centro', country: 'Ecuador', lat: -0.9677, lng: -80.7089, maus: 8200, radiusKm: 5.0 },
  { name: 'Machala Centro', country: 'Ecuador', lat: -3.2581, lng: -79.9553, maus: 7100, radiusKm: 4.8 },
  { name: 'Santo Domingo Centro', country: 'Ecuador', lat: -0.2530, lng: -79.1754, maus: 6800, radiusKm: 4.5 },
  { name: 'Guayaquil Samborondón / Daule', country: 'Ecuador', lat: -2.1400, lng: -79.8600, maus: 13500, radiusKm: 6.0 },
  { name: 'Quito Valle de los Chillos / Cumbayá', country: 'Ecuador', lat: -0.2900, lng: -78.4500, maus: 12000, radiusKm: 6.0 }
];

/**
 * 5. Generador de puntos para el Mapa de Calor (HeatmapLayer de Google Maps)
 * Devuelve puntos ponderados reales de usuarios, GMV o peor atención (fricción de Seamless).
 */
function getHeatmapGridData(monthDate, layerType) {
  const normMonth = normalizeDateStr(monthDate) || '2026-09-01';
  const type = String(layerType || 'users').toLowerCase();

  const allWhs = fetchWhsDataFromSheetsApi();
  const allOrders = fetchWhsOrdersFromSheetsApi();

  const ordersMap = new Map();
  allOrders.filter(o => o.month_date === normMonth).forEach(o => {
    ordersMap.set(o.warehouse_id, o);
  });

  const whsCoordsMap = new Map();
  allWhs.forEach(w => {
    if (w.warehouse_id && w.lat !== null && w.lng !== null) {
      if (!whsCoordsMap.has(w.warehouse_id)) {
        whsCoordsMap.set(w.warehouse_id, w);
      }
    }
  });

  const points = [];

  whsCoordsMap.forEach((w, whId) => {
    const o = ordersMap.get(whId);
    const baseLat = Number(w.lat);
    const baseLng = Number(w.lng);
    if (!baseLat || !baseLng || isNaN(baseLat) || isNaN(baseLng)) return;

    let weight = 1;
    let radiusKm = Math.min(4.5, Math.sqrt((w.coverage_area_km2 || 12) / Math.PI));
    let numPoints = 60;

    if (type === 'peya_maus' || type === 'users') {
      // Platform MAUs (Total): Representa a toda la base de clientes de la ciudad, incluyendo barrios adyacentes sin cobertura de Dmarts
      const users = o ? (Number(o.peya_users) || Number(o.dmart_users) || 200) : 200;
      weight = Math.max(1, Math.round(users / 40));
      radiusKm = Math.min(8.5, radiusKm * 1.85); // Extiende el radio hacia barrios no cubiertos de la ciudad
    } else if (type === 'covered_maus') {
      // Covered MAUs: Estrictamente los usuarios dentro de la silueta de cobertura de la darkstore
      const users = o ? (Number(o.covered_maus) || Number(o.peya_users) || 180) : 180;
      weight = Math.max(1, Math.round(users / 45));
      radiusKm = Math.min(4.2, Math.sqrt((w.coverage_area_km2 || 12) / Math.PI));
    } else if (type === 'dmart_maus') {
      // Dmart MAUs: Clientes compradores del supermercado, concentrados en el núcleo
      const users = o ? (Number(o.dmart_users) || Number(o.monthly_orders) || 100) : 100;
      weight = Math.max(1, Math.round(users / 30));
      radiusKm = Math.min(3.6, Math.sqrt((w.coverage_area_km2 || 12) / Math.PI) * 0.85);
    } else if (type === 'penetration') {
      const pen = o ? (Number(o.penetration_pct) || 0) : 0;
      weight = Math.max(1, Math.round(pen * 3.5));
      numPoints = Math.min(100, Math.max(30, Math.round(pen * 4)));
    } else if (type === 'seamless_worst') {
      // Peor Atención / Fricción Operativa: Cuanto MENOR el Seamless Delivery %, MAYOR el calor rojo generado
      const seamless = o ? (Number(o.seamless_delivery_pct) || 75) : 75;
      const orders = o ? (Number(o.monthly_orders) || 300) : 300;
      const frictionScore = Math.max(1, 100 - seamless); // Si seamless es 60%, frictionScore es 40
      weight = Math.round(frictionScore * Math.log10(orders + 10));
      numPoints = Math.min(140, Math.max(30, Math.round(frictionScore * 1.6)));
    } else if (type === 'seamless_best') {
      const seamless = o ? (Number(o.seamless_delivery_pct) || 75) : 75;
      weight = Math.max(1, Math.round(seamless * 1.2));
      numPoints = Math.min(100, Math.max(25, Math.round(weight)));
    } else if (type === 'afv') {
      // AFV: Ticket promedio (pondera tiendas con pedidos más caros / alto valor monetario)
      const afv = o ? (Number(o.afv_aov_amount) || 12) : 12;
      weight = Math.max(1, Math.round(afv * 2.5));
      numPoints = Math.min(110, Math.max(30, Math.round(afv * 2)));
    } else if (type === 'late_orders') {
      const pctLate = o ? (Number(o.pct_late_10) || Number(o.order_late_pct) || 5) : 5;
      const lateCount = o ? (Number(o.order_late_10_count) || Number(o.order_late) || 10) : 10;
      weight = Math.round(pctLate * Math.log10(lateCount + 10));
      numPoints = Math.min(130, Math.max(30, Math.round(pctLate * 4)));
    } else if (type === 'orders') {
      const orders = o ? (Number(o.total_orders) || Number(o.monthly_orders) || 100) : 100;
      weight = Math.max(1, Math.round(orders / 60));
      numPoints = Math.min(120, Math.max(30, Math.round(weight * 1.4)));
    } else if (type === 'gmv_dmart') {
      const gmv = o ? (Number(o.total_net_sales) || 1000) : 1000;
      weight = Math.max(1, Math.round(gmv / 1200));
      numPoints = Math.min(110, Math.max(30, Math.round(weight * 1.4)));
    } else if (type === 'gmv_peya') {
      const gmv = o ? (Number(o.gmv_total) || 2500) : 2500;
      weight = Math.max(1, Math.round(gmv / 2500));
      numPoints = Math.min(110, Math.max(30, Math.round(weight * 1.4)));
    }

    const degRadius = radiusKm / 111.32;
    const cosLat = Math.cos(baseLat * Math.PI / 180);

    // 1. Centro del almacén (pico de concentración)
    points.push({
      lat: Number(baseLat.toFixed(5)),
      lng: Number(baseLng.toFixed(5)),
      weight: Math.min(30, Math.max(1, Math.round(weight * 0.55)))
    });

    // 2. Anillo interior (~40% del radio)
    const rInner = degRadius * 0.42;
    for (let a = 0; a < 4; a++) {
      const angle = (a * 90) * Math.PI / 180;
      points.push({
        lat: Number((baseLat + rInner * Math.sin(angle)).toFixed(5)),
        lng: Number((baseLng + (rInner * Math.cos(angle)) / cosLat).toFixed(5)),
        weight: Math.min(20, Math.max(1, Math.round(weight * 0.35)))
      });
    }

    // 3. Anillo perimetral (~80% del radio)
    const rOuter = degRadius * 0.82;
    for (let a = 0; a < 5; a++) {
      const angle = (a * 72 + 36) * Math.PI / 180;
      points.push({
        lat: Number((baseLat + rOuter * Math.sin(angle)).toFixed(5)),
        lng: Number((baseLng + (rOuter * Math.cos(angle)) / cosLat).toFixed(5)),
        weight: Math.min(14, Math.max(1, Math.round(weight * 0.22)))
      });
    }

    // 4. Anillo urbano expandido (exclusivo para Platform MAUs totales: cubre barrios sin darkstores y periferia)
    if (type === 'peya_maus' || type === 'users') {
      const rExt = degRadius * 1.25;
      for (let a = 0; a < 6; a++) {
        const angle = (a * 60 + 15) * Math.PI / 180;
        points.push({
          lat: Number((baseLat + rExt * Math.sin(angle)).toFixed(5)),
          lng: Number((baseLng + (rExt * Math.cos(angle)) / cosLat).toFixed(5)),
          weight: Math.min(10, Math.max(1, Math.round(weight * 0.16)))
        });
      }
    }
  });

  // 5. Polos Urbanos de Expansión (ciudades y zonas de marketplace sin darkstore de supermercado)
  if (type === 'peya_maus' || type === 'users') {
    LATAM_EXPANSION_HUBS.forEach(hub => {
      const hLat = hub.lat;
      const hLng = hub.lng;
      const cosHLat = Math.cos(hLat * Math.PI / 180);

      // Si ya está cubierto por alguna darkstore existente a menos de 6 km, omitir
      let isAlreadyCovered = false;
      whsCoordsMap.forEach(w => {
        const dLat = (Number(w.lat) - hLat) * 111.32;
        const dLng = (Number(w.lng) - hLng) * 111.32 * cosHLat;
        const distKm = Math.sqrt(dLat * dLat + dLng * dLng);
        if (distKm <= 6.0) isAlreadyCovered = true;
      });

      if (!isAlreadyCovered) {
        const hubWeight = Math.max(1, Math.round(hub.maus / 45));
        const degR = (hub.radiusKm || 5.0) / 111.32;

        // Centro urbano de la ciudad de expansión
        points.push({
          lat: Number(hLat.toFixed(5)),
          lng: Number(hLng.toFixed(5)),
          weight: Math.min(26, Math.max(2, Math.round(hubWeight * 0.55)))
        });

        // Anillo 1 (Barrios céntricos)
        const r1 = degR * 0.40;
        for (let a = 0; a < 4; a++) {
          const angle = (a * 90) * Math.PI / 180;
          points.push({
            lat: Number((hLat + r1 * Math.sin(angle)).toFixed(5)),
            lng: Number((hLng + (r1 * Math.cos(angle)) / cosHLat).toFixed(5)),
            weight: Math.min(18, Math.max(1, Math.round(hubWeight * 0.32)))
          });
        }

        // Anillo 2 (Periferia y corredores comerciales)
        const r2 = degR * 0.85;
        for (let a = 0; a < 6; a++) {
          const angle = (a * 60 + 20) * Math.PI / 180;
          points.push({
            lat: Number((hLat + r2 * Math.sin(angle)).toFixed(5)),
            lng: Number((hLng + (r2 * Math.cos(angle)) / cosHLat).toFixed(5)),
            weight: Math.min(12, Math.max(1, Math.round(hubWeight * 0.18)))
          });
        }
      }
    });
  }

  return points;
}

function getPreviousMonthDateStr(currentMonthStr) {
  if (!currentMonthStr) return '';
  const parts = currentMonthStr.split('-');
  let y = parseInt(parts[0], 10);
  let m = parseInt(parts[1], 10);
  m--;
  if (m < 1) {
    m = 12;
    y--;
  }
  return `${y}-${String(m).padStart(2, '0')}-01`;
}

// ============================================================
// PÁGINA 2: BENCHMARK GENERAL — ENDPOINTS (Desde 2. WHS orders)
// ============================================================
function getBenchmarkData(monthDate, country) {
  const records = fetchWhsOrdersFromSheetsApi();
  const rawMonths = [...new Set(records.map(r => r.month_date).filter(Boolean))].sort().reverse();
  const currentMonthStart = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-01');
  const closedMonths = rawMonths.filter(m => m < currentMonthStart);
  const selectedMonth = monthDate ? normalizeDateStr(monthDate) : ((closedMonths.length > 0 ? closedMonths[0] : rawMonths[0]) || '2026-09-01');
  const prevMonth = getPreviousMonthDateStr(selectedMonth);

  const monthMap = new Map();
  records.forEach(r => {
    monthMap.set(`${r.warehouse_id}__${r.month_date}`, r);
  });

  const currRecords = records.filter(r => {
    if (r.month_date !== selectedMonth) return false;
    if (country && r.country !== country) return false;
    return true;
  });

  const rows = currRecords.map(curr => {
    const prev = monthMap.get(`${curr.warehouse_id}__${prevMonth}`) || null;

    return {
      warehouse_id: curr.warehouse_id,
      warehouse_name: curr.warehouse_name,
      country: curr.country,
      city: curr.city,

      // Transaccionales
      orders: { m: curr.total_orders, prev: prev ? prev.total_orders : null },
      net_sales: { m: curr.total_net_sales, prev: prev ? prev.total_net_sales : null },
      aov: { m: curr.afv_aov_amount, prev: prev ? prev.afv_aov_amount : null },
      units: { m: curr.total_units_sold, prev: prev ? prev.total_units_sold : null },
      basket_size: { m: curr.basket_size_units, prev: prev ? prev.basket_size_units : null },
      discounts: { m: curr.total_discounts, prev: prev ? prev.total_discounts : null },
      discount_intensity: { m: curr.discount_intensity_pct, prev: prev ? prev.discount_intensity_pct : null },
      uf_orders: { m: curr.uf_orders, prev: prev ? prev.uf_orders : null },
      uf_share: { m: curr.uf_orders_share_pct, prev: prev ? prev.uf_orders_share_pct : null },

      // Usuarios
      peya_users: { m: curr.peya_users, prev: prev ? prev.peya_users : null },
      dmart_users: { m: curr.dmart_users, prev: prev ? prev.dmart_users : null },
      penetration: { m: curr.penetration_pct, prev: prev ? prev.penetration_pct : null },
      frequency: { m: curr.monthly_frequency, prev: prev ? prev.monthly_frequency : null },
      core_pct: { m: curr.core_users_pct, prev: prev ? prev.core_users_pct : null },
      high_income_pct: { m: curr.high_income_users_pct, prev: prev ? prev.high_income_users_pct : null },
      uf_users: { m: curr.uf_users, prev: prev ? prev.uf_users : null },

      // Operaciones
      seamless: { m: curr.seamless_delivery_pct, prev: prev ? prev.seamless_delivery_pct : null },
      fail_rate: { m: curr.fail_rate_pct, prev: prev ? prev.fail_rate_pct : null },
      order_late: { m: curr.order_late_pct, prev: prev ? prev.order_late_pct : null },
      delivery_time: { m: curr.avg_delivery_time_min, prev: prev ? prev.avg_delivery_time_min : null },
      late_10: { m: curr.pct_late_10, prev: prev ? prev.pct_late_10 : null },
      picking_time: { m: curr.picking_time, prev: prev ? prev.picking_time : null },
      assignment_time: { m: curr.assignment_time, prev: prev ? prev.assignment_time : null },
      inaccuracy: { m: curr.inaccuracy_rate_pct, prev: prev ? prev.inaccuracy_rate_pct : null }
    };
  }).sort((a, b) => (b.orders.m || 0) - (a.orders.m || 0));

  const excludedCountries = new Set(['desconocido', 'costa rica', 'cr']);
  const countries = [...new Set(records.map(r => r.country).filter(c => c && !excludedCountries.has(c.toLowerCase().trim())))].sort();

  return {
    rows: rows,
    months: rawMonths,
    selectedMonth: selectedMonth,
    prevMonth: prevMonth,
    countries: countries
  };
}

// ============================================================
// BENCHMARK DE ANILLOS (RINGS EXPLORER COMPARATOR)
// Lee directamente desde la pestaña "3. Rings Data" de Google Sheets (0 ms y 0 costo BQ)
// ============================================================
function getBenchmarkRingsData(monthDate, country) {
  try {
    const records = fetchRingsDataFromSheetsApi();
    const rawMonths = [...new Set(records.map(r => r.month_date).filter(Boolean))].sort().reverse();
    const currentMonthStart = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-01');
    const closedMonths = rawMonths.filter(m => m < currentMonthStart);
    const selectedMonth = monthDate ? normalizeDateStr(monthDate) : ((closedMonths.length > 0 ? closedMonths[0] : rawMonths[0]) || '2026-10-01');

    let filtered = records.filter(r => {
      if (r.month_date !== selectedMonth) return false;
      if (country && String(country).trim() !== '' && String(country).toLowerCase() !== 'todos los países' && String(country).toLowerCase() !== 'todos') {
        if (String(r.country).trim().toLowerCase() !== String(country).trim().toLowerCase()) return false;
      }
      return true;
    });

    // Si la hoja no tiene ese mes puntual, devolver los registros del último mes disponible en Sheets
    if (filtered.length === 0 && records.length > 0) {
      const fallbackMonth = rawMonths[0];
      filtered = records.filter(r => r.month_date === fallbackMonth);
    }

    const rings = filtered.map(row => ({
      warehouse_id: row.warehouse_id,
      warehouse_name: row.warehouse_name,
      country: row.country,
      anillo: row.anillo,
      cuadrante: row.cuadrante,
      cuadrante_key: row.cuadrante_key,
      anillo_order: Number(row.anillo_order) || 1,
      covered_maus: Number(row.covered_maus) || 0,
      dmart_maus: Number(row.dmart_maus_covered || row.dmart_maus) || 0,
      penetration_pct: row.penetration_pct !== null && row.penetration_pct !== undefined ? Number(row.penetration_pct) : null,
      orders: Number(row.dmart_orders || row.orders) || 0,
      net_sales: Number(row.net_sales) || 0,
      aov: row.aov !== null && row.aov !== undefined ? Number(row.aov) : null,
      avg_dt: row.avg_dt_min !== null && row.avg_dt_min !== undefined ? Number(row.avg_dt_min) : null,
      pct_late: row.pct_late !== null && row.pct_late !== undefined ? Number(row.pct_late) : null
    }));

    return {
      rings: rings,
      selectedMonth: selectedMonth
    };
  } catch(err) {
    console.warn('[getBenchmarkRingsData] Error:', err.message);
    return { rings: [], error: err.message };
  }
}

// ============================================================
// FUNCIÓN DE DEBUG COMPLETA PARA MAPSTER 2 (SIN EMOJIS)
// Puede ejecutarse desde el editor de Apps Script o vía URL (?page=debug)
// ============================================================
function debugMapster() {
  const report = {
    timestamp: new Date().toISOString(),
    version: SCRIPT_VERSION,
    spreadsheet_id: WHS_SPREADSHEET_ID,
    user: {
      active: Session.getActiveUser().getEmail() || 'anonimo',
      effective: Session.getEffectiveUser().getEmail() || 'anonimo',
      isAdmin: isMatiasAdminUser()
    },
    tests: {},
    findings: [],
    recommendations: []
  };

  Logger.log('=== INICIANDO DEBUG EXHAUSTIVO DE MAPSTER 2 ===');
  Logger.log(`Spreadsheet ID: ${WHS_SPREADSHEET_ID}`);

  // Test 1: Conexión con SpreadsheetApp y escaneo de todas las pestañas
  let ss = null;
  try {
    ss = SpreadsheetApp.openById(WHS_SPREADSHEET_ID);
    const sheets = ss.getSheets();
    const sheetInfo = sheets.map(s => {
      const isDS = isSheetDataSource(s);
      let lr = 0;
      let lc = 0;
      let firstCell = '';
      let headersSample = [];
      let sampleFirstDataRow = [];

      if (!isDS) {
        try {
          lr = s.getLastRow();
          lc = s.getLastColumn();
          if (lr > 0 && lc > 0) {
            const sample = s.getRange(1, 1, Math.min(3, lr), Math.min(15, lc)).getValues();
            firstCell = String(sample[0][0] || '');
            headersSample = sample[0].map(c => String(c || '').trim()).filter(Boolean);
            if (sample.length > 1) {
              sampleFirstDataRow = sample[1].map(c => String(c || '').trim());
            }
          }
        } catch(e) {}
      } else {
        // En hojas DATASOURCE (Connected Sheets de BigQuery), leer muestra con safeGetSheetValues
        try {
          const sample = safeGetSheetValues(WHS_SPREADSHEET_ID, s.getName(), 'A1:O3');
          if (sample && sample.length > 0) {
            firstCell = String(sample[0][0] || '');
            headersSample = sample[0].map(c => String(c || '').trim()).filter(Boolean);
            if (sample.length > 1) {
              sampleFirstDataRow = sample[1].map(c => String(c || '').trim());
            }
            lr = '> 1 (Connected Sheet)';
            lc = sample[0].length;
          }
        } catch(e) {}
      }

      return {
        name: s.getName(),
        is_datasource: isDS,
        rows: isDS ? 'DataSource (BigQuery)' : lr,
        cols: isDS ? (lc || 'Auto') : lc,
        firstCell: firstCell,
        headersSample: headersSample.slice(0, 8),
        sampleRow: sampleFirstDataRow.slice(0, 8)
      };
    });

    report.tests.spreadsheet_connection = {
      status: 'OK',
      name: ss.getName(),
      total_sheets: sheets.length,
      sheets: sheetInfo
    };
    Logger.log(`[OK] Spreadsheet: "${ss.getName()}". Pestañas disponibles:`);
    sheetInfo.forEach(si => {
      Logger.log(` -> Pestaña "${si.name}" (DataSource=${si.is_datasource}): ${si.rows} filas, ${si.cols} cols. Headers: [${si.headersSample.join(', ')}]`);
    });
  } catch (err) {
    report.tests.spreadsheet_connection = {
      status: 'ERROR',
      error: err.message
    };
    Logger.log(`[ERROR] No se pudo abrir el Spreadsheet: ${err.message}`);
    return report;
  }

  // Test 2: Análisis detallado de pestañas candidatas de WHS data
  const candidateNames = [
    WHS_DATA_SHEET_NAME,
    'Conection - WHS data nuevo',
    '1. WHS data2',
    'Conection - WHS data viejo'
  ];

  report.tests.candidates_analysis = {};

  candidateNames.forEach(cName => {
    try {
      const vals = safeGetSheetValues(WHS_SPREADSHEET_ID, cName, 'A1:AD4');
      if (!vals || vals.length === 0) {
        report.tests.candidates_analysis[cName] = { status: 'EMPTY_OR_NOT_FOUND' };
        return;
      }

      const headers = vals[0].map(h => String(h || '').trim());
      const lowerHeaders = headers.map(h => h.toLowerCase().replace(/[^a-z0-9_]/g, ''));

      const hasWhId = lowerHeaders.some(h => h.includes('warehouse_id') || h.includes('whs_id') || h.includes('store_id'));
      const hasWhName = lowerHeaders.some(h => h.includes('warehouse_name') || h.includes('whs_name') || h.includes('store_name'));
      const hasMonth = lowerHeaders.some(h => h.includes('month_date') || h.includes('month') || h.includes('fecha'));
      const hasLat = lowerHeaders.some(h => h.includes('lat') || h.includes('latitude') || h.includes('centroid_lat'));
      const hasLng = lowerHeaders.some(h => h.includes('lng') || h.includes('lon') || h.includes('longitude') || h.includes('centroid_lng'));
      const hasCountry = lowerHeaders.some(h => h.includes('country') || h.includes('pais'));
      const hasShape = lowerHeaders.some(h => h.includes('shape') || h.includes('geojson'));

      report.tests.candidates_analysis[cName] = {
        status: 'OK',
        headers_count: headers.length,
        has_warehouse_id: hasWhId,
        has_warehouse_name: hasWhName,
        has_month_date: hasMonth,
        has_lat: hasLat,
        has_lng: hasLng,
        has_country: hasCountry,
        has_shape: hasShape,
        first_data_row_sample: vals.length > 1 ? vals[1].slice(0, 10) : []
      };

      Logger.log(`[CANDIDATA] "${cName}": Headers: WhID=${hasWhId}, WhName=${hasWhName}, Month=${hasMonth}, Lat=${hasLat}, Lng=${hasLng}, Shape=${hasShape}`);
    } catch (err) {
      report.tests.candidates_analysis[cName] = { status: 'ERROR', error: err.message };
    }
  });

  // Test 3: Parser fetchWhsDataFromSheetsApi()
  try {
    const records = fetchWhsDataFromSheetsApi();
    const months = [...new Set(records.map(r => r.month_date).filter(Boolean))];
    const withCoords = records.filter(r => r.lat !== null && r.lng !== null);
    const withShapes = records.filter(r => r.geojson !== null);
    const countries = [...new Set(records.map(r => r.country).filter(Boolean))];

    report.tests.fetchWhsData = {
      status: records.length > 0 ? 'OK' : 'EMPTY',
      total_records: records.length,
      distinct_months: months,
      stores_with_coordinates: withCoords.length,
      stores_with_shapes: withShapes.length,
      countries: countries,
      sample_first_3: records.slice(0, 3).map(r => ({
        id: r.warehouse_id,
        name: r.warehouse_name,
        month: r.month_date,
        country: r.country,
        lat: r.lat,
        lng: r.lng,
        has_geojson: Boolean(r.geojson),
        partners_count: r.partners_detail ? r.partners_detail.length : 0
      }))
    };

    Logger.log(`[fetchWhsData] Total parseados: ${records.length}. Con coords: ${withCoords.length}. Meses: [${months.join(', ')}]. Paises: [${countries.join(', ')}]`);

    if (records.length === 0) {
      report.findings.push('fetchWhsDataFromSheetsApi devolvio 0 locales. Verificar que los encabezados contengan warehouse_id o whs_id.');
    } else if (withCoords.length === 0) {
      report.findings.push('Los locales fueron parseados pero NINGUNO tiene coordenadas validas en store_lat / store_lng ni en GeoJSON.');
    }
  } catch (err) {
    report.tests.fetchWhsData = { status: 'ERROR', error: err.message, stack: err.stack };
    Logger.log(`[ERROR en fetchWhsData]: ${err.message}`);
  }

  // Test 4: Endpoint getStoreExplorerInitialData()
  try {
    const initialData = getStoreExplorerInitialData();
    report.tests.initialDataEndpoint = {
      status: initialData.warehouses && initialData.warehouses.length > 0 ? 'OK' : 'EMPTY',
      defaultMonth: initialData.defaultMonth,
      warehouses_count: initialData.warehouses ? initialData.warehouses.length : 0,
      countries_count: initialData.countries ? initialData.countries.length : 0,
      countries_list: initialData.countries,
      preloadedPolygons_count: initialData.preloadedPolygons ? initialData.preloadedPolygons.length : 0,
      sample_first_whs: initialData.warehouses && initialData.warehouses[0] ? {
        id: initialData.warehouses[0].warehouse_id,
        name: initialData.warehouses[0].warehouse_name,
        country: initialData.warehouses[0].country,
        city: initialData.warehouses[0].city,
        lat: initialData.warehouses[0].lat,
        lng: initialData.warehouses[0].lng,
        is_active: initialData.warehouses[0].is_active,
        partners_count: initialData.warehouses[0].partners_detail ? initialData.warehouses[0].partners_detail.length : 0
      } : null
    };

    Logger.log(`[initialDataEndpoint] WHS listos para el mapa: ${report.tests.initialDataEndpoint.warehouses_count}. Mes por defecto: ${initialData.defaultMonth}`);

    if (report.tests.initialDataEndpoint.warehouses_count === 0) {
      report.findings.push('getStoreExplorerInitialData devolvio 0 almacenes para renderizar en el mapa.');
    }
  } catch (err) {
    report.tests.initialDataEndpoint = { status: 'ERROR', error: err.message, stack: err.stack };
    Logger.log(`[ERROR en initialDataEndpoint]: ${err.message}`);
  }

  // Test 5: Lectura de "2. WHS orders"
  try {
    const orders = fetchWhsOrdersFromSheetsApi();
    report.tests.fetchWhsOrders = {
      status: orders.length > 0 ? 'OK' : 'EMPTY',
      total_rows: orders.length,
      sample_first: orders[0] ? {
        month: orders[0].month_date,
        whs_id: orders[0].warehouse_id,
        name: orders[0].warehouse_name,
        total_orders: orders[0].total_orders,
        net_sales: orders[0].total_net_sales
      } : null
    };
    Logger.log(`[fetchWhsOrders] Total ordenes 360 parseadas: ${orders.length}`);
  } catch (err) {
    report.tests.fetchWhsOrders = { status: 'ERROR', error: err.message };
  }

  // Resumen de diagnósticos y recomendaciones automáticas
  const whsSheet = report.tests.candidates_analysis[WHS_DATA_SHEET_NAME];
  const newWhsSheet = report.tests.candidates_analysis['Conection - WHS data nuevo'];
  const altWhsSheet = report.tests.candidates_analysis['1. WHS data2'];

  if (whsSheet && whsSheet.rows <= 15) {
    report.findings.push(`La pestana oficial "${WHS_DATA_SHEET_NAME}" solo tiene ${whsSheet.rows} filas.`);
    if (newWhsSheet && newWhsSheet.rows > 15) {
      report.recommendations.push(`La pestana "Conection - WHS data nuevo" tiene ${newWhsSheet.rows} filas completas. El parser ahora la toma como respaldo automatico.`);
    } else if (altWhsSheet && altWhsSheet.rows > 15) {
      report.recommendations.push(`La pestana "1. WHS data2" tiene ${altWhsSheet.rows} filas completas. El parser ahora la toma como respaldo automatico.`);
    } else {
      report.recommendations.push('Pegar el resultado de la consulta SQL optimizada directamente en "1. WHS data".');
    }
  }

  Logger.log('=== FIN DEL DIAGNOSTICO DE MAPSTER 2 ===');
  return report;
}

// ============================================================
// AUDITORÍA Y TELEMETRÍA EN TIEMPO REAL (SOLO ADMIN)
// ============================================================

function getOrCreateLogsSheet() {
  const ss = SpreadsheetApp.openById(WHS_SPREADSHEET_ID);
  let sheet = ss.getSheetByName('Logs_Mapster') || ss.getSheetByName('Auditoria_Mapster');
  if (!sheet) {
    sheet = ss.insertSheet('Logs_Mapster');
    sheet.appendRow(['Fecha/Hora', 'Email', 'Accion', 'Pagina', 'Tienda_O_Pais', 'Mes', 'Detalles', 'Bytes_BQ']);
    sheet.getRange(1, 1, 1, 8).setFontWeight('bold').setBackground('#f1f5f9');
  } else {
    if (sheet.getLastRow() === 0) {
      sheet.appendRow(['Fecha/Hora', 'Email', 'Accion', 'Pagina', 'Tienda_O_Pais', 'Mes', 'Detalles', 'Bytes_BQ']);
      sheet.getRange(1, 1, 1, 8).setFontWeight('bold').setBackground('#f1f5f9');
    }
  }
  return sheet;
}

/**
 * Registra un evento de telemetría en la pestaña de Registros del Spreadsheet
 */
function logMapsterTelemetry(evento) {
  try {
    if (!evento) return;
    const email = (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail() || 'anónimo').toLowerCase().trim();
    const sheet = getOrCreateLogsSheet();
    const nowStr = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd HH:mm:ss');
    
    sheet.appendRow([
      nowStr,
      email,
      evento.accion || 'Vista',
      evento.pagina || 'explorer',
      evento.tienda_o_pais || '',
      evento.mes || '',
      evento.detalles || '',
      Number(evento.bytes_bq) || 0
    ]);
  } catch (e) {
    console.warn('[Mapster Telemetry] Error registrando log:', e.message);
  }
}

/**
 * Registra múltiples clics de botones en lote en la hoja de auditoría Logs_Mapster
 */
function logBatchButtonClicks(clicksList) {
  try {
    if (!clicksList || !Array.isArray(clicksList) || clicksList.length === 0) return { success: true };
    const email = (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail() || 'anónimo').toLowerCase().trim();
    const sheet = getOrCreateLogsSheet();
    const rows = clicksList.map(c => {
      const nowStr = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd HH:mm:ss');
      const btnName = String(c.boton || 'Botón').trim();
      return [
        nowStr,
        email,
        btnName.startsWith('Clic: ') || btnName.startsWith('Toggle: ') ? btnName : ('Clic: ' + btnName),
        c.pagina || 'explorer',
        c.tienda_o_pais || '',
        c.mes || '',
        c.detalles || (c.timestamp || ''),
        0
      ];
    });

    if (rows.length > 0) {
      const lr = sheet.getLastRow();
      sheet.getRange(lr + 1, 1, rows.length, 8).setValues(rows);
    }
    return { success: true, count: rows.length };
  } catch(e) {
    console.warn('[logBatchButtonClicks Error]:', e.message);
    return { success: false, error: e.message };
  }
}

// ============================================================
// BIBLIOTECA COMPARTIDA DE ZONAS Y POLÍGONOS GUARDADOS
// ============================================================

function getOrCreateSavedZonesSheet() {
  const ss = SpreadsheetApp.openById(WHS_SPREADSHEET_ID);
  let sheet = ss.getSheetByName('Zonas_Guardadas');
  if (!sheet) {
    sheet = ss.insertSheet('Zonas_Guardadas');
    const headers = [
      'ID_Zona', 'Nombre_Zona', 'Autor_Email', 'Fecha_Creacion', 
      'Pais', 'Ciudad', 'Tipo_Geometria', 'Superficie_Km2', 
      'PeYa_MAUs', 'Dmart_MAUs', 'Penetracion_Pct', 'Ordenes_Mes', 
      'AFV_Estimado', 'Avg_DT_Min', 'Tiendas_Intersecadas', 'GeoJSON_Coords',
      'Ultima_Consulta'
    ];
    sheet.appendRow(headers);
    sheet.getRange(1, 1, 1, headers.length).setFontWeight('bold').setBackground('#ea044e').setFontColor('#ffffff');
    sheet.setFrozenRows(1);
  }
  return sheet;
}

/**
 * Purgado automático de zonas guardadas que no hayan sido consultadas ni cargadas en los últimos 60 días
 */
function purgeExpiredSavedZones(sheet) {
  try {
    const lr = sheet.getLastRow();
    if (lr <= 1) return;
    const lc = Math.max(17, sheet.getLastColumn());
    const data = sheet.getRange(2, 1, lr - 1, lc).getValues();
    const now = new Date().getTime();
    const SIXTY_DAYS_MS = 60 * 24 * 60 * 60 * 1000;
    const rowsToDelete = [];

    for (let i = data.length - 1; i >= 0; i--) {
      const row = data[i];
      // Fecha de última consulta (col 17, índice 16) o fallback a fecha de creación (col 4, índice 3)
      const lastDateRaw = row[16] || row[3];
      if (lastDateRaw) {
        const lastDateTime = new Date(lastDateRaw).getTime();
        if (!isNaN(lastDateTime) && (now - lastDateTime > SIXTY_DAYS_MS)) {
          rowsToDelete.push(i + 2); // 1-based index (header is row 1)
        }
      }
    }

    // Borrar de abajo hacia arriba para mantener los índices de fila intactos
    rowsToDelete.forEach(rIdx => {
      sheet.deleteRow(rIdx);
    });

    if (rowsToDelete.length > 0) {
      console.log(`[Mapster Mantenimiento] Purgadas ${rowsToDelete.length} zonas inactivas (> 60 días sin consultas).`);
    }
  } catch(e) {
    console.warn('[purgeExpiredSavedZones Error]:', e.message);
  }
}

/**
 * Registra una consulta activa sobre una zona guardada para renovar su ciclo de vida de 60 días
 */
function touchSavedZone(zoneId) {
  try {
    if (!zoneId) return;
    const sheet = getOrCreateSavedZonesSheet();
    const lr = sheet.getLastRow();
    if (lr <= 1) return;

    const ids = sheet.getRange(2, 1, lr - 1, 1).getValues();
    const nowStr = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd HH:mm:ss');
    for (let i = 0; i < ids.length; i++) {
      if (String(ids[i][0]).trim() === String(zoneId).trim()) {
        sheet.getRange(i + 2, 17).setValue(nowStr);
        break;
      }
    }
  } catch(e) {}
}

function saveCustomZone(zone) {
  try {
    if (!zone || !zone.coords || zone.coords.length === 0) {
      return { success: false, error: 'La zona no tiene coordenadas válidas.' };
    }

    const email = (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail() || 'usuario@pedidosya.com').toLowerCase().trim();
    const sheet = getOrCreateSavedZonesSheet();
    const nowStr = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd HH:mm:ss');
    const zoneId = 'ZONA_' + Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyyMMdd_HHmmss') + '_' + Math.floor(Math.random() * 1000);
    const coordsJson = typeof zone.coords === 'string' ? zone.coords : JSON.stringify(zone.coords);

    sheet.appendRow([
      zoneId,
      zone.name || 'Zona sin nombre',
      email,
      nowStr,
      zone.country || '',
      zone.city || '',
      zone.type || 'polygon',
      Number(zone.area_km2) || 0,
      Number(zone.peya_maus) || 0,
      Number(zone.dmart_maus) || 0,
      Number(zone.penetration_pct) || 0,
      Number(zone.orders) || 0,
      Number(zone.afv) || 0,
      Number(zone.avg_dt) || 0,
      zone.stores_text || '',
      coordsJson,
      nowStr // Columna 17: Ultima_Consulta inicializada en la fecha de creación
    ]);

    logMapsterTelemetry({
      accion: 'Guardar Zona Compartida',
      pagina: 'explorer',
      tienda_o_pais: zone.country || '',
      detalles: `Zona "${zone.name}" guardada por ${email} (${zone.area_km2} km²)`
    });

    return {
      success: true,
      zoneId: zoneId,
      message: `Zona "${zone.name}" guardada con éxito en la Biblioteca Compartida.`
    };
  } catch(e) {
    console.error('[saveCustomZone Error]:', e);
    return { success: false, error: e.message };
  }
}

function fetchSavedZones(countryFilter) {
  try {
    const sheet = getOrCreateSavedZonesSheet();
    purgeExpiredSavedZones(sheet); // Mantenimiento automático de zonas > 60 días
    const lr = sheet.getLastRow();
    if (lr <= 1) return [];

    const rows = sheet.getRange(2, 1, lr - 1, 16).getValues();
    const zones = [];

    for (let i = 0; i < rows.length; i++) {
      const r = rows[i];
      const zoneCountry = String(r[4] || '').trim();
      if (countryFilter && zoneCountry && zoneCountry.toLowerCase() !== countryFilter.toLowerCase()) {
        continue;
      }

      let parsedCoords = [];
      try {
        parsedCoords = JSON.parse(r[15] || '[]');
      } catch(e) {}

      zones.push({
        id: String(r[0] || ''),
        name: String(r[1] || 'Zona'),
        author: String(r[2] || ''),
        date: Utilities.formatDate(new Date(r[3] || new Date()), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd HH:mm'),
        country: zoneCountry,
        city: String(r[5] || ''),
        type: String(r[6] || 'polygon'),
        area_km2: Number(r[7]) || 0,
        peya_maus: Number(r[8]) || 0,
        dmart_maus: Number(r[9]) || 0,
        penetration_pct: Number(r[10]) || 0,
        orders: Number(r[11]) || 0,
        afv: Number(r[12]) || 0,
        avg_dt: Number(r[13]) || 0,
        stores_text: String(r[14] || ''),
        coords: parsedCoords
      });
    }

    return zones.reverse(); // De más reciente a más antigua
  } catch(e) {
    console.warn('[fetchSavedZones Error]:', e);
    return [];
  }
}

function deleteSavedZone(zoneId) {
  try {
    if (!zoneId) return { success: false, error: 'ID de zona requerido' };
    const email = (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail() || '').toLowerCase().trim();
    const isAdmin = isMatiasAdminUser();

    const sheet = getOrCreateSavedZonesSheet();
    const lr = sheet.getLastRow();
    if (lr <= 1) return { success: false, error: 'No hay zonas guardadas' };

    const ids = sheet.getRange(2, 1, lr - 1, 3).getValues();
    for (let i = 0; i < ids.length; i++) {
      if (String(ids[i][0]).trim() === String(zoneId).trim()) {
        const author = String(ids[i][2]).toLowerCase().trim();
        if (!isAdmin && author !== email) {
          return { success: false, error: 'Solo el creador de la zona o un admin puede eliminarla.' };
        }
        sheet.deleteRow(i + 2);
        return { success: true, message: 'Zona eliminada de la Biblioteca Compartida.' };
      }
    }
    return { success: false, error: 'Zona no encontrada' };
  } catch(e) {
    return { success: false, error: e.message };
  }
}

/**
 * Consulta y estructura las analíticas de uso de Spatial Performance
 * @author Matías Sebastián Cagliero Lomazzi <matias.cagliero@pedidosya.com>
 * Módulo de Telemetría, Auditoría y Métricas de Rendimiento
 */
function fetchMapsterAnalytics() {
  if (!isMatiasAdminUser()) {
    return { error: 'Acceso denegado. Solo matias.cagliero@pedidosya.com puede ver analíticas.' };
  }

  const mscaglieroAdminSession = (Session.getActiveUser().getEmail() || '').toLowerCase().trim();

  try {
    const sheet = getOrCreateLogsSheet();
    const lr = sheet.getLastRow();
    const lc = sheet.getLastColumn();

    const msc_caglieroAsOf = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd HH:mm');

    if (lr <= 1) {
      return {
        totals: { views: 0, users: 0, bqQueries: 0, bqBytes: 0, todayViews: 0, todayUsers: 0 },
        byPeriod: { day: [], week: [], month: [] },
        pages: [],
        actions: [],
        topStores: [],
        bqUsers: [],
        recentLogs: [],
        asOf: msc_caglieroAsOf
      };
    }

    const data = sheet.getRange(2, 1, lr - 1, Math.min(8, lc)).getValues();
    const byPeriod = { day: {}, week: {}, month: {} };
    const totals = { views: 0, users: new Set(), bqQueries: 0, bqBytes: 0, todayViews: 0, todayUsers: new Set() };
    const byPage = {};
    const byAction = {};
    const byStore = {};
    const byButton = {};
    let totalButtonClicks = 0;
    const userBqMap = {};
    const recentLogs = [];

    const todayStr = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd');

    data.forEach(row => {
      const fechaRaw = row[0];
      const email = String(row[1] || 'anónimo').trim();
      const accion = String(row[2] || 'Vista').trim();
      const pagina = String(row[3] || 'explorer').trim();
      const tiendaOPais = String(row[4] || '').trim();
      const mes = String(row[5] || '').trim();
      const detalles = String(row[6] || '').trim();
      const bytesBq = Number(row[7]) || 0;

      if (!fechaRaw) return;
      const d = (fechaRaw instanceof Date) ? fechaRaw : new Date(fechaRaw);
      if (isNaN(d.getTime())) return;

      const dateIso = Utilities.formatDate(d, 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd');
      const timeIso = Utilities.formatDate(d, 'America/Argentina/Buenos_Aires', 'HH:mm:ss');
      const dayKey = dateIso;

      // Calcular inicio de semana (Lunes)
      const dWeek = new Date(d.getTime());
      const dayOfWeek = dWeek.getDay(); // 0 es domingo
      const diffToMonday = (dayOfWeek === 0 ? -6 : 1) - dayOfWeek;
      dWeek.setDate(dWeek.getDate() + diffToMonday);
      const weekKey = Utilities.formatDate(dWeek, 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd');
      const monthKey = dayKey.slice(0, 7);

      totals.views++;
      totals.users.add(email);
      if (bytesBq > 0 || accion.toLowerCase().includes('bq') || accion.toLowerCase().includes('bigquery')) {
        totals.bqQueries++;
        totals.bqBytes += bytesBq;
      }

      if (dayKey === todayStr) {
        totals.todayViews++;
        totals.todayUsers.add(email);
      }

      // Páginas y acciones
      byPage[pagina] = (byPage[pagina] || 0) + 1;
      byAction[accion] = (byAction[accion] || 0) + 1;

      // Detección de clics en botones y herramientas
      if (accion.startsWith('Clic: ') || accion.startsWith('Toggle: ') || accion.startsWith('Cambio ')) {
        const cleanBtn = accion.replace(/^(Clic: |Toggle: )/, '');
        byButton[cleanBtn] = (byButton[cleanBtn] || 0) + 1;
        totalButtonClicks++;
      }

      if (tiendaOPais) {
        byStore[tiendaOPais] = (byStore[tiendaOPais] || 0) + 1;
      }

      // Consumo BQ por usuario
      if (!userBqMap[email]) {
        userBqMap[email] = { email: email, queries: 0, bytes: 0, last: '' };
      }
      if (bytesBq > 0 || accion.toLowerCase().includes('bq')) {
        userBqMap[email].queries++;
        userBqMap[email].bytes += bytesBq;
      }
      if (!userBqMap[email].last || `${dateIso} ${timeIso}` > userBqMap[email].last) {
        userBqMap[email].last = `${dateIso} ${timeIso}`;
      }

      // Matriz por período
      [dayKey, weekKey, monthKey].forEach((key, idx) => {
        const gran = idx === 0 ? 'day' : (idx === 1 ? 'week' : 'month');
        if (!byPeriod[gran][key]) byPeriod[gran][key] = {};
        const cellId = email + '|' + pagina;
        if (!byPeriod[gran][key][cellId]) {
          byPeriod[gran][key][cellId] = { views: 0, bytesBq: 0, email: email, page: pagina };
        }
        byPeriod[gran][key][cellId].views++;
        byPeriod[gran][key][cellId].bytesBq += bytesBq;
      });

      recentLogs.push({
        fecha: `${dateIso} ${timeIso}`,
        email: email,
        accion: accion,
        pagina: pagina,
        tienda_o_pais: tiendaOPais,
        mes: mes,
        detalles: detalles,
        bytes_bq: bytesBq
      });
    });

    const finalByPeriod = { day: [], week: [], month: [] };
    for (const gran in byPeriod) {
      for (const period in byPeriod[gran]) {
        finalByPeriod[gran].push({ period: period, cells: Object.values(byPeriod[gran][period]) });
      }
      finalByPeriod[gran].sort((a, b) => b.period.localeCompare(a.period));
    }

    recentLogs.reverse(); // Los más recientes arriba
    const slicedRecent = recentLogs.slice(0, 50);

    const bqRank = Object.values(userBqMap).sort((a, b) => b.bytes - a.bytes || b.queries - a.queries);

    // Consultar clima en vivo para el reporte de auditoría
    let weatherData = { rainCount: 0, maxMm: 0, maxStore: '—', rainStores: [] };
    try {
      const todayYMD = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd');
      const allWhs = fetchWhsDataFromSheetsApi();
      const whList = allWhs.filter(w => w.lat && w.lng).map(w => w.warehouse_id);
      const rainMap = fetchDeferredWeatherForDate(todayYMD, whList);

      let countRain = 0;
      let maxRain = 0;
      let maxName = '—';
      const rainList = [];

      allWhs.forEach(w => {
        const mm = rainMap[w.warehouse_id] || 0;
        if (mm >= 0.1) {
          countRain++;
          if (mm > maxRain) {
            maxRain = mm;
            maxName = w.warehouse_name;
          }
          rainList.push({
            id: w.warehouse_id,
            name: w.warehouse_name,
            country: w.country,
            city: w.city,
            mm: mm
          });
        }
      });
      rainList.sort((a, b) => b.mm - a.mm);
      weatherData = {
        rainCount: countRain,
        maxMm: maxRain,
        maxStore: maxName,
        rainStores: rainList.slice(0, 25)
      };
    } catch(errWeather) {
      console.warn('[Analytics Weather Error]:', errWeather.message);
    }

    return {
      totals: {
        views: totals.views,
        users: totals.users.size,
        bqQueries: totals.bqQueries,
        bqBytes: totals.bqBytes,
        todayViews: totals.todayViews,
        todayUsers: totals.todayUsers.size
      },
      byPeriod: finalByPeriod,
      pages: Object.keys(byPage).map(p => ({ page: p, views: byPage[p] })).sort((a, b) => b.views - a.views),
      actions: Object.keys(byAction).map(a => ({ action: a, count: byAction[a] })).sort((a, b) => b.count - a.count),
      buttonsRanking: Object.keys(byButton).map(name => ({
        name: name,
        count: byButton[name],
        pct: totalButtonClicks > 0 ? ((byButton[name] / totalButtonClicks) * 100).toFixed(1) : '0.0'
      })).sort((a, b) => b.count - a.count),
      totalButtonClicks: totalButtonClicks,
      topStores: Object.keys(byStore).map(s => ({ store: s, count: byStore[s] })).sort((a, b) => b.count - a.count).slice(0, 10),
      bqUsers: bqRank,
      recentLogs: slicedRecent,
      weather: weatherData,
      asOf: Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd HH:mm')
    };
  } catch (e) {
    return { error: e.message };
  }
}

/**
 * Guarda sugerencias, reportes de errores o ideas de usuarios en la hoja "Feedback"
 */
function saveUserFeedback(feedbackData) {
  try {
    const ss = SpreadsheetApp.openById(WHS_SPREADSHEET_ID);
    let sheet = ss.getSheetByName('Feedback') || ss.getSheetByName('Sugerencias');
    if (!sheet) {
      sheet = ss.insertSheet('Feedback');
      sheet.appendRow(['Timestamp', 'Tipo', 'Tienda / Zona', 'Mensaje', 'Email / Usuario', 'User Agent']);
      sheet.getRange(1, 1, 1, 6).setFontWeight('bold').setBackground('#f1f5f9');
    }
    const userEmail = (Session.getActiveUser().getEmail() || Session.getEffectiveUser().getEmail() || (feedbackData && feedbackData.userEmail) || 'Anónimo').toLowerCase().trim();
    const timestamp = Utilities.formatDate(new Date(), 'America/Argentina/Buenos_Aires', 'yyyy-MM-dd HH:mm:ss');
    sheet.appendRow([
      timestamp,
      (feedbackData && feedbackData.type) || 'General',
      (feedbackData && (feedbackData.storeName || feedbackData.storeId)) || 'N/A',
      (feedbackData && feedbackData.message) || '',
      userEmail,
      (feedbackData && feedbackData.userAgent) || ''
    ]);
    Logger.log('[saveUserFeedback] Nuevo feedback guardado: ' + JSON.stringify(feedbackData));
    return { success: true, timestamp: timestamp };
  } catch (err) {
    Logger.log('[saveUserFeedback] Error guardando feedback: ' + err.toString());
    return { success: false, error: err.toString() };
  }
}

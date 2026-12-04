const http = require('http');
const fs = require('fs');
const path = require('path');

const PORT = 8092;
const DIR = __dirname;

// Generador de polígonos GeoJSON orgánicos y realistas de cobertura de darkstore
function createRealisticDeliveryPolygon(lat, lng, radiusKm = 2.6) {
  const coords = [];
  const steps = 32;
  for (let i = 0; i < steps; i++) {
    const theta = (i * 360 / steps) * Math.PI / 180;
    const noise = 0.88 + 0.18 * Math.sin(theta * 3) + 0.08 * Math.cos(theta * 2);
    const r = radiusKm * noise;
    const dLat = (r * Math.sin(theta)) / 110.574;
    const dLng = (r * Math.cos(theta)) / (111.320 * Math.cos(lat * Math.PI / 180));
    coords.push([Number((lng + dLng).toFixed(6)), Number((lat + dLat).toFixed(6))]);
  }
  coords.push(coords[0]); // Cerrar polígono
  return {
    type: 'Polygon',
    coordinates: [coords]
  };
}

const MOCK_WAREHOUSES = [
  {
    warehouse_id: '8827443d-b915-4b80-8b1d-41c67f3da95d',
    warehouse_name: 'AR 521 Martinez II',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'Martínez',
    lat: -34.4925,
    lng: -58.4980,
    orders: 59513,
    peya_users: 119378,
    dmart_users: 23963,
    covered_maus: 119378,
    is_active: true,
    coverage_area_km2: 18.5,
    aov: 19.8,
    avg_delivery_time_min: 24.5
  },
  {
    warehouse_id: 'AR_515_Recoleta_Pueyrredon',
    warehouse_name: 'AR 515 Recoleta Pueyrredón',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'Recoleta',
    lat: -34.5920,
    lng: -58.3970,
    orders: 5800,
    peya_users: 32400,
    dmart_users: 2950,
    covered_maus: 28000,
    is_active: true,
    coverage_area_km2: 14.8,
    aov: 17.5,
    avg_delivery_time_min: 20.2
  },
  {
    warehouse_id: 'AR_511_Palermo_Soho',
    warehouse_name: 'AR 511 Palermo Soho',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'Palermo Soho',
    lat: -34.5885,
    lng: -58.4305,
    orders: 5400,
    peya_users: 31000,
    dmart_users: 2890,
    covered_maus: 26500,
    is_active: true,
    coverage_area_km2: 14.2,
    aov: 16.9,
    avg_delivery_time_min: 19.8
  },
  {
    warehouse_id: 'AR_3_Belgrano',
    warehouse_name: 'AR 3 Belgrano',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'Belgrano',
    lat: -34.5623,
    lng: -58.4568,
    orders: 6200,
    peya_users: 34100,
    dmart_users: 3120,
    covered_maus: 29800,
    is_active: true,
    coverage_area_km2: 15.8,
    aov: 18.2,
    avg_delivery_time_min: 21.0
  },
  {
    warehouse_id: 'AR_506_Microcentro_II',
    warehouse_name: 'AR 506 Microcentro II',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'Microcentro',
    lat: -34.6037,
    lng: -58.3816,
    orders: 4850,
    peya_users: 28400,
    dmart_users: 2450,
    covered_maus: 21200,
    is_active: true,
    coverage_area_km2: 12.4,
    aov: 15.4,
    avg_delivery_time_min: 18.5
  },
  {
    warehouse_id: 'AR_512_Caballito_Norte',
    warehouse_name: 'AR 512 Caballito Norte',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'Caballito Norte',
    lat: -34.6180,
    lng: -58.4420,
    orders: 4950,
    peya_users: 27500,
    dmart_users: 2350,
    covered_maus: 24100,
    is_active: true,
    coverage_area_km2: 13.5,
    aov: 16.1,
    avg_delivery_time_min: 22.4
  },
  {
    warehouse_id: 'AR_507_Villa_Crespo',
    warehouse_name: 'AR 507 Villa Crespo',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'Villa Crespo',
    lat: -34.5980,
    lng: -58.4410,
    orders: 4100,
    peya_users: 23000,
    dmart_users: 1980,
    covered_maus: 20500,
    is_active: true,
    coverage_area_km2: 11.2,
    aov: 15.8,
    avg_delivery_time_min: 19.1
  },
  {
    warehouse_id: 'AR_504_San_Isidro',
    warehouse_name: 'AR 504 San Isidro',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'San Isidro',
    lat: -34.4715,
    lng: -58.5280,
    orders: 5120,
    peya_users: 29400,
    dmart_users: 2610,
    covered_maus: 25800,
    is_active: true,
    coverage_area_km2: 16.4,
    aov: 18.5,
    avg_delivery_time_min: 23.0
  },
  {
    warehouse_id: 'AR_518_Nunez',
    warehouse_name: 'AR 518 Núñez',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'Núñez',
    lat: -34.5440,
    lng: -58.4680,
    orders: 4620,
    peya_users: 26100,
    dmart_users: 2280,
    covered_maus: 23400,
    is_active: true,
    coverage_area_km2: 13.9,
    aov: 17.2,
    avg_delivery_time_min: 20.8
  },
  {
    warehouse_id: 'AR_502_Almagro',
    warehouse_name: 'AR 502 Almagro',
    country: 'Argentina',
    country_code: 'AR',
    city: 'Buenos Aires',
    neighborhood: 'Almagro',
    lat: -34.6110,
    lng: -58.4230,
    orders: 4780,
    peya_users: 27900,
    dmart_users: 2390,
    covered_maus: 24500,
    is_active: true,
    coverage_area_km2: 12.8,
    aov: 16.3,
    avg_delivery_time_min: 19.5
  },
  {
    warehouse_id: 'PA_5_Chorrera',
    warehouse_name: 'PA 5 La Chorrera Centro',
    country: 'Panamá',
    country_code: 'PA',
    city: 'La Chorrera',
    neighborhood: 'Barrio Balboa',
    lat: 8.8803,
    lng: -79.7833,
    orders: 4200,
    peya_users: 24500,
    dmart_users: 2150,
    covered_maus: 21800,
    is_active: true,
    coverage_area_km2: 15.2,
    aov: 19.8,
    avg_delivery_time_min: 21.5,
    all_partners_display: 'PedidosYa Market [ID: 5501 - Principal] | Drinks & Bebidas'
  },
  {
    warehouse_id: 'PA_15_Chorrera_Norte',
    warehouse_name: 'PA 15 La Chorrera Norte',
    country: 'Panamá',
    country_code: 'PA',
    city: 'La Chorrera',
    neighborhood: 'Guadalupe',
    lat: 8.8950,
    lng: -79.7700,
    orders: 3850,
    peya_users: 22100,
    dmart_users: 1950,
    covered_maus: 19800,
    is_active: true,
    coverage_area_km2: 13.8,
    aov: 18.9,
    avg_delivery_time_min: 22.0,
    all_partners_display: 'PedidosYa Market [ID: 5502 - Principal] | Mascotas & Pets'
  },
  {
    warehouse_id: 'PA_21_Costa_Verde',
    warehouse_name: 'PA 21 Costa Verde Chorrera',
    country: 'Panamá',
    country_code: 'PA',
    city: 'La Chorrera',
    neighborhood: 'Costa Verde',
    lat: 8.8720,
    lng: -79.7990,
    orders: 4600,
    peya_users: 26800,
    dmart_users: 2350,
    covered_maus: 24200,
    is_active: true,
    coverage_area_km2: 16.5,
    aov: 21.2,
    avg_delivery_time_min: 20.4,
    all_partners_display: 'PedidosYa Market [ID: 5503 - Principal] | Green Market (Frescos)'
  },
  {
    warehouse_id: 'BO_1_Equipetrol',
    warehouse_name: 'PedidosYa Market - Equipetrol',
    country: 'Bolivia',
    country_code: 'BO',
    city: 'Santa Cruz de la Sierra',
    neighborhood: 'Equipetrol',
    lat: -17.7667,
    lng: -63.1944,
    orders: 41747,
    peya_users: 121731,
    covered_maus: 121731,
    dmart_users: 17016,
    in_zone_users: 15400,
    out_zone_users: 1616,
    in_zone_orders: 39500,
    out_zone_orders: 2247,
    penetration_pct: 14.0,
    net_sales: 4189114,
    is_active: true,
    coverage_area_km2: 24.5,
    aov: 100.3,
    avg_delivery_time_min: 24.9,
    all_partners_display: 'PedidosYa Market - Equipetrol [ID: 6101 - Principal] (41.747 órd.) | PedidosYa Market Flash [ID: 6102] (2.100 órd.) | PedidosYa Pets [ID: 6103] (1.450 órd.)'
  },
  {
    warehouse_id: 'b9718b28-e5f0-40bb-b6ce-a7ff139a67b2',
    warehouse_name: 'BO 6 Sur',
    country: 'Bolivia',
    country_code: 'BO',
    city: 'Santa Cruz',
    neighborhood: 'Zona Sur',
    lat: -17.8072,
    lng: -63.2027,
    orders: 30390,
    peya_users: 112821,
    covered_maus: 112821,
    dmart_users: 13924,
    in_zone_users: 12288,
    out_zone_users: 1636,
    in_zone_orders: 27992,
    out_zone_orders: 2398,
    penetration_pct: 10.89,
    is_active: true,
    coverage_area_km2: 226.86,
    aov: 14.5,
    avg_delivery_time_min: 22.8,
    all_partners_display: 'PedidosYa Market - Sur [ID: 201598 - Principal]'
  }
];

const PRELOADED_POLYGONS = MOCK_WAREHOUSES.map(w => ({
  warehouse_id: w.warehouse_id,
  warehouse_name: w.warehouse_name,
  country: w.country,
  lat: w.lat,
  lng: w.lng,
  coverage_area_km2: w.coverage_area_km2,
  geojson: createRealisticDeliveryPolygon(w.lat, w.lng, Math.min(3.5, Math.sqrt(w.coverage_area_km2 / Math.PI)))
}));

const INITIAL_DATA_PAYLOAD = {
  warehouses: MOCK_WAREHOUSES,
  countries: ['Argentina', 'Panamá', 'Bolivia'],
  cities: ['Buenos Aires', 'La Chorrera', 'Santa Cruz'],
  neighborhoods: ['Martínez', 'Recoleta', 'Palermo Soho', 'Belgrano', 'Microcentro', 'Caballito Norte', 'Villa Crespo', 'San Isidro', 'Núñez', 'Almagro', 'Barrio Balboa', 'Guadalupe', 'Costa Verde', 'Zona Sur'],
  months: [
    { month_date: '2026-11-01', month_label: 'Noviembre 2026' },
    { month_date: '2026-10-01', month_label: 'Octubre 2026' },
    { month_date: '2026-09-01', month_label: 'Septiembre 2026' },
    { month_date: '2026-08-01', month_label: 'Agosto 2026' }
  ],
  defaultMonth: '2026-11-01',
  preloadedPolygons: PRELOADED_POLYGONS,
  monthlyStatus: {
    '2026-11-01': {
      'BO_1_Equipetrol': {
        orders: 45235,
        peya_users: 126308,
        covered_maus: 126308,
        dmart_users: 19033,
        in_zone_users: 17200,
        out_zone_users: 1833,
        in_zone_orders: 42800,
        out_zone_orders: 2435,
        penetration_pct: 15.1,
        is_active: true
      }
    },
    '2026-10-01': {
      'BO_1_Equipetrol': {
        orders: 41747,
        peya_users: 121731,
        covered_maus: 121731,
        dmart_users: 17016,
        in_zone_users: 15400,
        out_zone_users: 1616,
        in_zone_orders: 39500,
        out_zone_orders: 2247,
        penetration_pct: 14.0,
        is_active: true
      }
    },
    '2026-09-01': {
      'BO_1_Equipetrol': {
        orders: 38400,
        peya_users: 104138,
        covered_maus: 104138,
        dmart_users: 18938,
        in_zone_users: 18938,
        out_zone_users: 0,
        in_zone_orders: 38400,
        out_zone_orders: 0,
        penetration_pct: 18.2,
        is_active: true
      }
    }
  }
};

function generateMockKpiMetrics(ids) {
  const storeMetrics = [];
  const targetIds = Array.isArray(ids) ? ids : (ids ? [ids] : []);

  targetIds.forEach((id, idx) => {
    const baseW = MOCK_WAREHOUSES.find(w => w.warehouse_id === id) || {
      warehouse_id: id,
      warehouse_name: id,
      city: 'Buenos Aires',
      country: 'Argentina',
      orders: 4500
    };

    const ord = baseW.orders || 4500;
    const afv = baseW.aov || (16.5 + (idx * 0.8));
    const gmv = Math.round(ord * afv);
    const peyaMaus = baseW.peya_users || 28000;
    const dmartMaus = baseW.dmart_users || Math.round(ord * 0.52);

    storeMetrics.push({
      warehouse_id: baseW.warehouse_id,
      warehouse_name: baseW.warehouse_name,
      city: baseW.city,
      country: baseW.country,

      // Bloque 1: Transaccionales
      total_orders: ord,
      total_net_sales: gmv,
      afv_aov_amount: Number(afv.toFixed(2)),
      total_units_sold: Math.round(ord * 4.6),
      basket_size_units: (4.4 + (idx * 0.2)).toFixed(1),
      total_discounts: Math.round(gmv * 0.08),
      discount_intensity_pct: Number((7.8 + (idx * 0.6)).toFixed(1)),
      uf_orders: Math.round(ord * 0.38),
      uf_orders_share_pct: Number((37.5 + (idx * 1.5)).toFixed(1)),

      // Bloque 2: Usuarios & Penetración
      peya_users: peyaMaus,
      covered_maus: Math.round(peyaMaus * 0.82),
      dmart_users: dmartMaus,
      penetration_pct: Number(((dmartMaus / peyaMaus) * 100).toFixed(1)),
      monthly_frequency: Number((2.1 + (idx * 0.1)).toFixed(2)),
      core_users_pct: Number((42.0 + (idx * 1.2)).toFixed(1)),
      high_income_users_pct: Number((31.5 + (idx * 2.1)).toFixed(1)),
      uf_users: Math.round(dmartMaus * 0.44),
      uf_users_penetration_pct: Number((44.0 + (idx * 1.8)).toFixed(1)),

      // Bloque 3: Operaciones & Logística
      seamless_delivery_pct: Number((91.5 - (idx * 0.8)).toFixed(1)),
      fail_rate_pct: Number((1.2 + (idx * 0.1)).toFixed(1)),
      order_late_pct: Number((6.8 + (idx * 0.8)).toFixed(1)),
      pct_late_10: Number((2.1 + (idx * 0.3)).toFixed(1)),
      avg_delivery_time_min: Number((baseW.avg_delivery_time_min || (19.5 + (idx * 1.2))).toFixed(1)),
      picking_time: Number((4.8 + (idx * 0.3)).toFixed(1)),
      assignment_time: Number((2.4 + (idx * 0.2)).toFixed(1)),
      inaccuracy_rate_pct: Number((0.6 + (idx * 0.1)).toFixed(1)),
      open_time_pct: Number((99.4 - (idx * 0.2)).toFixed(1)),

      // Bloque 4: Unit Economics
      rider_cpo_dmarts: Number((2.15 + (idx * 0.15)).toFixed(2)),
      cpo_afv_pct: Number((( (2.15 + (idx * 0.15)) / afv ) * 100).toFixed(1))
    });
  });

  return { stores: storeMetrics };
}

function generateMockRings(ids) {
  const ringDist = [
    { label: '< 1 KM', order: 1, uShare: 0.32, dShare: 0.34, oShare: 0.36, dtOffset: -4.5 },
    { label: '1-2 KM', order: 2, uShare: 0.28, dShare: 0.28, oShare: 0.29, dtOffset: -1.5 },
    { label: '2-3 KM', order: 3, uShare: 0.20, dShare: 0.20, oShare: 0.19, dtOffset: 2.0 },
    { label: '3-4 KM', order: 4, uShare: 0.11, dShare: 0.11, oShare: 0.10, dtOffset: 5.5 },
    { label: '4-5 KM', order: 5, uShare: 0.05, dShare: 0.04, oShare: 0.04, dtOffset: 8.5 },
    { label: '5-6.5 KM', order: 6, uShare: 0.03, dShare: 0.02, oShare: 0.015, dtOffset: 12.0 },
    { label: '6.5-8 KM', order: 7, uShare: 0.01, dShare: 0.01, oShare: 0.005, dtOffset: 15.5 }
  ];

  const CARDINALS = [
    { key: 'N', name: 'Norte', uFactor: 0.26, dFactor: 0.27, oFactor: 0.27, dtOff: -0.5 },
    { key: 'E', name: 'Este',  uFactor: 0.31, dFactor: 0.32, oFactor: 0.32, dtOff: 0.2 },
    { key: 'S', name: 'Sur',   uFactor: 0.24, dFactor: 0.23, oFactor: 0.23, dtOff: 0.5 },
    { key: 'O', name: 'Oeste', uFactor: 0.19, dFactor: 0.18, oFactor: 0.18, dtOff: -0.2 }
  ];

  const res = [];
  const targetIds = Array.isArray(ids) ? ids : [ids];

  targetIds.forEach(id => {
    const w = MOCK_WAREHOUSES.find(item => item.warehouse_id === id) || {
      warehouse_id: id,
      warehouse_name: id,
      peya_users: 28000,
      dmart_users: 3200,
      orders: 6800,
      aov: 17.5,
      avg_delivery_time_min: 22.0
    };

    const totOrders = w.orders || 6800;
    const totMaus = w.peya_users || 28000;
    const totDmart = w.dmart_users || Math.round(totOrders * 0.45);
    const baseDt = Number(w.avg_delivery_time_min || 22.0);

    ringDist.forEach(rd => {
      const cMaus = Math.max(1, Math.round(totMaus * rd.uShare));
      const dMaus = Math.max(0, Math.round(totDmart * rd.dShare));
      const ords = Math.max(0, Math.round(totOrders * rd.oShare));
      const pen = cMaus > 0 ? Number(((dMaus / cMaus) * 100).toFixed(1)) : 0;
      const dt = Math.max(12, Number((baseDt + rd.dtOffset).toFixed(1)));
      const freq = dMaus > 0 ? Number((ords / dMaus).toFixed(2)) : 2.5;

      // 1. Fila 360° global del anillo
      res.push({
        warehouse_id: w.warehouse_id,
        warehouse_name: w.warehouse_name,
        anillo_order: rd.order,
        anillo: rd.label,
        ringBase: rd.label,
        cuadrante: 'Todos',
        cuadrante_key: 'ALL',
        sectorKey: 'ALL',
        covered_maus: cMaus,
        peya_users: cMaus,
        dmart_maus_covered: dMaus,
        dmart_maus: dMaus,
        orders: ords,
        dmart_orders: ords,
        penetration_pct: pen,
        frequency: freq,
        aov: w.aov || 17.5,
        avg_dt_min: dt,
        avg_dt: dt,
        isHistoricalEstimate: false
      });

      // 2. Filas individuales para cada una de las 4 partes cardinales (Norte, Este, Sur, Oeste)
      CARDINALS.forEach(card => {
        const cardPeya = Math.max(1, Math.round(cMaus * card.uFactor));
        const cardDmart = Math.max(0, Math.round(dMaus * card.dFactor));
        const cardOrds = Math.max(0, Math.round(ords * card.oFactor));
        const cardPen = cardPeya > 0 ? Number(((cardDmart / cardPeya) * 100).toFixed(1)) : pen;
        const cardFreq = cardDmart > 0 ? Number((cardOrds / cardDmart).toFixed(2)) : freq;
        const cardDt = Math.max(12, Number((dt + card.dtOff).toFixed(1)));

        res.push({
          warehouse_id: w.warehouse_id,
          warehouse_name: w.warehouse_name,
          anillo_order: rd.order,
          anillo: rd.label,
          ringBase: rd.label,
          cuadrante: card.name,
          cuadrante_key: card.key,
          sectorKey: card.key,
          covered_maus: cardPeya,
          peya_users: cardPeya,
          dmart_maus_covered: cardDmart,
          dmart_maus: cardDmart,
          orders: cardOrds,
          dmart_orders: cardOrds,
          penetration_pct: cardPen,
          frequency: cardFreq,
          aov: w.aov || 17.5,
          avg_dt_min: cardDt,
          avg_dt: cardDt,
          isHistoricalEstimate: false
        });
      });
    });
  });

  return res;
}

const ALL_STORE_METRICS = generateMockKpiMetrics(MOCK_WAREHOUSES.map(w => w.warehouse_id));
const ALL_STORE_RINGS = generateMockRings(MOCK_WAREHOUSES.map(w => w.warehouse_id));

function buildHtml() {
  const htmlPath = path.join(DIR, '1. StoreExplorer.html');
  const navPath = path.join(DIR, '_nav.html');

  let html = fs.readFileSync(htmlPath, 'utf8');
  let nav = fs.existsSync(navPath) ? fs.readFileSync(navPath, 'utf8') : '';

  // Evaluar nav
  nav = nav.replace(/<\?=\s*\(typeof scriptUrl[^?]+\?.*:.*""\s*\?>/g, '#');
  nav = nav.replace(/<\?=\s*\(typeof scriptUrl[^?]+\?.*:.*\?page=explorer'\s*\?>/g, '#');
  nav = nav.replace(/<\?=\s*\(typeof scriptUrl[^?]+\?.*:.*\?page=benchmark'\s*\?>/g, '#');
  nav = nav.replace(/<\?=\s*\(typeof scriptUrl[^?]+\?.*:.*\?page=analytics'\s*\?>/g, '#');
  nav = nav.replace(/<\?=\s*activePage\s*===\s*'explorer'\s*\?\s*'active'\s*:\s*''\s*\?>/g, 'active');
  nav = nav.replace(/<\?=\s*activePage\s*===\s*'benchmark'\s*\?\s*'active'\s*:\s*''\s*\?>/g, '');
  nav = nav.replace(/<\?=\s*\(typeof activePage[^?]+\)\s*\?>/g, '');
  nav = nav.replace(/<\?\s*if\s*\([^?]+\)\s*\{\s*\?>/g, '');
  nav = nav.replace(/<\?\s*\}\s*\?>/g, '');
  nav = nav.replace(/<\?[\s\S]*?\?>/g, '');

  html = html.replace(/<\?!=\s*include\(['"]_nav['"][\s\S]*?\?>/g, () => nav);

  // Inclusión dinámica de cualquier archivo HTML (estilos, submódulos 1.2.1 a 1.2.6, etc.)
  html = html.replace(/<\?!=\s*include\(['"]([^'"]+)['"](?:\s*,[\s\S]*?)?\);?\s*\?>/g, (match, fileName) => {
    let candidate = fileName.trim();
    if (!candidate.endsWith('.html')) candidate += '.html';
    const filePath = path.join(DIR, candidate);
    if (fs.existsSync(filePath)) {
      return fs.readFileSync(filePath, 'utf8');
    }
    return '';
  });
  html = html.replace(/<\?!=\s*preloadedInitialData\s*\|\|\s*'null'\s*\?>/g, () => JSON.stringify(INITIAL_DATA_PAYLOAD));
  html = html.replace(/<\?=\s*\(typeof isDebugMode[^?]+\)\s*\?>/g, () => 'display:none;');
  html = html.replace(/<\?[\s\S]*?\?>/g, '');

  const mockScript = `
  <script>
    window.showLoading = window.showLoading || function(m) { console.log('[Loading]', m); };
    window.hideLoading = window.hideLoading || function() {};
    window.showToast = window.showToast || function(m, t) { console.log('[Toast ' + t + ']', m); };

    window.MOCK_ALL_METRICS = ${JSON.stringify(ALL_STORE_METRICS)};
    window.MOCK_ALL_RINGS = ${JSON.stringify(ALL_STORE_RINGS)};
    window.MOCK_ALL_POLYGONS = ${JSON.stringify(PRELOADED_POLYGONS)};
    window.MOCK_INITIAL_PAYLOAD = ${JSON.stringify(INITIAL_DATA_PAYLOAD)};

    if (typeof google === 'undefined') window.google = {};
    if (!google.script) {
      google.script = {
        run: {
          _success: null,
          _failure: null,
          withSuccessHandler: function(fn) {
            const runner = Object.create(this);
            runner._success = fn;
            return runner;
          },
          withFailureHandler: function(fn) {
            const runner = Object.create(this);
            runner._failure = fn;
            return runner;
          },
          getStoreExplorerInitialData: function() {
            const self = this;
            setTimeout(() => {
              if (self._success) self._success(window.MOCK_INITIAL_PAYLOAD);
            }, 10);
          },
          getStoreTotalMetrics: function(ids, month) {
            const self = this;
            setTimeout(() => {
              const idSet = new Set((ids || []).map(id => String(id).trim()));
              const filtered = (window.MOCK_ALL_METRICS && window.MOCK_ALL_METRICS.stores)
                ? window.MOCK_ALL_METRICS.stores.filter(s => idSet.has(String(s.warehouse_id).trim()))
                : [];
              if (self._success) self._success({ stores: filtered });
            }, 20);
          },
          getWarehousesMetrics: function(ids, month) {
            return this.getStoreTotalMetrics(ids, month);
          },
          getMultipleStoreMetrics: function(ids, month) {
            return this.getStoreTotalMetrics(ids, month);
          },
          getMultipleStoreRingsData: function(ids, month) {
            const self = this;
            setTimeout(() => {
              const idSet = new Set((ids || []).map(id => String(id).trim()));
              const filtered = (window.MOCK_ALL_RINGS || []).filter(r => idSet.has(String(r.warehouse_id).trim()));
              if (self._success) self._success(filtered);
            }, 20);
          },
          getRingsData: function(ids, month) {
            return this.getMultipleStoreRingsData(ids, month);
          },
          getMultipleStorePolygonsGeoJson: function(ids, month) {
            const self = this;
            setTimeout(() => {
              const idSet = new Set((ids || []).map(id => String(id).trim()));
              const filtered = (window.MOCK_ALL_POLYGONS || []).filter(p => idSet.has(String(p.warehouse_id).trim()));
              if (self._success) self._success(filtered);
            }, 10);
          },
          getWarehousesPolygons: function(ids, month) {
            return this.getMultipleStorePolygonsGeoJson(ids, month);
          },
          calculateUsersInGridCells: function(payload) {
            const self = this;
            setTimeout(() => {
              const cellsData = {};
              const cells = payload.cells || [];
              if (cells.length === 0) {
                if (self._success) self._success({ success: true, cellsData: {} });
                return;
              }

              function calcDistanceKm(lat1, lon1, lat2, lon2) {
                const R = 6371;
                const dLat = (lat2 - lat1) * Math.PI / 180;
                const dLon = (lon2 - lon1) * Math.PI / 180;
                const a = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
                          Math.cos(lat1 * Math.PI / 180) * Math.cos(lat2 * Math.PI / 180) *
                          Math.sin(dLon / 2) * Math.sin(dLon / 2);
                return R * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
              }

              // Agrupar celdas por tienda para calcular su centroide geográfico real
              const cellsByWh = {};
              cells.forEach(c => {
                const wid = String(c.whId || (payload.warehouse_ids && payload.warehouse_ids[0]) || 'AR_506_Microcentro_II').trim();
                if (!cellsByWh[wid]) cellsByWh[wid] = [];
                cellsByWh[wid].push(c);
              });

              Object.entries(cellsByWh).forEach(([wid, storeCells]) => {
                const store = (window.MOCK_ALL_WAREHOUSES || []).find(w => String(w.warehouse_id).trim() === wid) || {
                  warehouse_name: 'Microcentro II',
                  lat: -34.6037,
                  lng: -58.3816
                };

                const whLat = Number(store.lat) || -34.6037;
                const whLng = Number(store.lng) || -58.3816;

                // 1. Evaluar decaimiento gaussiano centrado exactamente alrededor del WHS
                const cellMetrics = storeCells.map(c => {
                  const cLat = (Number(c.minLat) + Number(c.maxLat)) / 2;
                  const cLng = (Number(c.minLng) + Number(c.maxLng)) / 2;
                  const dKm = calcDistanceKm(cLat, cLng, whLat, whLng);

                  // Decaimiento exponencial: máxima concentración en el núcleo (0 - 1.2 km)
                  const spatialDecayDmart = Math.exp(-Math.pow(dKm / 1.70, 1.85));
                  const spatialDecayPeya = Math.max(0.20, Math.exp(-Math.pow(dKm / 3.0, 1.35)));

                  return { cell: c, dKm, spatialDecayDmart, spatialDecayPeya };
                });

                const maxDecay = Math.max(...cellMetrics.map(m => m.spatialDecayDmart)) || 1;

                cellMetrics.forEach(({ cell, dKm, spatialDecayDmart, spatialDecayPeya }) => {
                  const normDecay = spatialDecayDmart / maxDecay;

                  // Platform Users (Peya MAUs) en el cuadrante
                  const pUsers = Math.max(50, Math.round(180 + (spatialDecayPeya * 450) + ((cell.id.charCodeAt(cell.id.length - 1) % 15) * 6)));

                  // Dmart MAUs: FUERTE CONCENTRACIÓN ALREDEDOR DEL WHS (Microcentro II)
                  // Cerca del local (d < 1 km): 40% a 55% penetración -> 180 a 320 compradores (Rojo y Naranja)
                  // A media distancia (1 - 2.5 km): 18% a 30% -> 60 a 140 compradores (Verde y Ámbar)
                  // En los bordes (> 3.0 km): 3% a 10% -> 5 a 30 compradores (Azul y Gris)
                  const penRatio = Math.max(0.04, Math.min(0.55, 0.50 * Math.pow(normDecay, 1.4)));
                  const dUsers = Math.max(0, Math.round(pUsers * penRatio));

                  const freq = (2.2 + (normDecay * 1.1)).toFixed(2);
                  const ords = Math.round(dUsers * Number(freq));
                  const penPct = ((dUsers / pUsers) * 100).toFixed(1);
                  const dtMin = (14.0 + (dKm * 2.8)).toFixed(1);
                  const seamless = Math.max(62, Math.min(97, Math.round(94 - (dKm * 4.2))));

                  cellsData[cell.id] = {
                    total_users: pUsers,
                    peya_users: pUsers,
                    dmart_users: dUsers,
                    plus_users: Math.round(pUsers * 0.22),
                    total_orders: ords,
                    total_gmv: ords * 16.5,
                    penetration_pct: penPct,
                    frequency: freq,
                    afv: '16.5',
                    avg_dt: dtMin,
                    seamless_pct: String(seamless),
                    distance_km: dKm.toFixed(2)
                  };
                });
              });

              if (self._success) {
                self._success({
                  success: true,
                  cellsData: cellsData,
                  bytesProcessed: 765470720,
                  monthBytesProcessed: 1530941440
                });
              }
            }, 300);
          },
          estimateGridUsersBytes: function() {
            const self = this;
            setTimeout(() => {
              if (self._success) self._success({ success: true, bytesProcessed: 765470720 });
            }, 50);
          },
          fetchRealHeatmapPoints: function(payload) {
            const self = this;
            setTimeout(() => {
              const points = [];
              const minLat = Number(payload.min_lat) || -34.65;
              const maxLat = Number(payload.max_lat) || -34.45;
              const minLng = Number(payload.min_lng) || -58.55;
              const maxLng = Number(payload.max_lng) || -58.35;

              MOCK_WAREHOUSES.forEach(w => {
                if (w.lat >= minLat - 0.05 && w.lat <= maxLat + 0.05 && w.lng >= minLng - 0.05 && w.lng <= maxLng + 0.05) {
                  const numPoints = 650;
                  for (let i = 0; i < numPoints; i++) {
                    const angle = Math.random() * Math.PI * 2;
                    const r = Math.pow(Math.random(), 0.65) * 2.8;
                    const dLat = (r * Math.sin(angle)) / 110.574;
                    const dLng = (r * Math.cos(angle)) / (111.320 * Math.cos(w.lat * Math.PI / 180));
                    const pLat = Number((w.lat + dLat).toFixed(5));
                    const pLng = Number((w.lng + dLng).toFixed(5));

                    const isBuyer = Math.random() < 0.28;
                    const ords = isBuyer ? Math.floor(Math.random() * 4) + 1 : 0;
                    points.push({
                      lat: pLat,
                      lng: pLng,
                      peya_users: Math.floor(Math.random() * 3) + 1,
                      dmart_users: isBuyer ? 1 : 0,
                      dmart_orders: ords
                    });
                  }
                }
              });

              if (points.length === 0) {
                const cLat = (minLat + maxLat) / 2;
                const cLng = (minLng + maxLng) / 2;
                const numPoints = 650;
                for (let i = 0; i < numPoints; i++) {
                  const angle = Math.random() * Math.PI * 2;
                  const r = Math.pow(Math.random(), 0.65) * 2.5;
                  const dLat = (r * Math.sin(angle)) / 110.574;
                  const dLng = (r * Math.cos(angle)) / (111.320 * Math.cos(cLat * Math.PI / 180));
                  const isBuyer = Math.random() < 0.28;
                  points.push({
                    lat: Number((cLat + dLat).toFixed(5)),
                    lng: Number((cLng + dLng).toFixed(5)),
                    peya_users: Math.floor(Math.random() * 3) + 1,
                    dmart_users: isBuyer ? 1 : 0,
                    dmart_orders: isBuyer ? Math.floor(Math.random() * 4) + 1 : 0
                  });
                }
              }

              const totalUsers = points.reduce((acc, p) => acc + (p.peya_users || 1), 0);

              if (self._success) {
                self._success({
                  success: true,
                  points: points,
                  totalUsers: totalUsers,
                  bytesProcessed: 485123990,
                  monthBytesProcessed: 1470247980,
                  slots: 12
                });
              }
            }, 300);
          },
          saveCustomZone: function(zone) {
            const self = this;
            setTimeout(() => {
              if (self._success) self._success({ success: true });
            }, 50);
          },
          fetchSavedZones: function() {
            const self = this;
            setTimeout(() => {
              if (self._success) self._success([]);
            }, 50);
          },
          deleteSavedZone: function(id) {
            const self = this;
            setTimeout(() => {
              if (self._success) self._success({ success: true });
            }, 50);
          },
          touchSavedZone: function(id) {},
          logMapsterTelemetry: function() {},
          logBatchButtonClicks: function() {},
          fetchDeferredWeatherForDate: function() {
            if (this._success) this._success({});
          }
        }
      };
    }
  </script>
  `;

  html = html.replace('</head>', () => mockScript + '\n</head>');
  return html;
}

const server = http.createServer((req, res) => {
  if (req.url === '/api/feedback' && req.method === 'POST') {
    let body = '';
    req.on('data', chunk => { body += chunk; });
    req.on('end', () => {
      try {
        const data = JSON.parse(body);
        console.log('[Feedback Recibido]', data);
        res.writeHead(200, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ success: true, received: data }));
      } catch(e) {
        res.writeHead(400, { 'Content-Type': 'application/json' });
        res.end(JSON.stringify({ success: false, error: e.message }));
      }
    });
    return;
  }

  // Ruta dedicada para análisis exclusivo de cuadrantes en Microcentro II
  if (req.url === '/microcentro' || req.url === '/microcentro2' || req.url.startsWith('/microcentro')) {
    const microPath = path.join(__dirname, 'microcentro_grid_map.html');
    if (fs.existsSync(microPath)) {
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(fs.readFileSync(microPath, 'utf8'));
      return;
    }
  }

  if (req.url === '/' || req.url.startsWith('/?')) {
    res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
    res.end(buildHtml());
  } else {
    res.writeHead(404, { 'Content-Type': 'text/plain' });
    res.end('Not Found');
  }
});

server.listen(PORT, () => {
  console.log(`[All-Map Dev Server] Servidor local escuchando en http://localhost:${PORT}`);
});

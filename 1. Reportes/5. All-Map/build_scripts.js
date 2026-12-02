/**
 * build_scripts.js — Compilador y ensamblador de submódulos de Mapster / All-Map
 * Une de forma determinista y valida sintácticamente los 6 submódulos en "1.2 StoreExplorer_scripts.html"
 */
const fs = require('fs');
const path = require('path');

const DIR = __dirname;
const MODULES = [
  '1.2.1 StoreExplorer_core.html',
  '1.2.2 StoreExplorer_polygons.html',
  '1.2.3 StoreExplorer_rings.html',
  '1.2.4 StoreExplorer_grid.html',
  '1.2.5 StoreExplorer_heatmap.html',
  '1.2.6 StoreExplorer_tools.html'
];
const OUTPUT_FILE = path.join(DIR, '1.2 StoreExplorer_scripts.html');

function build() {
  console.log('[Build Scripts] Ensamblando módulos...');
  let combinedJs = [];

  MODULES.forEach(modName => {
    const filePath = path.join(DIR, modName);
    if (!fs.existsSync(filePath)) {
      throw new Error(`Módulo no encontrado: ${modName}`);
    }
    const raw = fs.readFileSync(filePath, 'utf8');
    const clean = raw.replace(/^<script>\s*/i, '').replace(/\s*<\/script>$/i, '');

    // Validar sintaxis individual
    try {
      new Function(clean);
    } catch(e) {
      console.error(`❌ Error de sintaxis en ${modName}:`, e.message);
      throw e;
    }

    combinedJs.push(`\n    // ── INICIO DE MÓDULO: ${modName} ──\n${clean}\n    // ── FIN DE MÓDULO: ${modName} ──\n`);
  });

  const finalOutput = '<script>\n' + combinedJs.join('\n') + '\n</script>';

  // Validar sintaxis global
  const fullJs = finalOutput.replace(/^<script>\s*/i, '').replace(/\s*<\/script>$/i, '');
  new Function(fullJs);

  fs.writeFileSync(OUTPUT_FILE, finalOutput, 'utf8');
  console.log(`✓ Ensamblado con éxito en "${OUTPUT_FILE}" (${finalOutput.split('\n').length} líneas).`);
}

if (require.main === module) {
  try {
    build();
  } catch(err) {
    console.error('Error durante el build:', err.message);
    process.exit(1);
  }
}

module.exports = { build, MODULES, OUTPUT_FILE };

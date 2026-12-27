// Checks GLB files with the Khronos glTF-Validator. Exits 1 when any has an error or a warning.
// Usage: node scripts/validate-glb.mjs <file.glb>...
// Needs: npm install --no-save gltf-validator@2.0.0-dev.3.10 (a test tool; it is not part of the app)
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join } from 'node:path';

const { validateBytes } = createRequire(join(process.cwd(), 'x.js'))('gltf-validator');
const files = process.argv.slice(2);
if (files.length === 0) throw new Error('no files given');
for (const file of files) {
  const { issues, info } = await validateBytes(new Uint8Array(readFileSync(file)));
  const { numErrors, numWarnings, messages } = issues;
  console.log(`${file}: ${numErrors} errors, ${numWarnings} warnings, ${info.totalTriangleCount} triangles`);
  for (const m of messages) console.log(`  ${m.code} ${m.pointer ?? ''}: ${m.message}`);
  if (numErrors + numWarnings > 0) process.exitCode = 1;
}

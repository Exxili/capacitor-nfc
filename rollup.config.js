import { readFileSync } from 'node:fs';

export default {
  input: 'dist/esm/index.js',
  output: [
    {
      file: 'dist/plugin.js',
      format: 'iife',
      name: 'capacitorNFC',
      globals: {
        '@capacitor/core': 'capacitorExports',
      },
      sourcemap: true,
      inlineDynamicImports: true,
    },
    {
      file: 'dist/cjs/index.js',
      format: 'cjs',
      sourcemap: true,
      inlineDynamicImports: true,
      plugins: [
        {
          name: 'commonjs-package',
          generateBundle() {
            // Node and TypeScript both use the nearest package.json to determine module format.
            this.emitFile({ type: 'asset', fileName: 'package.json', source: '{"type":"commonjs"}\n' });
            for (const fileName of ['index.d.ts', 'definitions.d.ts']) {
              this.emitFile({ type: 'asset', fileName, source: readFileSync(`dist/esm/${fileName}`) });
            }
          },
        },
      ],
    },
  ],
  external: ['@capacitor/core'],
};

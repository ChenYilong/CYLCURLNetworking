// ESLint: its recommended rules on the tracked JavaScript files, and typescript-eslint's untyped recommended rules on the
// TypeScript files (scripts/lint/eslint.sh runs it from the repository root). The globals are listed here, one list per
// runtime, so that no-undef reports a name the runtime of a file does not have.
import js from '@eslint/js';
import { defineConfig } from 'eslint/config';
import tseslint from 'typescript-eslint';

const readonly = (names) => Object.fromEntries(names.map((name) => [name, 'readonly']));
const commonjs = ['require', 'module', 'exports', '__dirname', '__filename'];
// What the Node.js files of this repository use (tests and test servers).
const node = ['Buffer', 'console', 'process', 'setTimeout', 'clearTimeout', 'setImmediate', 'setInterval', 'clearInterval', 'TextDecoder', 'URL'];
// The WeChat mini program package: no Node.js globals.
const miniprogram = ['wx', 'module', 'require', 'exports', 'console', 'setTimeout', 'clearTimeout'];

export default defineConfig(
  js.configs.recommended,
  {
    files: ['**/*.js'],
    ignores: ['packages/miniprogram/**/*.js'],
    languageOptions: { sourceType: 'commonjs', globals: readonly([...commonjs, ...node]) },
  },
  { files: ['**/*.mjs'], languageOptions: { sourceType: 'module', globals: readonly(node) } },
  {
    files: ['packages/miniprogram/**/*.js'],
    ignores: ['packages/miniprogram/test/**'],
    languageOptions: { sourceType: 'commonjs', globals: readonly(miniprogram) },
  },
  // The package's tests run in Node.js.
  { files: ['packages/miniprogram/test/**/*.js'], languageOptions: { sourceType: 'commonjs', globals: readonly([...commonjs, ...node]) } },
  { files: ['**/*.ts', '**/*.tsx', '**/*.mts', '**/*.cts'], extends: [tseslint.configs.recommended] },
);

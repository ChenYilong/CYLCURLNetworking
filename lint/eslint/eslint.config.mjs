// ESLint: its recommended rules on the tracked JavaScript files, and typescript-eslint's untyped recommended rules on the
// TypeScript files (scripts/lint/eslint.sh runs it from the repository root).
import js from '@eslint/js';
import tseslint from 'typescript-eslint';

const readonly = (names) => Object.fromEntries(names.map((name) => [name, 'readonly']));
// What Node.js defines, taken from the running Node, plus the CommonJS module names.
const node = readonly(Object.getOwnPropertyNames(globalThis));
const commonjs = readonly(['require', 'module', 'exports', '__dirname', '__filename']);

export default [
  js.configs.recommended,
  ...tseslint.configs.recommended.map((config) => ({ ...config, files: ['**/*.ts', '**/*.tsx'] })),
  { files: ['**/*.js'], languageOptions: { sourceType: 'commonjs', globals: { ...node, ...commonjs } } },
  { files: ['**/*.mjs'], languageOptions: { sourceType: 'module', globals: node } },
  // The WeChat runtime's global in the mini program package.
  { files: ['packages/miniprogram/**/*.js'], languageOptions: { globals: readonly(['wx']) } },
];

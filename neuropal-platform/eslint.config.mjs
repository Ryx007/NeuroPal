import { defineConfig, globalIgnores } from "eslint/config";
import nextVitals from "eslint-config-next/core-web-vitals";
import nextTs from "eslint-config-next/typescript";

const eslintConfig = defineConfig([
  ...nextVitals,
  ...nextTs,
  globalIgnores([
    ".next/**",
    "out/**",
    "build/**",
    "shots/**",
    "next-env.d.ts",
    // Generated from packages/ by the sync scripts, never edited here.
    "src/lib/tokens/**",
    "src/lib/reader-core/**",
    "public/reader/**",
    "src/lib/neuropal/crisis.ts",
  ]),
]);

export default eslintConfig;

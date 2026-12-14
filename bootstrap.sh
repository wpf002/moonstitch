#!/usr/bin/env bash
# Moonstitch infrastructure bootstrap.
# Creates the monorepo tree, configs and env template, then installs pinned deps.
# Safe to re-run: files are only written when missing, so local edits survive.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"

write() { # write <path>  (content on stdin, skipped if file exists)
  local path="$1"
  if [[ -e "$path" ]]; then cat >/dev/null; echo "  keep  $path"; return; fi
  mkdir -p "$(dirname "$path")"
  cat >"$path"
  echo "  write $path"
}

command -v pnpm >/dev/null || { echo "pnpm not found: corepack enable && corepack prepare pnpm@10.28.0 --activate"; exit 1; }

echo "== folders"
mkdir -p apps/api/src apps/api/test apps/ios packages/db/prisma packages/db/src packages/config packages/types/src

echo "== root config"
write .nvmrc <<'EOF'
22
EOF

write .gitignore <<'EOF'
node_modules/
dist/
.turbo/
coverage/
*.log
.env
.env.*
!.env.example
.DS_Store
packages/db/src/generated/
# iOS
apps/ios/*.xcodeproj/
apps/ios/build/
xcuserdata/
DerivedData/
apps/ios/Moonstitch/Config/Secrets.xcconfig
EOF

write .prettierrc <<'EOF'
{
  "semi": true,
  "singleQuote": false,
  "trailingComma": "all",
  "printWidth": 100
}
EOF

write .prettierignore <<'EOF'
dist
node_modules
pnpm-lock.yaml
packages/db/src/generated
apps/ios
EOF

write package.json <<'EOF'
{
  "name": "moonstitch",
  "private": true,
  "type": "module",
  "packageManager": "pnpm@10.28.0",
  "engines": { "node": ">=22" },
  "scripts": {
    "build": "turbo run build",
    "dev": "turbo run dev",
    "lint": "turbo run lint",
    "typecheck": "turbo run typecheck",
    "test": "turbo run test",
    "db:migrate": "pnpm --filter @moonstitch/db migrate:dev",
    "db:deploy": "pnpm --filter @moonstitch/db migrate:deploy",
    "format": "prettier --write ."
  }
}
EOF

write pnpm-workspace.yaml <<'EOF'
packages:
  - "apps/*"
  - "packages/*"
onlyBuiltDependencies:
  - "@prisma/engines"
  - "prisma"
  - "esbuild"
EOF

write turbo.json <<'EOF'
{
  "$schema": "https://turbo.build/schema.json",
  "globalEnv": ["NODE_ENV"],
  "tasks": {
    "build": { "dependsOn": ["^build"], "outputs": ["dist/**"] },
    "dev": { "dependsOn": ["^build"], "cache": false, "persistent": true },
    "lint": {},
    "typecheck": { "dependsOn": ["^build"] },
    "test": { "dependsOn": ["^build"], "env": ["DATABASE_URL", "TEST_DATABASE_URL"] },
    "db:migrate": { "cache": false }
  }
}
EOF

write tsconfig.base.json <<'EOF'
{
  "compilerOptions": {
    "target": "ES2023",
    "lib": ["ES2023"],
    "module": "NodeNext",
    "moduleResolution": "NodeNext",
    "strict": true,
    "noUncheckedIndexedAccess": true,
    "noImplicitOverride": true,
    "exactOptionalPropertyTypes": false,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "forceConsistentCasingInFileNames": true,
    "resolveJsonModule": true,
    "declaration": true,
    "sourceMap": true
  }
}
EOF

write eslint.config.js <<'EOF'
import config from "@moonstitch/config/eslint";

export default config;
EOF

write railway.json <<'EOF'
{
  "$schema": "https://railway.com/railway.schema.json",
  "build": {
    "builder": "RAILPACK",
    "buildCommand": "pnpm install --frozen-lockfile && pnpm turbo run build --filter=@moonstitch/api..."
  },
  "deploy": {
    "startCommand": "pnpm db:deploy && node apps/api/dist/server.js",
    "healthcheckPath": "/health",
    "healthcheckTimeout": 60,
    "restartPolicyType": "ON_FAILURE",
    "restartPolicyMaxRetries": 5
  }
}
EOF

write .env.example <<'EOF'
# --- Database ---
# Postgres connection string. On Railway, reference the Postgres service: ${{Postgres.DATABASE_URL}}
DATABASE_URL=postgresql://postgres:postgres@localhost:5432/moonstitch
# Separate database for `pnpm test` (tests wipe their tables). Optional; falls back to DATABASE_URL.
TEST_DATABASE_URL=postgresql://postgres:postgres@localhost:5432/moonstitch_test

# --- Server ---
PORT=3000
HOST=0.0.0.0
LOG_LEVEL=info

# --- Story generation (Anthropic) ---
# console.anthropic.com > API Keys
ANTHROPIC_API_KEY=
# Model that writes the stories
STORY_MODEL=claude-sonnet-5-5
# Cheaper model that double-checks each story is bedtime-safe
SAFETY_MODEL=claude-haiku-5-5

# --- Illustrations ---
# openai = generate pictures with the OpenAI Images API, none = text-only stories
IMAGE_PROVIDER=openai
# platform.openai.com > API keys (only needed when IMAGE_PROVIDER=openai)
OPENAI_API_KEY=
OPENAI_IMAGE_MODEL=gpt-image-2

# --- Limits ---
# Stories a free device can create per local day (the app sends its time zone)
FREE_DAILY_STORIES=1
# Stories a Plus device can create per local day
PLUS_DAILY_STORIES=20
# Hard cap on stories across ALL devices per UTC day (cost circuit breaker)
GLOBAL_DAILY_STORY_CAP=500
# Illustrations per story: free devices get the cover only, Plus gets every page
FREE_IMAGES_PER_STORY=1
# Library size on free devices (older stories stay stored and reappear on Plus)
FREE_LIBRARY_STORIES=7
# Kid profiles per plan
FREE_MAX_KIDS=1
PLUS_MAX_KIDS=4
EOF

echo "== packages/config"
write packages/config/package.json <<'EOF'
{
  "name": "@moonstitch/config",
  "version": "0.0.0",
  "private": true,
  "type": "module",
  "exports": {
    "./eslint": "./eslint.config.js",
    "./tsconfig": "./tsconfig.json"
  }
}
EOF

write packages/config/tsconfig.json <<'EOF'
{
  "extends": "../../tsconfig.base.json"
}
EOF

write packages/config/eslint.config.js <<'EOF'
import js from "@eslint/js";
import tseslint from "typescript-eslint";

export default tseslint.config(
  { ignores: ["**/dist/**", "**/node_modules/**", "**/generated/**", "apps/ios/**"] },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    rules: {
      "@typescript-eslint/no-unused-vars": ["error", { argsIgnorePattern: "^_" }],
      "@typescript-eslint/consistent-type-imports": "error",
    },
  },
);
EOF

echo "== packages/types"
write packages/types/package.json <<'EOF'
{
  "name": "@moonstitch/types",
  "version": "0.0.0",
  "private": true,
  "type": "module",
  "main": "./dist/index.js",
  "types": "./dist/index.d.ts",
  "exports": { ".": { "types": "./dist/index.d.ts", "default": "./dist/index.js" } },
  "scripts": {
    "build": "tsc -p tsconfig.json",
    "typecheck": "tsc -p tsconfig.json --noEmit",
    "lint": "eslint src"
  }
}
EOF

write packages/types/tsconfig.json <<'EOF'
{
  "extends": "../../tsconfig.base.json",
  "compilerOptions": { "rootDir": "src", "outDir": "dist" },
  "include": ["src"]
}
EOF

echo "== packages/db"
write packages/db/package.json <<'EOF'
{
  "name": "@moonstitch/db",
  "version": "0.0.0",
  "private": true,
  "type": "module",
  "main": "./dist/index.js",
  "types": "./dist/index.d.ts",
  "exports": { ".": { "types": "./dist/index.d.ts", "default": "./dist/index.js" } },
  "scripts": {
    "generate": "prisma generate",
    "build": "prisma generate && tsc -p tsconfig.json",
    "typecheck": "prisma generate && tsc -p tsconfig.json --noEmit",
    "lint": "eslint src --ignore-pattern 'src/generated/**'",
    "migrate:dev": "prisma migrate dev",
    "migrate:deploy": "prisma migrate deploy"
  }
}
EOF

write packages/db/tsconfig.json <<'EOF'
{
  "extends": "../../tsconfig.base.json",
  "compilerOptions": { "rootDir": "src", "outDir": "dist", "noUncheckedIndexedAccess": false },
  "include": ["src"]
}
EOF

write packages/db/prisma.config.ts <<'EOF'
import "dotenv/config";
import path from "node:path";
import { defineConfig } from "prisma/config";

// Load the repo-root .env when running prisma from this package.
import { config } from "dotenv";
config({ path: path.resolve(import.meta.dirname, "../../.env") });

export default defineConfig({
  schema: "prisma/schema.prisma",
  migrations: { path: "prisma/migrations" },
  datasource: {
    url: process.env.DATABASE_URL ?? "postgresql://postgres:postgres@localhost:5432/moonstitch",
  },
});
EOF

echo "== apps/api"
write apps/api/package.json <<'EOF'
{
  "name": "@moonstitch/api",
  "version": "0.0.0",
  "private": true,
  "type": "module",
  "main": "./dist/server.js",
  "scripts": {
    "build": "tsc -p tsconfig.build.json",
    "dev": "tsx watch --env-file-if-exists=../../.env src/server.ts",
    "start": "node dist/server.js",
    "typecheck": "tsc -p tsconfig.json --noEmit",
    "lint": "eslint src test",
    "test": "vitest run"
  }
}
EOF

write apps/api/tsconfig.json <<'EOF'
{
  "extends": "../../tsconfig.base.json",
  "compilerOptions": { "rootDir": ".", "outDir": "dist", "types": ["node"] },
  "include": ["src", "test", "vitest.config.ts"]
}
EOF

write apps/api/tsconfig.build.json <<'EOF'
{
  "extends": "./tsconfig.json",
  "compilerOptions": { "rootDir": "src", "outDir": "dist" },
  "include": ["src"]
}
EOF

echo "== dependencies (pinned)"
pnpm add -w -D --save-exact turbo@2.11.14 typescript@5.9.3 prettier@3.10.2 eslint@10.17.0 @eslint/js@10.0.1 typescript-eslint@8.75.0 @types/node@22.20.8
pnpm add -w -D "@moonstitch/config@workspace:*"
pnpm --filter @moonstitch/config add -D --save-exact @eslint/js@10.0.1 typescript-eslint@8.75.0
pnpm --filter @moonstitch/types add --save-exact zod@4.6.7
pnpm --filter @moonstitch/db add --save-exact @prisma/client@7.10.1 @prisma/adapter-pg@7.10.1 pg@8.23.1
pnpm --filter @moonstitch/db add -D --save-exact prisma@7.10.1 dotenv@18.0.10 @types/pg@8.23.1
pnpm --filter @moonstitch/api add --save-exact "@moonstitch/db@workspace:*" "@moonstitch/types@workspace:*" \
  fastify@5.12.9 @fastify/helmet@13.2.1 @fastify/rate-limit@11.3.0 @fastify/sensible@6.0.8 \
  @anthropic-ai/sdk@1.20.0 zod@4.6.7
pnpm --filter @moonstitch/api add -D --save-exact tsx@4.23.15 vitest@4.1.12 pino-pretty@13.2.0

[[ -f .env ]] || { cp .env.example .env; echo "  wrote .env from .env.example (fill in API keys)"; }

echo "== done. Next: pnpm db:migrate && pnpm dev"

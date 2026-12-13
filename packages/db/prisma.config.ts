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

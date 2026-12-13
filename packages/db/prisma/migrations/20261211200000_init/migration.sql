-- CreateEnum
CREATE TYPE "Plan" AS ENUM ('FREE', 'PLUS');

-- CreateEnum
CREATE TYPE "StoryStatus" AS ENUM ('READY', 'FAILED');

-- CreateEnum
CREATE TYPE "ImageStatus" AS ENUM ('NONE', 'PENDING', 'READY', 'FAILED');

-- CreateTable
CREATE TABLE "Device" (
    "id" UUID NOT NULL,
    "tokenHash" CHAR(64) NOT NULL,
    "plan" "Plan" NOT NULL DEFAULT 'FREE',
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "lastSeenAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "Device_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "Story" (
    "id" UUID NOT NULL,
    "deviceId" UUID NOT NULL,
    "status" "StoryStatus" NOT NULL DEFAULT 'READY',
    "title" VARCHAR(80) NOT NULL,
    "ageYears" SMALLINT NOT NULL,
    "pronoun" VARCHAR(8) NOT NULL,
    "theme" VARCHAR(32) NOT NULL,
    "mood" VARCHAR(16) NOT NULL,
    "lengthMinutes" SMALLINT NOT NULL,
    "interests" TEXT[],
    "sidekickKind" VARCHAR(30),
    "model" VARCHAR(64) NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "Story_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "StoryPage" (
    "id" UUID NOT NULL,
    "storyId" UUID NOT NULL,
    "index" SMALLINT NOT NULL,
    "text" TEXT NOT NULL,
    "scene" TEXT NOT NULL,
    "imageStatus" "ImageStatus" NOT NULL DEFAULT 'NONE',

    CONSTRAINT "StoryPage_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "Image" (
    "id" UUID NOT NULL,
    "pageId" UUID NOT NULL,
    "mimeType" VARCHAR(32) NOT NULL,
    "bytes" BYTEA NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "Image_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE UNIQUE INDEX "Device_tokenHash_key" ON "Device"("tokenHash");

-- CreateIndex
CREATE INDEX "Story_deviceId_createdAt_idx" ON "Story"("deviceId", "createdAt" DESC);

-- CreateIndex
CREATE INDEX "Story_createdAt_idx" ON "Story"("createdAt");

-- CreateIndex
CREATE UNIQUE INDEX "StoryPage_storyId_index_key" ON "StoryPage"("storyId", "index");

-- CreateIndex
CREATE UNIQUE INDEX "Image_pageId_key" ON "Image"("pageId");

-- AddForeignKey
ALTER TABLE "Story" ADD CONSTRAINT "Story_deviceId_fkey" FOREIGN KEY ("deviceId") REFERENCES "Device"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "StoryPage" ADD CONSTRAINT "StoryPage_storyId_fkey" FOREIGN KEY ("storyId") REFERENCES "Story"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "Image" ADD CONSTRAINT "Image_pageId_fkey" FOREIGN KEY ("pageId") REFERENCES "StoryPage"("id") ON DELETE CASCADE ON UPDATE CASCADE;

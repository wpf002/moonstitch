-- CreateEnum
CREATE TYPE "ReportReason" AS ENUM ('SCARY', 'UNSAFE', 'NOT_SLEEPY', 'OTHER');

-- AlterEnum
ALTER TYPE "StoryStatus" ADD VALUE 'REPORTED';

-- CreateTable
CREATE TABLE "StoryReport" (
    "id" UUID NOT NULL,
    "storyId" UUID NOT NULL,
    "reason" "ReportReason" NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "StoryReport_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "StoryReport_createdAt_idx" ON "StoryReport"("createdAt");

-- AddForeignKey
ALTER TABLE "StoryReport" ADD CONSTRAINT "StoryReport_storyId_fkey" FOREIGN KEY ("storyId") REFERENCES "Story"("id") ON DELETE CASCADE ON UPDATE CASCADE;


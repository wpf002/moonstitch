-- AlterTable
ALTER TABLE "Story" ADD COLUMN     "clientRequestId" UUID;

-- CreateIndex
CREATE UNIQUE INDEX "Story_deviceId_clientRequestId_key" ON "Story"("deviceId", "clientRequestId");


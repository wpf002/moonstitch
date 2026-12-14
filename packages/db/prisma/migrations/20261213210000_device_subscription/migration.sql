-- AlterTable
ALTER TABLE "Device" ADD COLUMN     "appStoreOriginalTransactionId" VARCHAR(64),
ADD COLUMN     "planExpiresAt" TIMESTAMP(3);

-- CreateIndex
CREATE INDEX "Device_appStoreOriginalTransactionId_idx" ON "Device"("appStoreOriginalTransactionId");


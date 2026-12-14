-- AlterTable
ALTER TABLE "Device" ADD COLUMN     "appAttestKeyId" VARCHAR(64);

-- CreateTable
CREATE TABLE "AttestChallenge" (
    "value" VARCHAR(64) NOT NULL,
    "expiresAt" TIMESTAMP(3) NOT NULL,

    CONSTRAINT "AttestChallenge_pkey" PRIMARY KEY ("value")
);

-- CreateIndex
CREATE INDEX "AttestChallenge_expiresAt_idx" ON "AttestChallenge"("expiresAt");

-- CreateIndex
CREATE UNIQUE INDEX "Device_appAttestKeyId_key" ON "Device"("appAttestKeyId");


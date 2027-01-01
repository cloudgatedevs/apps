SET XACT_ABORT ON;
BEGIN TRANSACTION;
CREATE TABLE [NestHousehold] (
  [Id] UNIQUEIDENTIFIER NOT NULL DEFAULT NEWID() PRIMARY KEY,
  [OwnerId] BIGINT NOT NULL UNIQUE,
  [Name] NVARCHAR(120) NOT NULL,
  [InviteCode] CHAR(16) NOT NULL UNIQUE,
  [QrProfileId] NVARCHAR(128) COLLATE Latin1_General_100_BIN2 NULL,
  [QrTokenHash] BINARY(32) NULL,
  [QrExpiresAt] DATETIME2(3) NULL,
  CHECK (([QrProfileId] IS NULL AND [QrTokenHash] IS NULL AND [QrExpiresAt] IS NULL)
      OR ([QrProfileId] IS NOT NULL AND [QrTokenHash] IS NOT NULL AND [QrExpiresAt] IS NOT NULL)),
  [Revision] BIGINT NOT NULL DEFAULT 1,
  [Plan] NVARCHAR(MAX) NOT NULL CHECK (ISJSON([Plan]) = 1)
);
CREATE TABLE [NestMember] (
  [UserId] BIGINT NOT NULL PRIMARY KEY,
  [ProfileId] NVARCHAR(128) COLLATE Latin1_General_100_BIN2 NULL,
  [HouseholdId] UNIQUEIDENTIFIER NOT NULL REFERENCES [NestHousehold]([Id])
);
CREATE INDEX [IX_NestMember_HouseholdId] ON [NestMember]([HouseholdId]);
CREATE UNIQUE INDEX [UX_NestMember_Profile] ON [NestMember]([HouseholdId], [ProfileId]) WHERE [ProfileId] IS NOT NULL;
CREATE UNIQUE INDEX [UX_NestHousehold_QrHash] ON [NestHousehold]([QrTokenHash]) WHERE [QrTokenHash] IS NOT NULL;
COMMIT TRANSACTION;

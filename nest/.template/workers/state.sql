SET NOCOUNT ON;
SET XACT_ABORT ON;
-- Cloudgate binds the complete validated JSON scalar as a provider parameter.
DECLARE @payload NVARCHAR(MAX) = N'${NestInput}';
DECLARE @uid BIGINT = TRY_CONVERT(BIGINT, JSON_VALUE(@payload, '$.uid'));
DECLARE @error NVARCHAR(40) = CASE WHEN @uid IS NULL THEN N'invalid' END;
SELECT @error AS [error], LOWER(CONVERT(CHAR(36), h.[Id])) AS [householdId], h.[Name] AS [name],
       (SELECT COUNT(*) FROM [NestMember] a WHERE a.[HouseholdId] = h.[Id]) AS [memberCount],
       CASE WHEN h.[Id] IS NOT NULL THEN LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256',
           CONCAT(N'nest:actor:', h.[Id], N':', @uid)), 2)) END AS [actorKey],
       CASE WHEN h.[OwnerId] = @uid THEN 1 ELSE 0 END AS [owner],
       CASE WHEN h.[OwnerId] = @uid THEN h.[InviteCode] END AS [inviteCode],
       h.[Revision] AS [version], h.[Plan] AS [plan], m.[ProfileId] AS [profileId],
       (SELECT LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256',
                     CONCAT(N'nest:actor:', h.[Id], N':', a.[UserId])), 2)) AS [key],
               a.[ProfileId] AS [profileId], JSON_VALUE(p.[value], '$.name') AS [name]
        FROM [NestMember] a
        INNER JOIN OPENJSON(h.[Plan], '$.people') p
            ON JSON_VALUE(p.[value], '$.id') COLLATE Latin1_General_100_BIN2 = a.[ProfileId]
        WHERE a.[HouseholdId] = h.[Id] AND a.[ProfileId] IS NOT NULL
        ORDER BY a.[ProfileId] FOR JSON PATH) AS [bindings],
       CASE WHEN h.[OwnerId] = @uid AND h.[QrExpiresAt] > SYSUTCDATETIME()
            THEN h.[QrProfileId] END AS [pendingProfileId],
       CASE WHEN h.[OwnerId] = @uid AND h.[QrExpiresAt] > SYSUTCDATETIME()
            THEN REPLACE(CONVERT(CHAR(23), h.[QrExpiresAt], 121), ' ', 'T') + 'Z' END AS [pendingExpiresAt],
       CAST(NULL AS VARCHAR(48)) AS [inviteToken]
FROM (SELECT @uid AS [UserId]) AS caller
LEFT JOIN [NestMember] m ON m.[UserId] = caller.[UserId] AND @error IS NULL
LEFT JOIN [NestHousehold] h ON h.[Id] = m.[HouseholdId];

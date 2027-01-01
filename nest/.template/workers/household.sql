SET NOCOUNT ON;
SET XACT_ABORT ON;
-- Cloudgate binds the complete validated JSON scalar as a provider parameter.
DECLARE @payload NVARCHAR(MAX) = N'${NestInput}';
DECLARE @uid BIGINT = TRY_CONVERT(BIGINT, JSON_VALUE(@payload, '$.uid'));
DECLARE @error NVARCHAR(40) = CASE WHEN @uid IS NULL THEN N'invalid' END;
DECLARE @action NVARCHAR(20) = JSON_VALUE(@payload, '$.action');
DECLARE @expected UNIQUEIDENTIFIER = TRY_CONVERT(UNIQUEIDENTIFIER, JSON_VALUE(@payload, '$.householdId'));
DECLARE @id UNIQUEIDENTIFIER;
DECLARE @issued VARCHAR(48), @digest BINARY(32), @profile NVARCHAR(128);
DECLARE @owner BIGINT, @people NVARCHAR(MAX);
DECLARE @family NVARCHAR(120), @preview NVARCHAR(120);
BEGIN TRANSACTION;
SELECT @id = [HouseholdId], @profile = [ProfileId] FROM [NestMember] WITH (UPDLOCK, HOLDLOCK) WHERE [UserId] = @uid;
IF @uid IS NULL OR @action IS NULL SET @error = N'invalid';
ELSE IF @action = N'create' AND (JSON_QUERY(@payload, '$.plan.notes') IS NULL
        OR EXISTS (SELECT 1 FROM OPENJSON(@payload, '$.plan.notes'))) SET @error = N'invalid';
ELSE IF @action IN (N'create', N'join', N'inspect', N'redeem') AND @id IS NOT NULL SET @error = N'already_member';
ELSE IF @action = N'create' AND DATALENGTH(JSON_QUERY(@payload, '$.plan')) > 800000 SET @error = N'limit';
ELSE IF @action = N'create'
BEGIN
    SET @id = NEWID();
    INSERT INTO [NestHousehold] ([Id], [OwnerId], [Name], [InviteCode], [Plan])
    VALUES (@id, @uid, JSON_VALUE(@payload, '$.name'), LOWER(CONVERT(VARCHAR(16), CRYPT_GEN_RANDOM(8), 2)),
            JSON_QUERY(@payload, '$.plan'));
    -- A new owner creates their own profile first. Never guess a binding for legacy accounts.
    IF JSON_VALUE(@payload, '$.plan.people[0].role') IN (N'Parent', N'Member')
        SET @profile = JSON_VALUE(@payload, '$.plan.people[0].id');
    INSERT INTO [NestMember] ([UserId], [HouseholdId], [ProfileId]) VALUES (@uid, @id, @profile);
END
ELSE IF @action = N'join'
BEGIN
    SELECT @id = [Id] FROM [NestHousehold] WITH (UPDLOCK, HOLDLOCK)
    WHERE [InviteCode] = JSON_VALUE(@payload, '$.inviteCode');
    IF @id IS NULL SET @error = N'not_found';
    ELSE IF (SELECT COUNT(*) FROM [NestMember] WHERE [HouseholdId] = @id) >= 30 SET @error = N'limit';
    ELSE INSERT INTO [NestMember] ([UserId], [HouseholdId]) VALUES (@uid, @id);
END
ELSE IF @action IN (N'inspect', N'redeem')
BEGIN
    SET @digest = HASHBYTES('SHA2_256', CONVERT(VARCHAR(48), JSON_VALUE(@payload, '$.inviteToken')));
    SELECT @id = [Id], @profile = [QrProfileId], @people = JSON_QUERY([Plan], '$.people'), @family = [Name]
    FROM [NestHousehold] WITH (UPDLOCK, HOLDLOCK)
    WHERE [QrTokenHash] = @digest AND [QrExpiresAt] > SYSUTCDATETIME();
    IF @id IS NULL OR @profile IS NULL OR NOT EXISTS (
         SELECT 1 FROM OPENJSON(@people) WHERE JSON_VALUE([value], '$.id') COLLATE Latin1_General_100_BIN2 = @profile)
        SET @error = N'not_found';
    ELSE IF (SELECT COUNT(*) FROM [NestMember] WHERE [HouseholdId] = @id) >= 30 SET @error = N'limit';
    ELSE IF EXISTS (SELECT 1 FROM [NestMember] WHERE [HouseholdId] = @id AND [ProfileId] = @profile)
        SET @error = N'not_found';
    ELSE IF @action = N'inspect'
        SELECT @preview = JSON_VALUE([value], '$.name') FROM OPENJSON(@people)
        WHERE JSON_VALUE([value], '$.id') COLLATE Latin1_General_100_BIN2 = @profile;
    ELSE
    BEGIN
        UPDATE [NestHousehold] SET [QrProfileId] = NULL, [QrTokenHash] = NULL, [QrExpiresAt] = NULL,
            [Revision] = [Revision] + 1
        WHERE [Id] = @id AND [QrTokenHash] = @digest AND [QrExpiresAt] > SYSUTCDATETIME();
        IF @@ROWCOUNT = 0 SET @error = N'not_found';
        ELSE INSERT INTO [NestMember] ([UserId], [HouseholdId], [ProfileId]) VALUES (@uid, @id, @profile);
    END;
END
ELSE IF @expected IS NULL SET @error = N'invalid';
ELSE IF @id IS NULL SET @error = N'not_member';
ELSE IF @id <> @expected SET @error = N'conflict';
ELSE IF @action = N'issue'
BEGIN
    SET @profile = JSON_VALUE(@payload, '$.profileId');
    SELECT @owner = [OwnerId], @people = JSON_QUERY([Plan], '$.people')
    FROM [NestHousehold] WITH (UPDLOCK, HOLDLOCK) WHERE [Id] = @id;
    IF @owner IS NULL OR @owner <> @uid SET @error = N'owner_only';
    ELSE IF NOT EXISTS (SELECT 1 FROM OPENJSON(@people)
             WHERE JSON_VALUE([value], '$.id') COLLATE Latin1_General_100_BIN2 = @profile)
        SET @error = N'not_found';
    ELSE IF EXISTS (SELECT 1 FROM [NestMember] WHERE [HouseholdId] = @id AND [ProfileId] = @profile)
        SET @error = N'profile_locked';
    ELSE IF (SELECT COUNT(*) FROM [NestMember] WHERE [HouseholdId] = @id) >= 30 SET @error = N'limit';
    ELSE
    BEGIN
        SET @issued = LOWER(CONVERT(VARCHAR(48), CRYPT_GEN_RANDOM(24), 2));
        UPDATE [NestHousehold] SET [QrTokenHash] = HASHBYTES('SHA2_256', @issued),
            [QrProfileId] = @profile, [QrExpiresAt] = DATEADD(MINUTE, 10, SYSUTCDATETIME()),
            [Revision] = [Revision] + 1 WHERE [Id] = @id AND [OwnerId] = @uid;
        IF @@ROWCOUNT = 0 SET @error = N'owner_only';
    END;
END
ELSE IF @action = N'cancel'
BEGIN
    UPDATE [NestHousehold] SET [QrProfileId] = NULL, [QrTokenHash] = NULL, [QrExpiresAt] = NULL,
        [Revision] = [Revision] + 1 WHERE [Id] = @id AND [OwnerId] = @uid;
    IF @@ROWCOUNT = 0 SET @error = N'owner_only';
END
ELSE IF @action IN (N'rotate', N'revoke')
BEGIN
    UPDATE [NestHousehold] SET [InviteCode] = LOWER(CONVERT(VARCHAR(16), CRYPT_GEN_RANDOM(8), 2)),
        [QrProfileId] = NULL, [QrTokenHash] = NULL, [QrExpiresAt] = NULL,
        [Revision] = [Revision] + 1 WHERE [Id] = @id AND [OwnerId] = @uid;
    IF @@ROWCOUNT = 0 SET @error = N'owner_only';
    ELSE IF @action = N'revoke'
        DELETE FROM [NestMember] WHERE [HouseholdId] = @id AND [UserId] <> @uid;
END
ELSE IF @action = N'leave'
BEGIN
    IF EXISTS (SELECT 1 FROM [NestHousehold] WHERE [Id] = @id AND [OwnerId] = @uid)
        SET @error = N'owner_required';
    ELSE
    BEGIN
        DELETE FROM [NestMember] WHERE [UserId] = @uid AND [HouseholdId] = @id;
        IF @profile IS NOT NULL UPDATE [NestHousehold] SET [Revision] = [Revision] + 1 WHERE [Id] = @id;
    END;
END
ELSE SET @error = N'invalid';
COMMIT TRANSACTION;
IF @action = N'inspect'
    SELECT @error AS [error],
           CASE WHEN @error IS NULL THEN @family END AS [invitationFamily],
           CASE WHEN @error IS NULL THEN @preview END AS [invitationProfile];
ELSE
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
       CASE WHEN @action = N'issue' AND h.[OwnerId] = @uid AND h.[QrExpiresAt] > SYSUTCDATETIME()
            AND h.[QrTokenHash] = HASHBYTES('SHA2_256', @issued) THEN @issued END AS [inviteToken]
FROM (SELECT @uid AS [UserId]) AS caller
LEFT JOIN [NestMember] m ON m.[UserId] = caller.[UserId] AND m.[HouseholdId] = @id AND @error IS NULL
LEFT JOIN [NestHousehold] h ON h.[Id] = m.[HouseholdId];

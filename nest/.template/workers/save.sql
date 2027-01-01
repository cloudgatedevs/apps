SET NOCOUNT ON;
SET XACT_ABORT ON;
-- Cloudgate binds the complete validated JSON scalar as a provider parameter.
DECLARE @payload NVARCHAR(MAX) = N'${NestInput}';
DECLARE @uid BIGINT = TRY_CONVERT(BIGINT, JSON_VALUE(@payload, '$.uid'));
DECLARE @error NVARCHAR(40) = CASE WHEN @uid IS NULL THEN N'invalid' END;
DECLARE @version BIGINT = TRY_CONVERT(BIGINT, JSON_VALUE(@payload, '$.version'));
DECLARE @plan NVARCHAR(MAX) = JSON_QUERY(@payload, '$.plan');
DECLARE @expected UNIQUEIDENTIFIER = TRY_CONVERT(UNIQUEIDENTIFIER, JSON_VALUE(@payload, '$.householdId'));
DECLARE @id UNIQUEIDENTIFIER;
BEGIN TRANSACTION;
IF @uid IS NULL OR @version IS NULL OR @plan IS NULL OR @expected IS NULL SET @error = N'invalid';
ELSE
BEGIN
    SELECT @id = [HouseholdId] FROM [NestMember] WITH (HOLDLOCK) WHERE [UserId] = @uid;
    IF @id IS NULL SET @error = N'not_member';
    ELSE IF @id <> @expected SET @error = N'conflict';
    ELSE
    BEGIN
        DECLARE @old NVARCHAR(MAX), @owner BIGINT, @people NVARCHAR(MAX), @pending NVARCHAR(128);
        DECLARE @confirmed NVARCHAR(MAX);
        -- Dart String.trim includes Unicode whitespace and BOM. Preserve internal spaces.
        DECLARE @trim NVARCHAR(32) = NCHAR(9)+NCHAR(10)+NCHAR(11)+NCHAR(12)+NCHAR(13)+NCHAR(32)+
            NCHAR(133)+NCHAR(160)+NCHAR(5760)+NCHAR(8192)+NCHAR(8193)+NCHAR(8194)+NCHAR(8195)+
            NCHAR(8196)+NCHAR(8197)+NCHAR(8198)+NCHAR(8199)+NCHAR(8200)+NCHAR(8201)+NCHAR(8202)+
            NCHAR(8232)+NCHAR(8233)+NCHAR(8239)+NCHAR(8287)+NCHAR(12288)+NCHAR(65279);
        SELECT @old = JSON_QUERY([Plan], '$.notes'), @owner = [OwnerId], @people = JSON_QUERY([Plan], '$.people'),
               @confirmed = JSON_QUERY([Plan], '$.events'),
               @pending = CASE WHEN [QrExpiresAt] > SYSUTCDATETIME() THEN [QrProfileId] END
        FROM [NestHousehold] WITH (UPDLOCK, HOLDLOCK) WHERE [Id] = @id AND [Revision] = @version;
        IF @owner IS NULL SET @error = N'conflict';
        -- Only the authenticated owner manages the roster. Roles describe a person,
        -- never their permissions. Compare by exact ID so reordering is harmless and
        -- adding, removing or replacing an unbound profile cannot bypass this check.
        ELSE IF @owner <> @uid AND EXISTS (
            SELECT 1
            FROM OPENJSON(@people)
                WITH ([id] NVARCHAR(128), [name] NVARCHAR(MAX), [role] NVARCHAR(MAX)) original
            FULL OUTER JOIN OPENJSON(@plan, '$.people')
                WITH ([id] NVARCHAR(128), [name] NVARCHAR(MAX), [role] NVARCHAR(MAX)) incoming
                ON original.[id] COLLATE Latin1_General_100_BIN2 = incoming.[id]
            WHERE original.[id] IS NULL OR incoming.[id] IS NULL
               OR CONVERT(VARBINARY(MAX), original.[name]) <> CONVERT(VARBINARY(MAX), incoming.[name])
               OR CONVERT(VARBINARY(MAX), original.[role]) <> CONVERT(VARBINARY(MAX), incoming.[role])
        ) SET @error = N'profile_locked';
        -- Even the owner must release a binding before removing a profile and
        -- cancel a pending invitation before changing the name under review.
        ELSE IF EXISTS (
            SELECT 1 FROM (
                SELECT [ProfileId] AS [target] FROM [NestMember] WHERE [HouseholdId] = @id AND [ProfileId] IS NOT NULL
                UNION ALL SELECT @pending WHERE @pending IS NOT NULL
            ) locked
            LEFT JOIN OPENJSON(@people) original
               ON JSON_VALUE(original.[value], '$.id') COLLATE Latin1_General_100_BIN2 = locked.[target]
            LEFT JOIN OPENJSON(@plan, '$.people') incoming
               ON JSON_VALUE(incoming.[value], '$.id') COLLATE Latin1_General_100_BIN2 = locked.[target]
            WHERE original.[value] IS NULL OR incoming.[value] IS NULL OR
                 (locked.[target] = @pending AND
                  CONVERT(VARBINARY(MAX), JSON_VALUE(original.[value], '$.name')) <>
                  CONVERT(VARBINARY(MAX), JSON_VALUE(incoming.[value], '$.name')))
        ) SET @error = N'profile_locked';
        -- JSON_VALUE truncates scalars over 4,000 characters. Compare the entire data URI
        -- including additions and removals, keyed by exact profile ID and trusted membership.
        ELSE IF EXISTS (
            SELECT 1
            FROM OPENJSON(@people) WITH ([id] NVARCHAR(128), [avatar] NVARCHAR(MAX), [photo] NVARCHAR(MAX)) oldpic
            FULL OUTER JOIN OPENJSON(@plan, '$.people')
                WITH ([id] NVARCHAR(128), [avatar] NVARCHAR(MAX), [photo] NVARCHAR(MAX)) newpic
                ON oldpic.[id] COLLATE Latin1_General_100_BIN2 = newpic.[id]
            LEFT JOIN [NestMember] bound
                ON bound.[HouseholdId] = @id
                AND bound.[ProfileId] = COALESCE(oldpic.[id], newpic.[id]) COLLATE Latin1_General_100_BIN2
            WHERE COALESCE(bound.[UserId], @owner) <> @uid AND (
                CONVERT(VARBINARY(MAX), ISNULL(oldpic.[avatar], N'')) <> CONVERT(VARBINARY(MAX), ISNULL(newpic.[avatar], N''))
                OR CONVERT(VARBINARY(MAX), ISNULL(oldpic.[photo], N'')) <> CONVERT(VARBINARY(MAX), ISNULL(newpic.[photo], N''))
            )
        ) SET @error = N'profile_locked';
        -- A new ID or changed notes must not create a second confirmed booking.
        -- Compare counts per slot to allow unrelated saves and repairs on older
        -- plans. Pending alternatives stay outside this check until confirmed.
        ELSE IF EXISTS (
            SELECT 1
            FROM (VALUES (@confirmed, 1, 0), (JSON_QUERY(@plan, '$.events'), 0, 1))
                AS batch([items], [beforeCount], [afterCount])
            CROSS APPLY OPENJSON(batch.[items]) WITH (
                [who] NVARCHAR(128), [day] NVARCHAR(10), [time] NVARCHAR(5), [title] NVARCHAR(240)
            ) booking
            GROUP BY booking.[who] COLLATE Latin1_General_100_BIN2, booking.[day], booking.[time],
                LOWER(TRIM(@trim FROM booking.[title] COLLATE Latin1_General_100_BIN2) COLLATE Latin1_General_100_CS_AS_SC)
                    COLLATE Latin1_General_100_BIN2
            HAVING SUM(batch.[afterCount]) > 1 AND SUM(batch.[afterCount]) > SUM(batch.[beforeCount])
        ) SET @error = N'duplicate';
        ELSE
        BEGIN
            DECLARE @incoming NVARCHAR(MAX) = JSON_QUERY(@plan, '$.notes');
            DECLARE @head NVARCHAR(MAX) = JSON_QUERY(@incoming, '$[0]');
            DECLARE @fresh INT = CASE WHEN DATALENGTH(JSON_VALUE(@head, '$.actorKey')) = 0
                                    AND DATALENGTH(JSON_VALUE(@head, '$.by')) = 0 THEN 1 ELSE 0 END;
            DECLARE @prior INT = (SELECT COUNT(*) FROM OPENJSON(@old));
            DECLARE @total INT = (SELECT COUNT(*) FROM OPENJSON(@incoming));
            -- Validate retained strings by ordinal and field, independent of JSON key order or escaping.
            -- Only the oldest stored note may be omitted, and only when prepending to a full history.
            IF @old IS NULL OR @incoming IS NULL OR @prior > 60
               OR (@total <> @prior + @fresh AND NOT (@prior = 60 AND @fresh = 1 AND @total = 60))
               OR (@fresh = 1 AND EXISTS (SELECT 1 FROM OPENJSON(@old)
                     WHERE JSON_VALUE([value], '$.id') COLLATE Latin1_General_100_BIN2 = JSON_VALUE(@head, '$.id')))
               OR EXISTS (
                   SELECT CONVERT(INT, n.[key]) - @fresh, f.[key], f.[type], CONVERT(VARBINARY(MAX), f.[value])
                   FROM OPENJSON(@incoming) n CROSS APPLY OPENJSON(n.[value]) f
                   WHERE CONVERT(INT, n.[key]) >= @fresh
                   EXCEPT
                   SELECT CONVERT(INT, n.[key]), f.[key], f.[type], CONVERT(VARBINARY(MAX), f.[value])
                   FROM OPENJSON(@old) n CROSS APPLY OPENJSON(n.[value]) f
               )
                SET @error = N'invalid';
            ELSE
            BEGIN
                IF @fresh = 1
                BEGIN
                    DECLARE @actor CHAR(64) = LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256',
                        CONCAT(N'nest:actor:', @id, N':', @uid)), 2));
                    DECLARE @author NVARCHAR(60) = CASE WHEN @owner = @uid THEN N'Family owner'
                                                         ELSE CONCAT(N'Member ', LEFT(@actor, 8)) END;
                    DECLARE @stamp CHAR(24) = REPLACE(CONVERT(CHAR(23), SYSUTCDATETIME(), 121), ' ', 'T') + 'Z';
                    SET @head = JSON_MODIFY(JSON_MODIFY(JSON_MODIFY(@head, '$.actorKey', @actor),
                                            '$.by', @author), '$.at', @stamp);
                    DECLARE @tail NVARCHAR(MAX);
                    SELECT @tail = STRING_AGG([value], N',') WITHIN GROUP (ORDER BY CONVERT(INT, [key]))
                    FROM OPENJSON(@old) WHERE CONVERT(INT, [key]) < 59;
                    SET @old = CONCAT(N'[', @head, CASE WHEN @tail IS NULL THEN N'' ELSE N',' END, @tail, N']');
                END;
                -- Never persist the client's copy of earlier messages.
                SET @plan = JSON_MODIFY(@plan, 'strict $.notes', JSON_QUERY(@old));
                IF DATALENGTH(@plan) > 800000 SET @error = N'limit';
                ELSE
                BEGIN
                    UPDATE [NestHousehold] SET [Plan] = @plan, [Revision] = [Revision] + 1
                    WHERE [Id] = @id AND [Id] = @expected AND [Revision] = @version;
                    IF @@ROWCOUNT = 0 SET @error = N'conflict';
                END;
            END;
        END;
    END;
END;
COMMIT TRANSACTION;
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
LEFT JOIN [NestMember] m ON m.[UserId] = caller.[UserId] AND m.[HouseholdId] = @id AND @error IS NULL
LEFT JOIN [NestHousehold] h ON h.[Id] = m.[HouseholdId];

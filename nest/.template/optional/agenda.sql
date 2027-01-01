SET NOCOUNT ON;
SET XACT_ABORT ON;
-- A single provider-bound selector. No SQL fragments come from the request.
DECLARE @payload NVARCHAR(MAX) = N'${NestInput}';
DECLARE @uid BIGINT = TRY_CONVERT(BIGINT, JSON_VALUE(@payload, '$.uid'));
DECLARE @op NVARCHAR(20) = JSON_VALUE(@payload, '$.op');
DECLARE @expected CHAR(64) = JSON_VALUE(@payload, '$.revision');
DECLARE @home UNIQUEIDENTIFIER, @plan NVARCHAR(MAX), @version BIGINT, @revision CHAR(64);
DECLARE @error NVARCHAR(32), @status NVARCHAR(32);
DECLARE @events TABLE ([idx] INT PRIMARY KEY, [handle] CHAR(64), [item] NVARCHAR(MAX));
BEGIN TRANSACTION;
IF @uid IS NULL OR @op IS NULL SET @error = N'invalid';
ELSE
BEGIN
    SELECT @home = [HouseholdId] FROM [NestMember] WITH (HOLDLOCK) WHERE [UserId] = @uid;
    SELECT @plan = [Plan], @version = [Revision] FROM [NestHousehold] WITH (UPDLOCK, HOLDLOCK)
    WHERE [Id] = @home;
    IF @plan IS NULL SET @error = N'not_member';
    ELSE
    BEGIN
        SET @revision = LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256',
            CONCAT(N'nest:revision:', @home, N':', @uid, N':', @version)), 2));
        IF @expected IS NOT NULL AND @expected <> @revision SET @error = N'conflict';
        ELSE IF @op = N'agenda'
            INSERT INTO @events ([idx], [handle], [item])
            SELECT CONVERT(INT, [key]), LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256',
                CONCAT(N'nest:event:', @home, N':', @uid, N':', JSON_VALUE([value], '$.id'))), 2)), [value]
            FROM OPENJSON(@plan, '$.events');
    END;
END;
-- Read only from the immutable snapshot after releasing the membership lock.
COMMIT TRANSACTION;
DECLARE @start CHAR(10) = JSON_VALUE(@payload, '$.start');
DECLARE @end CHAR(10) = JSON_VALUE(@payload, '$.end');
DECLARE @offset INT = TRY_CONVERT(INT, JSON_VALUE(@payload, '$.offset'));
DECLARE @page NVARCHAR(MAX);
IF @error IS NULL AND (@op <> N'agenda' OR @offset IS NULL OR @offset < 0 OR @offset >= 1500
    OR (@offset > 0 AND @expected IS NULL)
    OR TRY_CONVERT(DATE, @start, 23) IS NULL OR TRY_CONVERT(DATE, @end, 23) IS NULL
    OR DATEDIFF(DAY, TRY_CONVERT(DATE, @start, 23), TRY_CONVERT(DATE, @end, 23)) NOT BETWEEN 0 AND 6)
    SET @error = N'invalid';
IF @error IS NULL
    SET @page = (
        SELECT e.[handle], JSON_VALUE(e.[item], '$.title') AS [title],
               JSON_VALUE(e.[item], '$.day') AS [day], JSON_VALUE(e.[item], '$.time') AS [time],
               JSON_VALUE(e.[item], '$.kind') AS [kind], JSON_VALUE(e.[item], '$.place') AS [place],
               ISNULL(JSON_VALUE(p.[value], '$.name'), N'') AS [who],
               CONVERT(BIT, CASE WHEN JSON_VALUE(e.[item], '$.done') = 'true' THEN 1 ELSE 0 END) AS [done]
        FROM @events e
        LEFT JOIN OPENJSON(@plan, '$.people') p
          ON JSON_VALUE(p.[value], '$.id') COLLATE Latin1_General_100_BIN2 = JSON_VALUE(e.[item], '$.who')
        WHERE JSON_VALUE(e.[item], '$.day') BETWEEN @start AND @end
        ORDER BY JSON_VALUE(e.[item], '$.day'), JSON_VALUE(e.[item], '$.time'), e.[idx]
        OFFSET @offset ROWS FETCH NEXT 26 ROWS ONLY FOR JSON PATH
    );
SELECT @error AS [error], CASE WHEN @error IS NULL THEN @revision END AS [revision],
       @offset AS [offset], COALESCE(@page, N'[]') AS [events];

SET NOCOUNT ON;
SET XACT_ABORT ON;
-- Cloudgate binds the complete validated JSON scalar as a provider parameter.
DECLARE @payload NVARCHAR(MAX) = N'${NestInput}';
DECLARE @uid BIGINT = TRY_CONVERT(BIGINT, JSON_VALUE(@payload, '$.uid'));
DECLARE @item NVARCHAR(MAX) = JSON_QUERY(@payload, '$.item');
DECLARE @person NVARCHAR(120) = JSON_VALUE(@payload, '$.who');
DECLARE @id UNIQUEIDENTIFIER, @plan NVARCHAR(MAX), @who NVARCHAR(128) = N'';
DECLARE @error NVARCHAR(40), @status NVARCHAR(40);
BEGIN TRANSACTION;
IF @uid IS NULL OR @item IS NULL OR @person IS NULL
    SET @error = N'invalid';
ELSE
BEGIN
    SELECT @id = [HouseholdId] FROM [NestMember] WITH (HOLDLOCK) WHERE [UserId] = @uid;
    SELECT @plan = [Plan] FROM [NestHousehold] WITH (UPDLOCK, HOLDLOCK) WHERE [Id] = @id;
    IF @plan IS NULL
        SET @error = N'not_member';
    ELSE IF @person <> N''
    BEGIN
        SELECT @who = CASE WHEN COUNT(*) = 1 THEN MAX(JSON_VALUE([value], '$.id')) END
        FROM OPENJSON(@plan, '$.people')
        WHERE LOWER(LTRIM(RTRIM(JSON_VALUE([value], '$.name')))) = LOWER(@person);
        IF @who IS NULL SET @error = N'unknown_member';
    END;
END;
IF @error IS NULL
BEGIN
    SET @item = JSON_MODIFY(@item, '$.who', @who);
    SET @item = JSON_MODIFY(@item, '$.id', LOWER(CONVERT(VARCHAR(36),NEWID())));
    IF EXISTS (
        SELECT 1 FROM (
            SELECT [value] FROM OPENJSON(@plan, '$.pending')
            UNION ALL
            SELECT [value] FROM OPENJSON(@plan, '$.events')
        ) AS entries
        WHERE JSON_VALUE([value], '$.who') = @who
          AND JSON_VALUE([value], '$.day') = JSON_VALUE(@item, '$.day')
          AND JSON_VALUE([value], '$.time') = JSON_VALUE(@item, '$.time')
          AND JSON_VALUE([value], '$.title') = JSON_VALUE(@item, '$.title')
          AND JSON_VALUE([value], '$.place') = JSON_VALUE(@item, '$.place')
          AND ISNULL(JSON_VALUE([value], '$.note'), N'') = JSON_VALUE(@item, '$.note')
          AND JSON_VALUE([value], '$.kind') = JSON_VALUE(@item, '$.kind')
    ) SET @status = N'duplicate';
    ELSE IF (SELECT COUNT(*) FROM OPENJSON(@plan, '$.pending')) >= 200 SET @error = N'limit';
    ELSE
    BEGIN
        SET @plan = JSON_MODIFY(@plan, 'append $.pending', JSON_QUERY(@item));
        SET @plan = JSON_MODIFY(@plan, '$.read', CAST(0 AS BIT));
        SET @plan = JSON_MODIFY(@plan, '$.source', N'ChatGPT');
        IF DATALENGTH(@plan) > 800000 SET @error = N'limit';
        ELSE
        BEGIN
            UPDATE [NestHousehold] SET [Plan] = @plan, [Revision] = [Revision] + 1 WHERE [Id] = @id;
            SET @status = N'pending';
        END;
    END;
END;
COMMIT TRANSACTION;
SELECT @error AS [error], @status AS [status];

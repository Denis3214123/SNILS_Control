/*
  =============================================================================
  Создание базы данных SnilsControl для SQL Server Management Studio (SSMS)
  =============================================================================

  Как выполнить:
    1. Откройте SSMS
    2. Подключитесь к локальному серверу (например: localhost или .\SQLEXPRESS)
    3. Файл -> Открыть -> выберите этот скрипт
    4. Нажмите F5 (Выполнить)

  Скрипт можно запускать повторно — объекты пересоздаются безопасно.
*/

USE master;
GO

IF NOT EXISTS (SELECT 1 FROM sys.databases WHERE name = N'SnilsControl')
BEGIN
    CREATE DATABASE SnilsControl
    COLLATE Cyrillic_General_CI_AS;
END;
GO

USE SnilsControl;
GO

/* -------------------------------------------------------------------------- */
/* Таблицы                                                                    */
/* -------------------------------------------------------------------------- */

IF OBJECT_ID(N'dbo.Persons', N'U') IS NOT NULL
    DROP TABLE dbo.Persons;
GO

CREATE TABLE dbo.Persons
(
    PersonId     INT            IDENTITY(1, 1) NOT NULL,
    LastName     NVARCHAR(100)  NOT NULL,
    FirstName    NVARCHAR(100)  NOT NULL,
    MiddleName   NVARCHAR(100)  NULL,
    Snils        NVARCHAR(14)   NOT NULL,
    BirthDate    DATE           NULL,
    IsActive     BIT            NOT NULL CONSTRAINT DF_Persons_IsActive DEFAULT (1),
    CreatedAt    DATETIME2(0)   NOT NULL CONSTRAINT DF_Persons_CreatedAt DEFAULT (SYSDATETIME()),
    UpdatedAt    DATETIME2(0)   NULL,

    CONSTRAINT PK_Persons PRIMARY KEY CLUSTERED (PersonId),
    CONSTRAINT UQ_Persons_Snils UNIQUE (Snils)
);
GO

IF OBJECT_ID(N'dbo.SnilsValidationLog', N'U') IS NOT NULL
    DROP TABLE dbo.SnilsValidationLog;
GO

CREATE TABLE dbo.SnilsValidationLog
(
    LogId        BIGINT         IDENTITY(1, 1) NOT NULL,
    PersonId     INT            NULL,
    Snils        NVARCHAR(14)   NOT NULL,
    IsValid      BIT            NOT NULL,
    ErrorMessage NVARCHAR(500)  NULL,
    CheckedAt    DATETIME2(0)   NOT NULL CONSTRAINT DF_SnilsValidationLog_CheckedAt DEFAULT (SYSDATETIME()),

    CONSTRAINT PK_SnilsValidationLog PRIMARY KEY CLUSTERED (LogId),
    CONSTRAINT FK_SnilsValidationLog_Persons
        FOREIGN KEY (PersonId) REFERENCES dbo.Persons (PersonId)
);
GO

CREATE INDEX IX_SnilsValidationLog_CheckedAt
    ON dbo.SnilsValidationLog (CheckedAt DESC);
GO

/* -------------------------------------------------------------------------- */
/* Тип для массовой передачи СНИЛС                                            */
/* -------------------------------------------------------------------------- */

IF EXISTS (SELECT 1 FROM sys.types WHERE name = N'SnilsListType' AND is_table_type = 1)
    DROP TYPE dbo.SnilsListType;
GO

CREATE TYPE dbo.SnilsListType AS TABLE
(
    Id    INT           NOT NULL,
    Snils NVARCHAR(32)  NOT NULL,
    PRIMARY KEY (Id)
);
GO

/* -------------------------------------------------------------------------- */
/* Функции проверки (алгоритм = SNILS_Control.Core.SnilsValidator)            */
/* -------------------------------------------------------------------------- */

CREATE OR ALTER FUNCTION dbo.fn_SnilsCalculateChecksum (@NumberPart BIGINT)
RETURNS INT
AS
BEGIN
    IF @NumberPart < 0 OR @NumberPart > 999999999
        RETURN NULL;

    DECLARE @i   INT    = 1;
    DECLARE @sum INT    = 0;
    DECLARE @n   BIGINT = @NumberPart;

    WHILE @n > 0
    BEGIN
        SET @sum = @sum + (@n % 10) * @i;
        SET @n   = @n / 10;
        SET @i   = @i + 1;
    END;

    RETURN (@sum % 101) % 100;
END;
GO

CREATE OR ALTER FUNCTION dbo.fn_SnilsExtractDigits (@Snils NVARCHAR(32))
RETURNS NVARCHAR(11)
AS
BEGIN
    DECLARE @digits NVARCHAR(11) = N'';
    DECLARE @pos    INT          = 1;
    DECLARE @ch     NCHAR(1);

    WHILE @pos <= LEN(@Snils)
    BEGIN
        SET @ch = SUBSTRING(@Snils, @pos, 1);
        IF @ch LIKE N'[0-9]'
            SET @digits = @digits + @ch;
        SET @pos = @pos + 1;
    END;

    RETURN @digits;
END;
GO

CREATE OR ALTER FUNCTION dbo.fn_SnilsIsValid (@Snils NVARCHAR(32))
RETURNS BIT
AS
BEGIN
    DECLARE @digits NVARCHAR(11) = dbo.fn_SnilsExtractDigits(@Snils);

    IF LEN(@digits) <> 11
        RETURN 0;

    DECLARE @NumberPart   BIGINT = CAST(LEFT(@digits, 9) AS BIGINT);
    DECLARE @ChecksumPart INT    = CAST(RIGHT(@digits, 2) AS INT);

    -- Контрольное число не проверяется для номеров <= 001-001-998
    IF @NumberPart <= 1001998
        RETURN 1;

    DECLARE @Calculated INT = dbo.fn_SnilsCalculateChecksum(@NumberPart);
    RETURN CASE WHEN @Calculated = @ChecksumPart THEN 1 ELSE 0 END;
END;
GO

CREATE OR ALTER FUNCTION dbo.fn_SnilsFormat (@Snils NVARCHAR(32))
RETURNS NVARCHAR(14)
AS
BEGIN
    DECLARE @digits NVARCHAR(11) = dbo.fn_SnilsExtractDigits(@Snils);

    IF LEN(@digits) <> 11
        RETURN NULL;

    RETURN
        SUBSTRING(@digits, 1, 3) + N'-' +
        SUBSTRING(@digits, 4, 3) + N'-' +
        SUBSTRING(@digits, 7, 3) + N' ' +
        SUBSTRING(@digits, 10, 2);
END;
GO

/* -------------------------------------------------------------------------- */
/* Триггер: проверка СНИЛС при INSERT / UPDATE                              */
/* -------------------------------------------------------------------------- */

CREATE OR ALTER TRIGGER dbo.tr_Persons_CheckSnils
ON dbo.Persons
AFTER INSERT, UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1
        FROM inserted i
        WHERE i.Snils IS NOT NULL
          AND dbo.fn_SnilsIsValid(i.Snils) = 0
    )
    BEGIN
        RAISERROR(N'Обнаружен некорректный СНИЛС. Проверьте контрольное число.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;
END;
GO

/* -------------------------------------------------------------------------- */
/* Хранимые процедуры                                                         */
/* -------------------------------------------------------------------------- */

CREATE OR ALTER PROCEDURE dbo.usp_ValidateSnils
    @Snils NVARCHAR(32)
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        @Snils                                              AS OriginalSnils,
        dbo.fn_SnilsFormat(@Snils)                          AS FormattedSnils,
        dbo.fn_SnilsIsValid(@Snils)                         AS IsValid,
        CASE
            WHEN LEN(dbo.fn_SnilsExtractDigits(@Snils)) <> 11
                THEN N'СНИЛС должен содержать 11 цифр.'
            WHEN dbo.fn_SnilsIsValid(@Snils) = 0
                THEN N'Неверное контрольное число.'
            ELSE NULL
        END                                                 AS ErrorMessage;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ValidateSnilsBatch
    @SnilsList dbo.SnilsListType READONLY
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        s.Id,
        s.Snils                                             AS OriginalSnils,
        dbo.fn_SnilsFormat(s.Snils)                         AS FormattedSnils,
        dbo.fn_SnilsIsValid(s.Snils)                        AS IsValid,
        CASE
            WHEN LEN(dbo.fn_SnilsExtractDigits(s.Snils)) <> 11
                THEN N'СНИЛС должен содержать 11 цифр.'
            WHEN dbo.fn_SnilsIsValid(s.Snils) = 0
                THEN N'Неверное контрольное число.'
            ELSE NULL
        END                                                 AS ErrorMessage
    FROM @SnilsList s
    ORDER BY s.Id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_ValidateAllPersons
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO dbo.SnilsValidationLog (PersonId, Snils, IsValid, ErrorMessage)
    SELECT
        p.PersonId,
        p.Snils,
        dbo.fn_SnilsIsValid(p.Snils),
        CASE
            WHEN dbo.fn_SnilsIsValid(p.Snils) = 1 THEN NULL
            ELSE N'Неверное контрольное число.'
        END
    FROM dbo.Persons p;

    SELECT
        p.PersonId,
        p.LastName,
        p.FirstName,
        p.Snils,
        dbo.fn_SnilsIsValid(p.Snils) AS IsValid
    FROM dbo.Persons p
    ORDER BY p.PersonId;
END;
GO

CREATE OR ALTER PROCEDURE dbo.usp_AddPerson
    @LastName   NVARCHAR(100),
    @FirstName  NVARCHAR(100),
    @MiddleName NVARCHAR(100) = NULL,
    @Snils      NVARCHAR(32),
    @BirthDate  DATE          = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SET @Snils = dbo.fn_SnilsFormat(@Snils);

    INSERT INTO dbo.Persons (LastName, FirstName, MiddleName, Snils, BirthDate)
    VALUES (@LastName, @FirstName, @MiddleName, @Snils, @BirthDate);

    SELECT SCOPE_IDENTITY() AS PersonId;
END;
GO

/* -------------------------------------------------------------------------- */
/* Представление для удобного просмотра                                       */
/* -------------------------------------------------------------------------- */

CREATE OR ALTER VIEW dbo.vw_PersonsWithValidation
AS
SELECT
    p.PersonId,
    p.LastName,
    p.FirstName,
    p.MiddleName,
    p.Snils,
    p.BirthDate,
    p.IsActive,
    dbo.fn_SnilsIsValid(p.Snils) AS IsSnilsValid,
    p.CreatedAt,
    p.UpdatedAt
FROM dbo.Persons p;
GO

/* -------------------------------------------------------------------------- */
/* Тестовые данные                                                            */
/* -------------------------------------------------------------------------- */

INSERT INTO dbo.Persons (LastName, FirstName, MiddleName, Snils, BirthDate)
VALUES
    (N'Иванов',   N'Иван',   N'Иванович',   N'112-233-445 95', '1985-03-15'),
    (N'Петрова',  N'Мария',  N'Сергеевна',  N'001-001-998 45', '1990-07-22'),
    (N'Сидоров',  N'Алексей', NULL,          N'000-000-001 00', '1978-11-30');
GO

/* -------------------------------------------------------------------------- */
/* Проверка после развёртывания                                               */
/* -------------------------------------------------------------------------- */

PRINT N'База данных SnilsControl успешно создана.';
PRINT N'';
PRINT N'--- Проверка функций ---';

SELECT dbo.fn_SnilsIsValid(N'112-233-445 95') AS Test_Valid_Example;      -- 1
SELECT dbo.fn_SnilsIsValid(N'112-233-445 96') AS Test_Invalid_Checksum;   -- 0
SELECT dbo.fn_SnilsCalculateChecksum(112233445) AS Test_Calculated;        -- 95

PRINT N'';
PRINT N'--- Зарегистрированные лица ---';
SELECT * FROM dbo.vw_PersonsWithValidation;

PRINT N'';
PRINT N'--- Пример массовой проверки ---';
DECLARE @batch dbo.SnilsListType;
INSERT INTO @batch (Id, Snils) VALUES
    (1, N'112-233-445 95'),
    (2, N'112-233-445 96'),
    (3, N'001-001-998 99');
EXEC dbo.usp_ValidateSnilsBatch @SnilsList = @batch;
GO

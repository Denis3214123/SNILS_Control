/*
  Функции проверки СНИЛС для Microsoft SQL Server.
  Алгоритм совпадает с модулем SNILS_Control.Core.SnilsValidator.

  Порог: контрольное число проверяется только для номеров > 001-001-998 (1001998).
*/

-- Расчёт контрольного числа по 9 цифрам номера
CREATE OR ALTER FUNCTION dbo.fn_SnilsCalculateChecksum (@NumberPart BIGINT)
RETURNS INT
AS
BEGIN
    IF @NumberPart < 0 OR @NumberPart > 999999999
        RETURN NULL;

    DECLARE @i INT = 1;
    DECLARE @sum INT = 0;
    DECLARE @n BIGINT = @NumberPart;

    WHILE @n > 0
    BEGIN
        SET @sum = @sum + (@n % 10) * @i;
        SET @n = @n / 10;
        SET @i = @i + 1;
    END;

    RETURN (@sum % 101) % 100;
END;
GO

-- Проверка одного СНИЛС (строка в любом формате: 112-233-445 95, 11223344595 и т.д.)
CREATE OR ALTER FUNCTION dbo.fn_SnilsIsValid (@Snils NVARCHAR(32))
RETURNS BIT
AS
BEGIN
    DECLARE @digits NVARCHAR(11) = '';
    DECLARE @pos INT = 1;
    DECLARE @ch NCHAR(1);

    WHILE @pos <= LEN(@Snils)
    BEGIN
        SET @ch = SUBSTRING(@Snils, @pos, 1);
        IF @ch LIKE '[0-9]'
            SET @digits = @digits + @ch;
        SET @pos = @pos + 1;
    END;

    IF LEN(@digits) <> 11
        RETURN 0;

    DECLARE @NumberPart BIGINT = CAST(LEFT(@digits, 9) AS BIGINT);
    DECLARE @ChecksumPart INT = CAST(RIGHT(@digits, 2) AS INT);

    IF @NumberPart <= 1001998
        RETURN 1;

    DECLARE @Calculated INT = dbo.fn_SnilsCalculateChecksum(@NumberPart);
    RETURN CASE WHEN @Calculated = @ChecksumPart THEN 1 ELSE 0 END;
END;
GO

-- Пример триггера проверки при вставке/обновлении
/*
CREATE OR ALTER TRIGGER tr_Persons_CheckSnils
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
        RAISERROR(N'Обнаружен некорректный СНИЛС.', 16, 1);
        ROLLBACK TRANSACTION;
        RETURN;
    END;
END;
GO
*/

-- Пример процедуры массовой проверки
/*
CREATE OR ALTER PROCEDURE dbo.usp_ValidateSnilsBatch
    @SnilsList dbo.SnilsListType READONLY  -- таблица (Id INT, Snils NVARCHAR(32))
AS
BEGIN
    SET NOCOUNT ON;

    SELECT
        s.Id,
        s.Snils,
        dbo.fn_SnilsIsValid(s.Snils) AS IsValid
    FROM @SnilsList s;
END;
GO
*/

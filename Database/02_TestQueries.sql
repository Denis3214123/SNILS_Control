/*
  Тестовые запросы для базы SnilsControl (выполнять после 01_CreateDatabase.sql)
*/

USE SnilsControl;
GO

-- Проверка одного СНИЛС
EXEC dbo.usp_ValidateSnils @Snils = N'112-233-445 95';
EXEC dbo.usp_ValidateSnils @Snils = N'11223344596';

-- Добавление нового человека (триггер проверит СНИЛС)
EXEC dbo.usp_AddPerson
    @LastName   = N'Козлов',
    @FirstName  = N'Дмитрий',
    @MiddleName = N'Петрович',
    @Snils      = N'12345678964',   -- подставьте корректный СНИЛС
    @BirthDate  = '1995-01-10';

-- Попытка вставить некорректный СНИЛС (должна завершиться ошибкой триггера)
/*
INSERT INTO dbo.Persons (LastName, FirstName, Snils)
VALUES (N'Тестов', N'Ошибка', N'112-233-445 00');
*/

-- Массовая проверка списка
DECLARE @list dbo.SnilsListType;
INSERT INTO @list (Id, Snils) VALUES
    (1, N'112-233-445 95'),
    (2, N'987-654-321 09'),
    (3, N'invalid');
EXEC dbo.usp_ValidateSnilsBatch @SnilsList = @list;

-- Проверка всех записей в таблице + запись в журнал
EXEC dbo.usp_ValidateAllPersons;

SELECT TOP 20 * FROM dbo.SnilsValidationLog ORDER BY CheckedAt DESC;

-- Все лица с признаком валидности
SELECT * FROM dbo.vw_PersonsWithValidation;

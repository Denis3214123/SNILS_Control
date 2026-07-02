# SNILS_Control

Проверка контрольного числа СНИЛС: WPF-приложение, C#-модуль и скрипты для SQL Server.

## Требования

- [.NET 9 SDK](https://dotnet.microsoft.com/download)
- Windows (для WPF-интерфейса)
- **SQL Server** — только если нужна работа с базой данных (опционально)

## Быстрый старт — только приложение

WPF-приложение **не требует базы данных**. Оно работает автономно.

```powershell
git clone https://github.com/Denis3214123/SNILS_Control.git
cd SNILS_Control
dotnet run --project SNILS_Control
```

Или откройте `SNILS_Control.sln` в Visual Studio и нажмите F5.

## Подключение к базе данных (SQL Server)

> **Важно:** десктопное приложение сейчас **не подключается** к SQL Server напрямую.  
> База данных нужна для серверной проверки СНИЛС (триггеры, хранимые процедуры, массовая валидация на стороне СУБД).

### Шаг 1. Установите SQL Server

Подойдёт любой из вариантов:
- SQL Server Express
- SQL Server Developer
- Локальный экземпляр `.\SQLEXPRESS`

Также установите **SQL Server Management Studio (SSMS)**.

### Шаг 2. Выполните скрипт создания базы

1. Откройте **SSMS** и подключитесь к серверу (`localhost`, `.\SQLEXPRESS` и т.д.).
2. Меню **Файл → Открыть → Файл**.
3. Выберите файл из репозитория:

```
Database/01_CreateDatabase.sql
```

4. Нажмите **F5** (Выполнить).

Скрипт создаст:
- базу данных `SnilsControl`;
- таблицы `Persons`, `SnilsValidationLog`;
- функции `fn_SnilsIsValid`, `fn_SnilsCalculateChecksum`;
- процедуры `usp_ValidateSnils`, `usp_ValidateSnilsBatch`, `usp_AddPerson`;
- триггер `tr_Persons_CheckSnils`;
- тестовые данные (3 записи).

### Шаг 3. Проверьте работу

Откройте и выполните в SSMS:

```
Database/02_TestQueries.sql
```

Или вручную:

```sql
USE SnilsControl;
EXEC dbo.usp_ValidateSnils @Snils = N'112-233-445 95';
SELECT * FROM dbo.vw_PersonsWithValidation;
```

## Структура проекта

```
SNILS_Control/
├── SNILS_Control/          # WPF-приложение
│   └── Core/               # Модуль SnilsValidator (C#)
├── Database/
│   ├── 01_CreateDatabase.sql   # Создание БД (запускать первым)
│   ├── 02_TestQueries.sql      # Примеры запросов
│   └── SnilsValidation.sql       # Только функции (без создания БД)
└── SNILS_Control.sln
```

## Алгоритм проверки

Контрольное число проверяется **только для номеров больше 001-001-998**.

1. Каждая цифра номера умножается на позицию с конца (9, 8, …, 1).
2. Произведения суммируются.
3. Сумма делится на 101.
4. Последние две цифры остатка — контрольное число.

Пример: `112-233-445 95` → контрольное число `95` ✓

## Использование C#-модуля в коде

```csharp
using SNILS_Control.Core;

var result = SnilsValidator.Validate("112-233-445 95");
if (!result.IsValid)
    Console.WriteLine(result.ErrorMessage);

// Массовая проверка
var results = SnilsValidator.ValidateMany(snilsList);
```

## Лицензия

MIT (при необходимости добавьте файл LICENSE).

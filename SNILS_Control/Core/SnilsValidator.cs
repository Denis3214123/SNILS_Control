namespace SNILS_Control.Core;

/// <summary>
/// Пакет функций проверки контрольного числа СНИЛС.
/// Пригоден для предварительной валидации ввода и для вызова из прикладного кода (в т.ч. CLR в СУБД).
/// </summary>
public static class SnilsValidator
{
  /// <summary>
  /// Порог: контрольное число проверяется только для номеров строго больше 001-001-998.
  /// </summary>
  public const long ChecksumThreshold = 1_001_998;

  private const int NumberDigits = 9;
  private const int ChecksumDigits = 2;
  private const int TotalDigits = NumberDigits + ChecksumDigits;

  /// <summary>Проверяет СНИЛС в произвольном строковом представлении.</summary>
  public static SnilsValidationResult Validate(string? snils) =>
      Validate(snils.AsSpan());

  /// <summary>Проверяет СНИЛС без выделения строки на куче.</summary>
  public static SnilsValidationResult Validate(ReadOnlySpan<char> snils)
  {
    var input = snils.ToString();
    Span<char> digits = stackalloc char[TotalDigits];

    if (!TryParseDigits(snils, digits, out var error))
      return SnilsValidationResult.Invalid(input, error);

    return ValidateParsed(input, digits);
  }

  /// <summary>Проверяет СНИЛС по числовой части и контрольному числу.</summary>
  public static SnilsValidationResult Validate(long numberPart, int checksumPart)
  {
    var input = Format(numberPart, checksumPart);

    if (numberPart < 0 || numberPart > 999_999_999)
      return SnilsValidationResult.Invalid(input, "Числовая часть СНИЛС должна содержать 9 цифр.");

    if (checksumPart < 0 || checksumPart > 99)
      return SnilsValidationResult.Invalid(input, "Контрольное число должно быть от 00 до 99.");

    Span<char> digits = stackalloc char[TotalDigits];
    if (!TryWriteDigits(numberPart, checksumPart, digits))
      return SnilsValidationResult.Invalid(input, "Некорректные компоненты СНИЛС.");

    return ValidateParsed(input, digits);
  }

  /// <summary>Проверяет СНИЛС по отдельным строковым частям.</summary>
  public static SnilsValidationResult Validate(string numberPart, string checksumPart) =>
      Validate(numberPart.AsSpan(), checksumPart.AsSpan());

  /// <summary>Проверяет СНИЛС по отдельным частям без выделения строк.</summary>
  public static SnilsValidationResult Validate(ReadOnlySpan<char> numberPart, ReadOnlySpan<char> checksumPart)
  {
    Span<char> buffer = stackalloc char[TotalDigits + 16];
    var length = 0;

    foreach (var ch in numberPart)
    {
      if (ch is >= '0' and <= '9')
        buffer[length++] = ch;
    }

    foreach (var ch in checksumPart)
    {
      if (ch is >= '0' and <= '9')
        buffer[length++] = ch;
    }

    return Validate(buffer[..length]);
  }

  /// <summary>Безопасная проверка с признаком успеха разбора.</summary>
  public static bool TryValidate(string? snils, out SnilsValidationResult result)
  {
    result = Validate(snils);
    return result.IsValid;
  }

  /// <summary>Нужна ли проверка контрольного числа для данной числовой части.</summary>
  public static bool RequiresChecksumValidation(long numberPart) => numberPart > ChecksumThreshold;

  /// <summary>
  /// Рассчитывает контрольное число по 9 цифрам номера.
  /// </summary>
  public static int CalculateChecksum(long numberPart)
  {
    Span<char> digits = stackalloc char[NumberDigits];
    TryWriteNumberDigits(numberPart, digits);
    return CalculateChecksum(digits);
  }

  /// <summary>Рассчитывает контрольное число по 9 цифрам номера.</summary>
  public static int CalculateChecksum(ReadOnlySpan<char> numberDigits)
  {
    if (numberDigits.Length != NumberDigits)
      throw new ArgumentException($"Ожидается ровно {NumberDigits} цифр.", nameof(numberDigits));

    var sum = 0;
    for (var i = 0; i < NumberDigits; i++)
    {
      var digit = numberDigits[i] - '0';
      var position = NumberDigits - i;
      sum += digit * position;
    }

    return (sum % 101) % 100;
  }

  /// <summary>Массовая многопоточная проверка списка СНИЛС.</summary>
  public static IReadOnlyList<SnilsValidationResult> ValidateMany(
      IEnumerable<string> snilsList,
      ParallelOptions? options = null)
  {
    ArgumentNullException.ThrowIfNull(snilsList);

    var source = snilsList as IList<string> ?? snilsList.ToList();
    var results = new SnilsValidationResult[source.Count];

    Parallel.For(0, source.Count, options ?? new ParallelOptions(), i =>
    {
      results[i] = Validate(source[i]);
    });

    return results;
  }

  /// <summary>Массовая проверка с потокобезопасной записью результатов.</summary>
  public static IReadOnlyList<SnilsValidationResult> ValidateMany(
      IEnumerable<string> snilsList,
      IProgress<(int Processed, int Total)>? progress,
      ParallelOptions? options = null,
      CancellationToken cancellationToken = default)
  {
    ArgumentNullException.ThrowIfNull(snilsList);

    var source = snilsList as IList<string> ?? snilsList.ToList();
    var results = new SnilsValidationResult[source.Count];
    var processed = 0;

    var parallelOptions = options ?? new ParallelOptions();
    parallelOptions.CancellationToken = cancellationToken;

    Parallel.For(0, source.Count, parallelOptions, i =>
    {
      cancellationToken.ThrowIfCancellationRequested();
      results[i] = Validate(source[i]);
      var current = Interlocked.Increment(ref processed);
      progress?.Report((current, source.Count));
    });

    return results;
  }

  /// <summary>Асинхронная массовая проверка (выполняется в пуле потоков).</summary>
  public static Task<IReadOnlyList<SnilsValidationResult>> ValidateManyAsync(
      IEnumerable<string> snilsList,
      IProgress<(int Processed, int Total)>? progress = null,
      ParallelOptions? options = null,
      CancellationToken cancellationToken = default) =>
      Task.Run(() => ValidateMany(snilsList, progress, options, cancellationToken), cancellationToken);

  /// <summary>Форматирует СНИЛС в вид XXX-XXX-XXX YY.</summary>
  public static string Format(long numberPart, int checksumPart) =>
      $"{numberPart:D9} {checksumPart:D2}"
          .Insert(3, "-")
          .Insert(7, "-")
          .Trim();

  private static SnilsValidationResult ValidateParsed(string input, ReadOnlySpan<char> digits)
  {
    var numberPart = ParseLong(digits[..NumberDigits]);
    var checksumPart = ParseInt(digits[NumberDigits..]);
    var checksumRequired = RequiresChecksumValidation(numberPart);
    var calculatedChecksum = checksumRequired ? CalculateChecksum(digits[..NumberDigits]) : checksumPart;
    var checksumValid = !checksumRequired || calculatedChecksum == checksumPart;

    return new SnilsValidationResult
    {
      OriginalInput = input,
      IsFormatValid = true,
      IsChecksumRequired = checksumRequired,
      NumberPart = numberPart,
      ChecksumPart = checksumPart,
      CalculatedChecksum = calculatedChecksum,
      IsChecksumValid = checksumValid,
      IsValid = checksumValid,
      ErrorMessage = checksumValid
          ? null
          : $"Неверное контрольное число. Ожидалось {calculatedChecksum:D2}, указано {checksumPart:D2}."
    };
  }

  private static bool TryParseDigits(ReadOnlySpan<char> snils, Span<char> digits, out string error)
  {
    var count = 0;

    foreach (var ch in snils)
    {
      if (ch is >= '0' and <= '9')
      {
        if (count == TotalDigits)
        {
          error = "СНИЛС должен содержать ровно 11 цифр.";
          return false;
        }

        digits[count++] = ch;
      }
    }

    if (count != TotalDigits)
    {
      error = count == 0
          ? "СНИЛС не указан."
          : $"СНИЛС должен содержать ровно 11 цифр (найдено {count}).";
      return false;
    }

    error = string.Empty;
    return true;
  }

  private static bool TryWriteDigits(long numberPart, int checksumPart, Span<char> digits)
  {
    if (!TryWriteNumberDigits(numberPart, digits[..NumberDigits]))
      return false;

    digits[NumberDigits] = (char)('0' + checksumPart / 10);
    digits[NumberDigits + 1] = (char)('0' + checksumPart % 10);
    return true;
  }

  private static bool TryWriteNumberDigits(long numberPart, Span<char> digits)
  {
    if (numberPart < 0 || numberPart > 999_999_999)
      return false;

    for (var i = NumberDigits - 1; i >= 0; i--)
    {
      digits[i] = (char)('0' + numberPart % 10);
      numberPart /= 10;
    }

    return true;
  }

  private static long ParseLong(ReadOnlySpan<char> digits)
  {
    long value = 0;
    foreach (var ch in digits)
      value = value * 10 + (ch - '0');
    return value;
  }

  private static int ParseInt(ReadOnlySpan<char> digits)
  {
    var value = 0;
    foreach (var ch in digits)
      value = value * 10 + (ch - '0');
    return value;
  }
}

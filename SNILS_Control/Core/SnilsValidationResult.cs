namespace SNILS_Control.Core;

/// <summary>
/// Результат проверки страхового номера (СНИЛС).
/// </summary>
public sealed class SnilsValidationResult
{
    public required string OriginalInput { get; init; }
    public bool IsValid { get; init; }
    public bool IsFormatValid { get; init; }
    public bool IsChecksumValid { get; init; }
    public bool IsChecksumRequired { get; init; }
    public long NumberPart { get; init; }
    public int ChecksumPart { get; init; }
    public int CalculatedChecksum { get; init; }
    public string? ErrorMessage { get; init; }
    public string FormattedSnils => SnilsValidator.Format(NumberPart, ChecksumPart);

    public static SnilsValidationResult Invalid(string input, string errorMessage) => new()
    {
        OriginalInput = input,
        IsValid = false,
        IsFormatValid = false,
        IsChecksumValid = false,
        IsChecksumRequired = false,
        ErrorMessage = errorMessage
    };
}

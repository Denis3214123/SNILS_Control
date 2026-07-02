using System.Collections.ObjectModel;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using SNILS_Control.Core;

namespace SNILS_Control;

public partial class MainWindow : Window
{
    private readonly ObservableCollection<BulkResultRow> _bulkResults = [];
    private CancellationTokenSource? _bulkCts;

    public MainWindow()
    {
        InitializeComponent();
        BulkResultsGrid.ItemsSource = _bulkResults;
    }

    private void SingleSnilsInput_KeyDown(object sender, KeyEventArgs e)
    {
        if (e.Key == Key.Enter)
            CheckSingle_Click(sender, e);
    }

    private void CheckSingle_Click(object sender, RoutedEventArgs e)
    {
        var result = SnilsValidator.Validate(SingleSnilsInput.Text);
        ShowSingleResult(result);
    }

    private void ClearSingle_Click(object sender, RoutedEventArgs e)
    {
        SingleSnilsInput.Clear();
        SingleResultPanel.Visibility = Visibility.Collapsed;
    }

    private void ShowSingleResult(SnilsValidationResult result)
    {
        SingleResultPanel.Visibility = Visibility.Visible;

        if (result.IsValid)
        {
            SingleStatusIcon.Fill = (Brush)FindResource("SuccessBrush");
            SingleStatusText.Text = result.IsChecksumRequired
                ? "СНИЛС корректен"
                : "СНИЛС корректен (контрольное число не проверяется)";
            SingleStatusText.Foreground = (Brush)FindResource("SuccessBrush");
            SingleErrorText.Visibility = Visibility.Collapsed;
        }
        else
        {
            SingleStatusIcon.Fill = (Brush)FindResource("ErrorBrush");
            SingleStatusText.Text = "СНИЛС некорректен";
            SingleStatusText.Foreground = (Brush)FindResource("ErrorBrush");
            SingleErrorText.Text = result.ErrorMessage ?? "Неизвестная ошибка";
            SingleErrorText.Visibility = Visibility.Visible;
        }

        if (result.IsFormatValid)
        {
            SingleFormatted.Text = result.FormattedSnils;
            SingleNumberPart.Text = result.NumberPart.ToString("D9");
            SingleChecksum.Text = result.ChecksumPart.ToString("D2");
            SingleCalculated.Text = result.IsChecksumRequired
                ? result.CalculatedChecksum.ToString("D2")
                : "— (не требуется)";
        }
        else
        {
            SingleFormatted.Text = "—";
            SingleNumberPart.Text = "—";
            SingleChecksum.Text = "—";
            SingleCalculated.Text = "—";
        }
    }

    private async void CheckBulk_Click(object sender, RoutedEventArgs e)
    {
        if (_bulkCts is not null)
        {
            _bulkCts.Cancel();
            return;
        }

        var lines = BulkInput.Text
            .Split(['\r', '\n'], StringSplitOptions.RemoveEmptyEntries)
            .Select(l => l.Trim())
            .Where(l => !string.IsNullOrWhiteSpace(l))
            .ToList();

        if (lines.Count == 0)
        {
            MessageBox.Show("Введите хотя бы один СНИЛС.", "Массовая проверка",
                MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }

        _bulkResults.Clear();
        BulkProgress.Visibility = Visibility.Visible;
        BulkProgress.Value = 0;
        BulkCheckButton.Content = "Отменить";
        BulkValidCount.Text = "Валидных: 0";
        BulkInvalidCount.Text = "Невалидных: 0";
        BulkTotalCount.Text = $"Всего: {lines.Count}";

        _bulkCts = new CancellationTokenSource();
        var progress = new Progress<(int Processed, int Total)>(p =>
        {
            BulkProgress.Value = (double)p.Processed / p.Total * 100;
        });

        var options = new ParallelOptions
        {
            CancellationToken = _bulkCts.Token,
            MaxDegreeOfParallelism = GetSelectedThreadCount()
        };

        try
        {
            var results = await SnilsValidator.ValidateManyAsync(lines, progress, options, _bulkCts.Token);

            for (var i = 0; i < results.Count; i++)
            {
                var r = results[i];
                _bulkResults.Add(new BulkResultRow
                {
                    Index = i + 1,
                    FormattedSnils = r.IsFormatValid ? r.FormattedSnils : r.OriginalInput,
                    Status = r.IsValid ? "Валиден" : "Ошибка",
                    Message = r.IsValid
                        ? (r.IsChecksumRequired ? "Контрольное число верно" : "Без проверки КЧ")
                        : r.ErrorMessage ?? "Ошибка"
                });
            }

            var valid = results.Count(r => r.IsValid);
            BulkValidCount.Text = $"Валидных: {valid}";
            BulkInvalidCount.Text = $"Невалидных: {results.Count - valid}";
        }
        catch (OperationCanceledException)
        {
            BulkTotalCount.Text += " (отменено)";
        }
        finally
        {
            _bulkCts.Dispose();
            _bulkCts = null;
            BulkCheckButton.Content = "Запустить проверку";
            BulkProgress.Visibility = Visibility.Collapsed;
        }
    }

    private int GetSelectedThreadCount()
    {
        return ThreadCountCombo.SelectedIndex switch
        {
            1 => 1,
            2 => 2,
            3 => 4,
            4 => 8,
            _ => Environment.ProcessorCount
        };
    }

    private void LoadSample_Click(object sender, RoutedEventArgs e)
    {
        BulkInput.Text = string.Join(Environment.NewLine,
        [
            "112-233-445 95",
            "001-001-998 45",
            "123-456-789 00",
            "000-000-001 00",
            "987-654-321 09",
            "11223344596",
            "invalid"
        ]);
    }

    private sealed class BulkResultRow
    {
        public int Index { get; init; }
        public string FormattedSnils { get; init; } = "";
        public string Status { get; init; } = "";
        public string Message { get; init; } = "";
    }
}

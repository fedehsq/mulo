import 'package:amule_mcp/src/powershell.dart';
import 'package:test/test.dart';

void main() {
  group('PowerShell', () {
    test('an absolute path, under the Windows folder', () {
      expect(
        powershellPath(const {'SystemRoot': r'D:\Win'}),
        r'D:\Win\System32\WindowsPowerShell\v1.0\powershell.exe',
      );
      expect(
        powershellPath(const {}),
        r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe',
      );
    });

    test('the script travels in clear, without a profile or double quotes', () {
      // No -EncodedCommand: encoded PowerShell that decrypts with DPAPI is
      // what antivirus software blocks as a credential stealer.
      expect(powershellArguments("Write-Output 'è'"), [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        "Write-Output 'è'",
      ]);
      expect(
        () => powershellArguments('Write-Output "x"'),
        throwsArgumentError,
      );
    });

    test('a literal does not close on a quote, not even a typographic one', () {
      expect(powershellLiteral(r'C:\a b\$x'), r"'C:\a b\$x'");
      expect(powershellLiteral("l'app"), "'l''app'");
      expect(powershellLiteral('l\u2019app'), "'l\u2019\u2019app'");
    });
  });
}

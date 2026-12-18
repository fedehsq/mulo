/// The absolute path of Windows PowerShell 5.1, present on every supported
/// Windows. Absolute, not `powershell` looked up on the PATH: an executable
/// with that name in a folder that comes first would read the secrets in our
/// place. [environment] is the process's: `SystemRoot` says where Windows is,
/// which is not always `C:`.
String powershellPath(Map<String, String> environment) {
  final root = environment['SystemRoot'] ?? r'C:\Windows';
  return '$root\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
}

/// The arguments to run [script]: no profile (the person writes it, and it
/// could print to stdout), no prompts, with `-Command`.
///
/// Not `-EncodedCommand`: encoded PowerShell that decrypts with DPAPI and
/// prints base64 is the signature of a credential stealer, and antivirus
/// software (EDR, ASR rules) blocks it. The script is readable as it is, and
/// holds no `"`: Windows' command-line quoting rules touch only those, and
/// paths go in as [powershellLiteral].
List<String> powershellArguments(String script) {
  if (script.contains('"')) throw ArgumentError.value(script, 'script');
  return ['-NoProfile', '-NonInteractive', '-Command', script];
}

/// [text] as a PowerShell string literal: in single quotes, where nothing
/// expands, with the quotes doubled. The typographic ones too: PowerShell also
/// reads U+2018–U+201B as a single quote, and one of those in a folder name
/// would close the string.
String powershellLiteral(String text) {
  final quotes = RegExp("['\u2018-\u201B]");
  final escaped = text.replaceAllMapped(
    quotes,
    (match) => '${match[0]}${match[0]}',
  );
  return "'$escaped'";
}

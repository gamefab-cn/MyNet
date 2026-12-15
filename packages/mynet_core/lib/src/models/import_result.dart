import 'proxy_profile.dart';

class ImportIssue {
  final int? line;
  final String input;
  final String message;

  const ImportIssue(this.message, {this.line, this.input = ''});

  @override
  String toString() => line == null ? message : '第 $line 行：$message';
}

class ShareLinkImportResult {
  final List<ProxyProfile> profiles = [];
  final List<ImportIssue> issues = [];

  bool get isEmpty => profiles.isEmpty;
  int get importedCount => profiles.length;
  int get skippedCount => issues.length;
}

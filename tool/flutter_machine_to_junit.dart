import 'dart:convert';
import 'dart:io';

String xml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

class CaseResult {
  CaseResult(this.name, this.suite, this.seconds, this.status, this.detail);
  final String name;
  final String suite;
  final double seconds;
  final String status;
  final String detail;
}

Future<void> main() async {
  final suites = <int, String>{};
  final starts = <int, Map<String, dynamic>>{};
  final errors = <int, List<String>>{};
  final results = <int, Map<String, dynamic>>{};
  final globalErrors = <String>[];
  var sawDone = false;

  await for (final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.trim().isEmpty) continue;
    final dynamic decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      continue;
    }
    if (decoded is! Map<String, dynamic>) continue;
    final event = decoded;
    switch (event['type']) {
      case 'suite':
        final suite = event['suite'];
        if (suite is Map) {
          final id = suite['id'];
          if (id is int) suites[id] = (suite['path'] ?? 'Flutter tests').toString();
        }
        break;
      case 'testStart':
        final test = event['test'];
        if (test is Map) {
          final id = test['id'];
          if (id is int) starts[id] = Map<String, dynamic>.from(test);
        }
        break;
      case 'error':
        final id = event['testID'];
        final message = [
          event['error']?.toString(),
          event['stackTrace']?.toString(),
        ].where((v) => v != null && v!.isNotEmpty).join('\n');
        if (id is int) {
          errors.putIfAbsent(id, () => <String>[]).add(message);
        } else if (message.isNotEmpty) {
          globalErrors.add(message);
        }
        break;
      case 'testDone':
        final id = event['testID'];
        if (id is int) results[id] = Map<String, dynamic>.from(event);
        break;
      case 'done':
        sawDone = true;
        break;
    }
  }

  final grouped = <String, List<CaseResult>>{};
  for (final entry in results.entries) {
    final id = entry.key;
    final result = entry.value;
    final start = starts[id] ?? <String, dynamic>{};
    final suiteId = start['suiteID'];
    final suite = suites[suiteId] ?? 'Flutter tests';
    final name = (start['name'] ?? 'test-$id').toString();
    final skipped = result['skipped'] == true || result['result'] == 'skipped';
    final status = skipped
        ? 'skipped'
        : (result['result'] == 'success' ? 'passed' : 'failed');
    final milliseconds = result['time'];
    final seconds = milliseconds is num ? milliseconds / 1000.0 : 0.0;
    final detail = (errors[id] ?? <String>[]).join('\n');
    grouped.putIfAbsent(suite, () => <CaseResult>[]).add(
      CaseResult(name, suite, seconds, status, detail),
    );
  }

  if (results.isEmpty && globalErrors.isEmpty) {
    stderr.writeln('Flutter machine output contained no completed tests.');
    exitCode = 2;
    return;
  }
  if (!sawDone) {
    stderr.writeln('Flutter machine output ended without a done event.');
    exitCode = 2;
    return;
  }

  final output = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>\n<testsuites>\n');
  var total = 0;
  var failures = 0;
  var skipped = 0;
  var totalSeconds = 0.0;
  for (final entry in grouped.entries) {
    final cases = entry.value;
    final suiteFailures = cases.where((c) => c.status == 'failed').length;
    final suiteSkipped = cases.where((c) => c.status == 'skipped').length;
    final suiteSeconds = cases.fold<double>(0, (sum, c) => sum + c.seconds);
    total += cases.length;
    failures += suiteFailures;
    skipped += suiteSkipped;
    totalSeconds += suiteSeconds;
    output.writeln('  <testsuite name="\${xml(entry.key)}" tests="\${cases.length}" failures="$suiteFailures" errors="0" skipped="$suiteSkipped" time="\${suiteSeconds.toStringAsFixed(3)}">');
    for (final test in cases) {
      output.write('    <testcase classname="\${xml(test.suite)}" name="\${xml(test.name)}" time="\${test.seconds.toStringAsFixed(3)}">');
      if (test.status == 'skipped') {
        output.write('<skipped/>');
      } else if (test.status == 'failed') {
        final detail = test.detail.isEmpty ? 'Flutter test failed.' : test.detail;
        output.write('<failure message="\${xml(detail.split('\n').first)}">\${xml(detail)}</failure>');
      }
      output.writeln('</testcase>');
    }
    output.writeln('  </testsuite>');
  }
  if (globalErrors.isNotEmpty) {
    output.writeln('  <testsuite name="Flutter test runner" tests="1" failures="1" errors="0" skipped="0" time="0.000">');
    output.writeln('    <testcase classname="Flutter test runner" name="unhandled runner error" time="0.000"><failure message="\${xml(globalErrors.first)}">\${xml(globalErrors.join('\n'))}</failure></testcase>');
    output.writeln('  </testsuite>');
    total += 1;
    failures += 1;
  }
  output.writeln('</testsuites>');
  stdout.write(output.toString());
  stderr.writeln('JUnit summary: $total tests, $failures failures, $skipped skipped, \${totalSeconds.toStringAsFixed(3)} seconds.');
}

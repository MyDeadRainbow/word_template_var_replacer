import 'dart:io';

import 'package:args/args.dart';
import 'package:word_template_var_replacer/word_template_var_replacer.dart';

const String version = '0.0.1';

/// Defines supported switches and the repeatable variable assignment option.
ArgParser buildParser() {
  return ArgParser()
    ..addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Print this usage information.',
    )
    ..addFlag(
      'verbose',
      abbr: 'v',
      negatable: false,
      help: 'Show the number of replacements made.',
    )
    ..addFlag('version', negatable: false, help: 'Print the tool version.')
    ..addMultiOption(
      'var',
      abbr: 'D',
      valueHelp: 'name=value',
      help: 'Set a document variable. May be specified multiple times.',
    );
}

/// Prints the command format along with the parser-generated option details.
void printUsage(ArgParser argParser) {
  print(
    'Usage: dart run word_template_var_replacer <input.docx> <output.docx> '
    '--var <name=value> [--var <name=value> ...]',
  );
  print(argParser.usage);
}

/// Parses the command, validates inputs, invokes the DOCX processor, and
/// reports failures with a non-zero process exit code.
void main(List<String> arguments) {
  final ArgParser argParser = buildParser();
  late ArgResults results;
  try {
    // Handle malformed switches separately so the user gets usage guidance.
    results = argParser.parse(arguments);
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    stderr.writeln();
    printUsage(argParser);
    exitCode = 64;
    return;
  }

  if (results.flag('help')) {
    printUsage(argParser);
    return;
  }
  if (results.flag('version')) {
    print('word_template_var_replacer version: $version');
    return;
  }

  // The tool always reads one template and writes a distinct output document.
  if (results.rest.length != 2) {
    stderr.writeln('Expected an input and output .docx path.');
    stderr.writeln();
    printUsage(argParser);
    exitCode = 64;
    return;
  }

  try {
    // Parse each --var name=value at its first equals sign so values may
    // themselves contain equals signs, and reject ambiguous duplicate names.
    final variables = <String, String>{};
    for (final assignment in results.multiOption('var')) {
      final separator = assignment.indexOf('=');
      if (separator <= 0) {
        throw FormatException(
          'Invalid variable assignment "$assignment". Use name=value.',
        );
      }

      final name = assignment.substring(0, separator);
      if (!RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(name)) {
        throw FormatException('Invalid variable name "$name".');
      }
      if (variables.containsKey(name)) {
        throw FormatException('Variable "$name" was specified more than once.');
      }
      variables[name] = assignment.substring(separator + 1);
    }

    final inputPath = results.rest[0];
    final outputPath = results.rest[1];
    // Protect the template from accidental replacement by the generated file.
    if (File(inputPath).absolute.path.toLowerCase() ==
        File(outputPath).absolute.path.toLowerCase()) {
      throw FormatException('Input and output paths must be different.');
    }

    final replacementCount = replaceDocx(
      File(inputPath),
      File(outputPath),
      variables,
    );
    // Keep ordinary output concise; verbose mode is intended for scripts and
    // troubleshooting where the exact number of substitutions is useful.
    if (results.flag('verbose')) {
      print('Replaced $replacementCount variable occurrence(s).');
    } else {
      print('Created $outputPath');
    }
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  } on FileSystemException catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
  }
}

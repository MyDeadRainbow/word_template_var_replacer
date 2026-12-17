import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:test/test.dart';
import 'package:word_template_var_replacer/word_template_var_replacer.dart';
import 'package:xml/xml.dart';

void main() {
  test('replaces values across runs and in other Word XML parts', () {
    final temporaryDirectory = Directory.systemTemp.createTempSync(
      'word-template-replacer-',
    );
    final input = File('${temporaryDirectory.path}\\template.docx');
    final output = File('${temporaryDirectory.path}\\result.docx');
    // Build a small ZIP fixture directly so this test isolates replacement
    // behavior without depending on a generated document from Word.
    final archive = Archive()
      ..add(ArchiveFile.string('[Content_Types].xml', '<Types/>'))
      ..add(
        ArchiveFile.string(
          'word/document.xml',
          r'<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Hello ${cust</w:t></w:r><w:r><w:t>omer}, ${empty} ${missing}</w:t></w:r></w:p></w:body></w:document>',
        ),
      )
      ..add(
        ArchiveFile.string(
          'word/header1.xml',
          r'<w:hdr xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:p><w:r><w:t>${name}</w:t></w:r></w:p></w:hdr>',
        ),
      )
      ..add(ArchiveFile.string('custom.xml', r'<x>${customer}</x>'));
    input.writeAsBytesSync(ZipEncoder().encode(archive));

    try {
      final count = replaceDocx(input, output, {
        'customer': 'A & B',
        'empty': '',
        'name': 'Alice',
      });

      expect(count, 3);
      final result = ZipDecoder().decodeBytes(output.readAsBytesSync());
      final document = XmlDocument.parse(
        utf8.decode(result.find('word/document.xml')!.content),
      );
      final header = XmlDocument.parse(
        utf8.decode(result.find('word/header1.xml')!.content),
      );
      expect(document.rootElement.innerText, 'Hello A & B,  ${r'${missing}'}');
      expect(header.rootElement.innerText, 'Alice');
      expect(
        utf8.decode(result.find('custom.xml')!.content),
        r'<x>${customer}</x>',
      );
    } finally {
      temporaryDirectory.deleteSync(recursive: true);
    }
  });

  test('rejects archives without a Word document part', () {
    final temporaryDirectory = Directory.systemTemp.createTempSync(
      'word-template-replacer-',
    );
    final input = File('${temporaryDirectory.path}\\not-a-docx.docx');
    final output = File('${temporaryDirectory.path}\\not-a-docx-output.docx');
    input.writeAsBytesSync(
      ZipEncoder().encode(
        Archive()..add(ArchiveFile.string('readme.txt', 'not a docx')),
      ),
    );

    try {
      expect(() => replaceDocx(input, output, const {}), throwsFormatException);
      expect(output.existsSync(), isFalse);
    } finally {
      temporaryDirectory.deleteSync(recursive: true);
    }
  });

  test('CLI writes the output and reports replacements', () async {
    final temporaryDirectory = Directory.systemTemp.createTempSync(
      'word-template-replacer-',
    );
    final input = File('${temporaryDirectory.path}\\template.docx');
    final output = File('${temporaryDirectory.path}\\result.docx');
    final archive = Archive()
      ..add(ArchiveFile.string('[Content_Types].xml', '<Types/>'))
      ..add(
        ArchiveFile.string(
          'word/document.xml',
          r'<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Hello ${name}</w:t></w:r></w:p></w:body></w:document>',
        ),
      );
    input.writeAsBytesSync(ZipEncoder().encode(archive));

    try {
      // Run the executable as a user would to cover option parsing and file
      // creation in addition to the library-level replacement tests.
      final result = await Process.run(Platform.resolvedExecutable, [
        'run',
        'bin/word_template_var_replacer.dart',
        input.path,
        output.path,
        '--var',
        'name=From CLI',
        '--verbose',
      ], workingDirectory: Directory.current.path);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Replaced 1 variable occurrence'));
      expect(output.existsSync(), isTrue);
      final document = XmlDocument.parse(
        utf8.decode(
          ZipDecoder()
              .decodeBytes(output.readAsBytesSync())
              .find('word/document.xml')!
              .content,
        ),
      );
      expect(document.rootElement.innerText, 'Hello From CLI');
    } finally {
      temporaryDirectory.deleteSync(recursive: true);
    }
  });
}

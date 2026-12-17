import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

// Namespace checks distinguish WordprocessingML elements from elements that
// happen to use the same local name in another XML vocabulary.
const _wordNamespace =
    'http://schemas.openxmlformats.org/wordprocessingml/2006/main';

// Keep the accepted placeholder names in sync with the CLI's variable-name
// validation so every accepted name can be represented in a document token.
final _variablePattern = RegExp(r'\$\{([A-Za-z_][A-Za-z0-9_]*)\}');

/// Replaces named placeholders in a Word document and writes a new DOCX.
///
/// The function reads [input] as a ZIP archive, edits text in Word XML parts,
/// then writes the complete archive to [output]. The input remains unchanged.
/// Placeholders without a corresponding entry in [variables] are kept as-is.
///
/// Returns the number of placeholder occurrences replaced across all Word XML
/// parts. Throws [FormatException] if the archive has no main document part or
/// if a Word XML part cannot be parsed; file-system errors are allowed to
/// propagate to the caller.
int replaceDocx(File input, File output, Map<String, String> variables) {
  // DOCX is a ZIP package. Decode it in memory so related parts and package
  // metadata can be carried through to the new document.
  final archive = ZipDecoder().decodeBytes(input.readAsBytesSync());
  if (archive.find('word/document.xml') == null) {
    throw const FormatException('Input is not a valid Word document (DOCX).');
  }

  var replacements = 0;
  for (var index = 0; index < archive.length; index++) {
    final file = archive[index];
    // Only Word XML parts can contain document text. Images, relationships,
    // and other package data are preserved without parsing or rewriting.
    if (!file.isFile ||
        !file.name.startsWith('word/') ||
        !file.name.endsWith('.xml')
    // ||
    // !file.name.startsWith('document')
    ) {
      continue;
    }

    // XML parsing decodes entities before matching and re-escapes replacement
    // values when serialized, so values such as "A & B" remain valid XML.
    final document = XmlDocument.parse(utf8.decode(file.content));
    final partReplacements = _replaceInDocument(document, variables);
    replacements += partReplacements;
    if (partReplacements > 0) {
      // Avoid rewriting untouched XML parts. Copy entry metadata because the
      // archive encoder uses the replacement entry when rebuilding the ZIP.
      final updated =
          ArchiveFile.bytes(file.name, utf8.encode(document.toXmlString()))
            ..mode = file.mode
            ..ownerId = file.ownerId
            ..groupId = file.groupId
            ..creationTime = file.creationTime
            ..lastModTime = file.lastModTime
            ..lastModDosTime = file.lastModDosTime
            ..comment = file.comment
            ..compression = file.compression
            ..isFile = file.isFile;
      archive[index] = updated;
    }
  }

  // Encode the whole package rather than extracting files, which keeps the
  // generated output as a self-contained DOCX with its original parts.
  output.writeAsBytesSync(ZipEncoder().encode(archive), flush: true);
  return replacements;
}

/// Walks an XML part and applies replacements within each Word paragraph.
///
/// Paragraphs are the unit of matching because Word may divide one visible
/// string into separate text runs for styling; combining separate paragraphs
/// would incorrectly allow a token to cross a paragraph boundary.
int _replaceInDocument(XmlDocument document, Map<String, String> variables) {
  var replacements = 0;

  void visit(XmlNode node) {
    // Match the Word namespace as well as the local element name, then stop
    // descending: _replaceInParagraph handles all text below this paragraph.
    if (node is XmlElement &&
        node.name.local == 'p' &&
        node.name.namespaceUri == _wordNamespace) {
      replacements += _replaceInParagraph(node, variables);
      return;
    }
    for (final child in node.children) {
      visit(child);
    }
  }

  visit(document);
  return replacements;
}

/// Replaces placeholders in one paragraph while retaining its run structure.
///
/// Word can split `${name}` across several `<w:t>` nodes. The paragraph's text
/// is therefore matched as one string, then each changed slice is written back
/// to the text node that originally contained it. Replacement text takes the
/// formatting of the first run in which the placeholder begins.
int _replaceInParagraph(XmlElement paragraph, Map<String, String> variables) {
  final textNodes = <XmlText>[];
  void collectTextNodes(XmlNode node) {
    // Word stores visible run text in <w:t>. Other elements, such as tabs and
    // breaks, are deliberately not included in the text used for matching.
    if (node is XmlElement &&
        node.name.local == 't' &&
        node.name.namespaceUri == _wordNamespace) {
      textNodes.addAll(node.children.whereType<XmlText>());
      return;
    }
    for (final child in node.children) {
      collectTextNodes(child);
    }
  }

  collectTextNodes(paragraph);
  if (textNodes.isEmpty) return 0;

  // Retain every text node's original range so matches spanning runs can be
  // mapped back onto their source nodes without rebuilding paragraph markup.
  final values = textNodes.map((node) => node.value).toList();
  final paragraphText = values.join();
  final ranges = <({int start, int end})>[];
  var offset = 0;
  for (final value in values) {
    ranges.add((start: offset, end: offset + value.length));
    offset += value.length;
  }

  // Resolve only known variables. Leaving unknown tokens untouched makes
  // partial variable maps useful and allows unresolved fields to be noticed.
  final matches = <({int start, int end, String value})>[];
  for (final match in _variablePattern.allMatches(paragraphText)) {
    final value = variables[match.group(1)];
    if (value != null) {
      matches.add((start: match.start, end: match.end, value: value));
    }
  }
  if (matches.isEmpty) return 0;

  for (var nodeIndex = 0; nodeIndex < textNodes.length; nodeIndex++) {
    final range = ranges[nodeIndex];
    final updated = StringBuffer();
    var cursor = range.start;
    for (final match in matches) {
      // Skip matches outside this text node. For overlapping matches, copy
      // untouched text, place the value in the starting node, and omit the
      // remaining placeholder characters from subsequent nodes.
      if (match.end <= range.start || match.start >= range.end) continue;

      final overlapStart = match.start > range.start
          ? match.start
          : range.start;
      final overlapEnd = match.end < range.end ? match.end : range.end;
      if (overlapStart > cursor) {
        updated.write(paragraphText.substring(cursor, overlapStart));
      }
      if (match.start >= range.start && match.start < range.end) {
        updated.write(match.value);
      }
      cursor = overlapEnd;
    }
    if (cursor < range.end) {
      updated.write(paragraphText.substring(cursor, range.end));
    }

    final value = updated.toString();
    if (value != values[nodeIndex]) {
      final textNode = textNodes[nodeIndex]..value = value;
      // Word otherwise may discard leading/trailing spaces in a text node.
      if (RegExp(r'^\s|\s$').hasMatch(value)) {
        final parent = textNode.parent;
        if (parent is XmlElement) {
          parent.setAttribute('xml:space', 'preserve');
        }
      }
    }
  }
  return matches.length;
}

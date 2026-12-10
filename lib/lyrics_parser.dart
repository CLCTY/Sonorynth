import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';
import 'models.dart';

class LyricsParser {
  static final _lineTag = RegExp(r'\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]');
  static final _wordTag = RegExp(r'<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>');
  static final _creditLine = RegExp(
    r'^\s*(?:[【\[(]\s*)?(?:(?:作\s*[词詞]|作\s*曲|填\s*[词詞]|谱曲|譜曲|[词詞]|曲|[词詞]\s*(?:&|＆|、|/|／)\s*曲|[词詞]曲|编曲|編曲|lyric(?:s|ist)?|composer|songwriter|composition|arrang(?:er|ement))\s*(?:[：:|｜/／]|-{1,2}|—|\s{2,})\s*\S|(?:lyrics?|words|music|written|composed)\s+by\s+\S)',
    caseSensitive: false,
  );
  static final _instrumentalPlaceholder = RegExp(
    r'^\s*(?:纯音乐(?:，|,|　|\s)*(?:请(?:您)?)?欣赏|(?:(?:此|该)歌曲为)?(?:没有填词的)纯音乐(?:(?:，|,|　|\s)*(?:请(?:您)?)?欣赏)?|(?:此|该)歌曲为纯音乐(?:(?:，|,|　|\s)*(?:请(?:您)?)?欣赏)?|instrumental(?:\s+(?:music|track))?)\s*[.!。！]*\s*$',
    caseSensitive: false,
  );
  static final _cjkBaseChar = RegExp(r'[\u4e00-\u9fff\u3400-\u4dbf\u3005\u3006]');
  static final _digitChar = RegExp(r'[0-9０-９]');
  static final _hanChar = RegExp(r'\p{Script=Han}', unicode: true);
  static final _kanaOnly = RegExp(
    r'^[\p{Script=Hiragana}\p{Script=Katakana}\u30fc\s]+$',
    unicode: true,
  );
  static final _trailingPunctOnly = RegExp(r'^[!?,.~!！?？，。~…、:：\s]*$');
  static final _closeParenWithPunct = RegExp(
    r'[）)][!?,.~!！?？，。~…、:：\s]*$',
  );

  static Duration _time(RegExpMatch match) {
    final minutes = int.parse(match.group(1)!);
    final seconds = int.parse(match.group(2)!);
    final fraction = match.group(3) ?? '0';
    final millis = fraction.length == 3
        ? int.parse(fraction)
        : fraction.length == 2
        ? int.parse(fraction) * 10
        : int.parse(fraction) * 100;
    return Duration(minutes: minutes, seconds: seconds, milliseconds: millis);
  }

  static List<LyricLine> parse(
    String source, {
    String? translation,
    String? romaji,
  }) {
    final raw =
        <({Duration start, String text, List<LyricWord> words, bool isBreak})>[];
    for (final input in const LineSplitter().convert(source)) {
      final trimmed = input.trim();
      if (_isJsonMetadataLine(trimmed)) continue;
      final lineMatch = _lineTag.firstMatch(input);
      if (lineMatch == null) continue;
      final start = _time(lineMatch);
      final content = input.substring(lineMatch.end).trim();
      if (content.startsWith('offset:') || _isJsonMetadataLine(content)) {
        continue;
      }
      if (content.isEmpty) {
        raw.add((start: start, text: '', words: const [], isBreak: true));
        continue;
      }
      final matches = _wordTag.allMatches(content).toList();
      final words = <LyricWord>[];
      if (matches.isNotEmpty) {
        for (var i = 0; i < matches.length; i++) {
          final begin = matches[i].end;
          final finish = i + 1 < matches.length
              ? matches[i + 1].start
              : content.length;
          final text = content.substring(begin, finish);
          if (text.isEmpty) continue;
          final wordStart = _time(matches[i]);
          final wordEnd = i + 1 < matches.length
              ? _time(matches[i + 1])
              : wordStart + const Duration(milliseconds: 700);
          words.add(LyricWord(text, wordStart, wordEnd));
        }
      }
      raw.add((
        start: start,
        text: content.replaceAll(_wordTag, ''),
        words: words,
        isBreak: false,
      ));
    }

    raw.sort((a, b) => a.start.compareTo(b.start));
    final translations = _parseTranslationMatcher(translation);
    final merged =
        <({Duration start, String text, List<LyricWord> words, Duration? breakEnd, String? inlineTrans})>[];
    for (final item in raw) {
      if (item.isBreak) {
        if (merged.isNotEmpty &&
            item.start > merged.last.start &&
            merged.last.breakEnd == null) {
          final prev = merged.removeLast();
          merged.add((
            start: prev.start,
            text: prev.text,
            words: prev.words,
            breakEnd: item.start,
            inlineTrans: prev.inlineTrans,
          ));
        }
        continue;
      }
      if (merged.isNotEmpty &&
          merged.last.start == item.start &&
          item.words.isEmpty) {
        final cleaned = _cleanTranslation(item.text);
        if (cleaned != null) {
          final prev = merged.removeLast();
          merged.add((
            start: prev.start,
            text: prev.text,
            words: prev.words,
            breakEnd: prev.breakEnd,
            inlineTrans: cleaned,
          ));
        }
      } else {
        merged.add((
          start: item.start,
          text: item.text,
          words: item.words,
          breakEnd: null,
          inlineTrans: null,
        ));
      }
    }
    final lines = List.generate(merged.length, (index) {
      final item = merged[index];
      final nextStart = index + 1 < merged.length
          ? merged[index + 1].start
          : item.start + const Duration(seconds: 6);
      final end = item.breakEnd != null && item.breakEnd! < nextStart
          ? item.breakEnd!
          : nextStart;
      final split = _extractBackground(text: item.text, words: item.words);
      return LyricLine(
        start: item.start,
        end: end,
        text: split.text,
        translation: item.inlineTrans ?? translations.match(item.start),
        words: split.words,
        backgroundText: split.backgroundText,
        backgroundWords: split.backgroundWords,
      );
    });
    return _applyRomajiFurigana(lines, romaji);
  }

  static bool _isJsonMetadataLine(String trimmed) =>
      trimmed.startsWith('{"t":') || trimmed.startsWith('{"c":');

  static String? _cleanTranslation(String? value) {
    final text = value?.trim();
    if (text == null ||
        text.isEmpty ||
        text == '//' ||
        text.contains('享有本翻译作品的著作权')) {
      return null;
    }
    return text;
  }

  static _TranslationMatcher _parseTranslationMatcher(String? source) {
    if (source == null || source.trim().isEmpty) {
      return const _TranslationMatcher([]);
    }
    final entries = <({Duration start, String text})>[];
    for (final input in const LineSplitter().convert(source)) {
      final trimmed = input.trim();
      if (_isJsonMetadataLine(trimmed)) continue;
      final match = _lineTag.firstMatch(trimmed);
      if (match == null) continue;
      final cleaned = _cleanTranslation(trimmed.substring(match.end));
      if (cleaned == null) continue;
      entries.add((start: _time(match), text: cleaned));
    }
    entries.sort((a, b) => a.start.compareTo(b.start));
    return _TranslationMatcher(entries);
  }

  static List<LyricLine> parseYrc(
    String source, {
    String? translation,
    String? romaji,
  }) {
    // NetEase YRC: [lineStart,lineDuration](wordStart,wordDuration,0)word
    final linePattern = RegExp(r'^\[(\d+),(\d+)\](.*)$');
    final wordTagPattern = RegExp(r'\((\d+),(\d+),\d+\)');
    final result = <LyricLine>[];
    final translations = _parseTranslationMatcher(translation);
    for (final input in const LineSplitter().convert(source)) {
      final trimmed = input.trim();
      if (trimmed.isEmpty || _isJsonMetadataLine(trimmed)) continue;
      final line = linePattern.firstMatch(trimmed);
      if (line == null) continue;
      final start = Duration(milliseconds: int.parse(line.group(1)!));
      final end = start + Duration(milliseconds: int.parse(line.group(2)!));
      final body = line.group(3)!;
      if (_isJsonMetadataLine(body.trim())) continue;
      final tagMatches = wordTagPattern.allMatches(body).toList();
      final words = <LyricWord>[];
      for (var i = 0; i < tagMatches.length; i++) {
        final match = tagMatches[i];
        final textEnd = i + 1 < tagMatches.length
            ? tagMatches[i + 1].start
            : body.length;
        final text = body.substring(match.end, textEnd);
        if (text.isEmpty) continue;
        final wordStart = Duration(milliseconds: int.parse(match.group(1)!));
        words.add(
          LyricWord(
            text,
            wordStart,
            wordStart + Duration(milliseconds: int.parse(match.group(2)!)),
          ),
        );
      }
      if (words.isEmpty) continue;
      final rawText = words.map((e) => e.text).join();
      if (rawText.trim().isEmpty) continue;
      final split = _extractBackground(text: rawText, words: words);
      result.add(
        LyricLine(
          start: start,
          end: end,
          text: split.text,
          words: split.words,
          translation: translations.match(start),
          backgroundText: split.backgroundText,
          backgroundWords: split.backgroundWords,
        ),
      );
    }
    result.sort((a, b) => a.start.compareTo(b.start));
    return _applyRomajiFurigana(result, romaji);
  }

  /// QQ QRC uses absolute millisecond word timestamps after each word.
  static List<LyricLine> parseQrc(String source, {String? translation}) {
    String decodeEntities(String input) => input
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return code == null ? '' : String.fromCharCode(code);
        })
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          return code == null ? '' : String.fromCharCode(code);
        })
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');

    String content(String value) {
      if (!value.contains('<Lyric_1')) return value;
      try {
        final document = XmlDocument.parse(value);
        for (final lyric in document.findAllElements('Lyric_1')) {
          final text = lyric.getAttribute('LyricContent');
          if (text != null && text.isNotEmpty) return text;
        }
      } catch (_) {
        // Fall through to tolerant QRC extraction for unescaped XML attributes.
      }
      final cdata = RegExp(r'<!\[CDATA\[([\s\S]*?)\]\]>').firstMatch(value);
      if (cdata != null) return cdata.group(1)!;
      final attr = RegExp(
        r'LyricContent="([\s\S]*?)"(?=\s*(?:\/?>|\w+=))',
      ).firstMatch(value);
      if (attr != null) return decodeEntities(attr.group(1)!);
      return '';
    }

    final linePattern = RegExp(r'^\[(\d+),(\d+)\](.*)$');
    final wordPattern = RegExp(r'(.*?)\((\d+),(\d+)\)');
    final translations = _parseTranslationMatcher(
      translation == null ? null : content(translation),
    );

    final kanaTags = <String>[];
    final result = <LyricLine>[];
    for (final input in const LineSplitter().convert(content(source))) {
      final trimmed = input.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.toLowerCase().startsWith('[kana:') && trimmed.endsWith(']')) {
        kanaTags.add(trimmed);
        continue;
      }
      final match = linePattern.firstMatch(trimmed);
      if (match == null) continue;
      final startMs = int.parse(match.group(1)!);
      final durationMs = int.parse(match.group(2)!);
      final body = match.group(3)!;
      final words = <LyricWord>[];
      var lastEnd = 0;
      for (final word in wordPattern.allMatches(body)) {
        final text = word.group(1)!;
        final wordStart = int.parse(word.group(2)!);
        final wordDuration = int.parse(word.group(3)!);
        final wordEnd = wordStart + wordDuration;
        if (text.isNotEmpty) {
          words.add(
            LyricWord(
              text,
              Duration(milliseconds: wordStart),
              Duration(milliseconds: wordEnd),
            ),
          );
        }
        lastEnd = word.end;
      }
      final trailing = body.substring(lastEnd);
      if (words.isNotEmpty && trailing.isNotEmpty) {
        final last = words.removeLast();
        words.add(last.copyWith(text: last.text + trailing));
      }
      final rawText = words.isEmpty
          ? body.trim()
          : words.map((w) => w.text).join();
      if (rawText.trim().isEmpty) continue;
      final split = _extractBackground(text: rawText, words: words);
      final start = Duration(milliseconds: startMs);
      result.add(
        LyricLine(
          start: start,
          end: Duration(milliseconds: startMs + durationMs),
          text: split.text,
          words: split.words,
          translation: translations.match(start, maxGapMs: 120),
          backgroundText: split.backgroundText,
          backgroundWords: split.backgroundWords,
        ),
      );
    }
    if (kanaTags.isNotEmpty) {
      _applyKanaToLines(result, kanaTags);
    }
    result.sort((a, b) => a.start.compareTo(b.start));
    return result;
  }

  static List<LyricLine> parseTtml(String source) {
    final document = XmlDocument.parse(source);
    final lines = <LyricLine>[];
    final appleTranslations = _appleAuxiliaryText(document, 'translations');
    final paragraphs = document.descendants
        .whereType<XmlElement>()
        .where((element) => element.name.local == 'p')
        .toList();
    final agentSides = <String, bool>{};
    for (final paragraph in paragraphs) {
      final start = _ttmlTime(_xmlAttribute(paragraph, 'begin'));
      final end = _ttmlTime(_xmlAttribute(paragraph, 'end'));
      if (start == null || end == null || end <= start) continue;
      final words = <LyricWord>[];
      final backgroundWords = <LyricWord>[];
      String? backgroundText;
      String? backgroundTranslation;
      String? translation;
      final translations = paragraph.descendants.whereType<XmlElement>().where(
        (element) => _role(element) == 'x-translation',
      );
      if (translations.isNotEmpty) {
        translation = translations.first.innerText.trim();
      }
      final backgrounds = paragraph.descendants.whereType<XmlElement>().where(
        (element) => _role(element) == 'x-bg',
      );
      for (final background in backgrounds) {
        // Only parse the outermost background container. Nested x-bg nodes are
        // part of the same harmony track and would otherwise be duplicated.
        if (_hasAncestorRole(background, 'x-bg', stopAt: paragraph)) continue;
        final rawBgText = _visibleText(
          background,
          ignoredRoles: const {'x-translation', 'x-roman'},
        ).trim();
        var segmentWords = _timedLeafWords(
          background,
          ignoredRoles: const {'x-translation', 'x-roman'},
          includeRoot: false,
        );
        if (segmentWords.isEmpty) {
          final bgStart = _ttmlTime(_xmlAttribute(background, 'begin'));
          final bgEnd = _ttmlTime(_xmlAttribute(background, 'end'));
          if (rawBgText.isNotEmpty &&
              bgStart != null &&
              bgEnd != null &&
              bgEnd > bgStart) {
            segmentWords = [LyricWord(rawBgText, bgStart, bgEnd)];
          }
        } else {
          segmentWords = _restoreTtmlSpacing(segmentWords, rawBgText);
        }
        backgroundWords.addAll(_stripOuterParenthesesWords(segmentWords));
        final cleanedBgText = _stripOuterParenthesesText(rawBgText);
        if (cleanedBgText.isNotEmpty) {
          backgroundText = backgroundText == null || backgroundText.isEmpty
              ? cleanedBgText
              : '$backgroundText $cleanedBgText';
        }
        final bgTranslations = background.descendants
            .whereType<XmlElement>()
            .where((element) => _role(element) == 'x-translation');
        if (bgTranslations.isNotEmpty) {
          final cleanedTrans = _stripOuterParenthesesText(
            bgTranslations.first.innerText.trim(),
          );
          if (cleanedTrans.isNotEmpty) {
            backgroundTranslation = cleanedTrans;
          }
        }
      }
      if (backgroundWords.isNotEmpty) {
        final joined = backgroundWords.map((word) => word.text).join().trim();
        if (joined.isNotEmpty) {
          backgroundText = joined;
        }
      }
      if (backgroundText != null && backgroundText.isEmpty) {
        backgroundText = null;
      }
      var effectiveEnd = end;
      for (final word in backgroundWords) {
        if (word.end > effectiveEnd) effectiveEnd = word.end;
      }
      words.addAll(
        _timedLeafWords(
          paragraph,
          ignoredRoles: const {'x-translation', 'x-roman', 'x-bg'},
          includeRoot: false,
        ),
      );
      for (final word in words) {
        if (word.end > effectiveEnd) effectiveEnd = word.end;
      }
      final lineText = _visibleText(
        paragraph,
        ignoredRoles: const {'x-translation', 'x-roman', 'x-bg'},
      ).trim();
      if (lineText.isEmpty) continue;
      final displayWords = _restoreTtmlSpacing(words, lineText);
      final lineKey = _xmlAttribute(paragraph, 'key');
      translation ??= lineKey == null ? null : appleTranslations[lineKey];
      final agent = _normalizeAgent(_xmlAttribute(paragraph, 'agent'));
      if (agent != null && agent.isNotEmpty) {
        agentSides.putIfAbsent(agent, () => agentSides.length.isOdd);
      }
      lines.add(
        LyricLine(
          start: start,
          end: effectiveEnd,
          text: lineText,
          words: displayWords,
          translation: translation,
          agent: agent,
          alignRight: agent == null ? false : agentSides[agent] ?? false,
          backgroundText: backgroundText,
          backgroundWords: backgroundWords,
          backgroundTranslation: backgroundTranslation,
        ),
      );
    }
    lines.sort((a, b) => a.start.compareTo(b.start));
    return lines;
  }

  /// Removes only standalone credit metadata with an explicit label and
  /// separator. Natural lyric sentences containing words such as “作词” or
  /// “作曲” are retained. Timings and word data of every retained line remain
  /// untouched.
  static List<LyricLine> withoutCredits(List<LyricLine> source) {
    final result = <LyricLine>[];
    for (final line in source) {
      final translation = line.translation;
      final backgroundText = line.backgroundText;
      if (line.text.isNotEmpty &&
          (_creditLine.hasMatch(line.text) ||
              _instrumentalPlaceholder.hasMatch(line.text))) {
        continue;
      }
      final cleanTranslation =
          translation != null && _creditLine.hasMatch(translation)
          ? null
          : translation;
      final cleanBackground =
          backgroundText != null &&
              (_creditLine.hasMatch(backgroundText) ||
                  _instrumentalPlaceholder.hasMatch(backgroundText))
          ? null
          : backgroundText;
      if (line.text.isEmpty && cleanBackground == null) {
        continue;
      }
      if (cleanTranslation == translation &&
          cleanBackground == backgroundText) {
        result.add(line);
        continue;
      }
      result.add(
        LyricLine(
          start: line.start,
          end: line.end,
          text: line.text,
          translation: cleanTranslation,
          words: line.words,
          ruby: line.ruby,
          isInterlude: line.isInterlude,
          agent: line.agent,
          alignRight: line.alignRight,
          backgroundText: cleanBackground,
          backgroundWords: cleanBackground == null
              ? const []
              : line.backgroundWords,
          backgroundRuby: cleanBackground == null
              ? const []
              : line.backgroundRuby,
          backgroundTranslation: cleanBackground == null
              ? null
              : line.backgroundTranslation,
        ),
      );
    }
    return result;
  }

  static bool containsInstrumentalPlaceholder(Iterable<LyricLine> source) =>
      source.any(
        (line) =>
            _instrumentalPlaceholder.hasMatch(line.text) ||
            (line.backgroundText != null &&
                _instrumentalPlaceholder.hasMatch(line.backgroundText!)),
      );

  /// Adds a timeline item for a genuine instrumental break. Explicit word
  /// timings are preferred; plain LRC lines use a conservative reading-time
  /// estimate because their nominal end is usually the next line's start.
  static List<LyricLine> withInterludes(
    List<LyricLine> source, {
    Duration minimumGap = const Duration(seconds: 5),
  }) {
    if (source.isEmpty) return source;
    final lines = [...source]..sort((a, b) => a.start.compareTo(b.start));
    final result = <LyricLine>[];

    void addBreak(Duration start, Duration end) {
      if (end - start < minimumGap) return;
      result.add(
        LyricLine(start: start, end: end, text: '', isInterlude: true),
      );
    }

    addBreak(Duration.zero, lines.first.start);
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      result.add(line);
      if (index + 1 >= lines.length) continue;
      final next = lines[index + 1];
      var vocalEnd = line.effectiveEnd;
      if (line.words.isEmpty &&
          line.backgroundWords.isEmpty &&
          line.end >= next.start) {
        final estimatedMs = (1800 + line.text.runes.length * 115).clamp(
          2400,
          4400,
        );
        vocalEnd = line.start + Duration(milliseconds: estimatedMs);
      }
      if (vocalEnd > next.start) vocalEnd = next.start;
      addBreak(vocalEnd, next.start);
    }
    return result;
  }

  static String? _xmlAttribute(XmlElement element, String name) {
    for (final attribute in element.attributes) {
      if (attribute.name.local == name) return attribute.value;
    }
    return null;
  }

  static String? _role(XmlElement element) {
    final value = _xmlAttribute(element, 'role')?.trim().toLowerCase();
    return value == null || value.isEmpty ? null : value;
  }

  static bool _hasAncestorRole(
    XmlElement element,
    String role, {
    required XmlElement stopAt,
  }) {
    XmlNode? current = element.parent;
    while (current is XmlElement && current != stopAt) {
      if (_role(current) == role) return true;
      current = current.parent;
    }
    return false;
  }

  static String? _rubyRole(XmlElement element) {
    final value = _xmlAttribute(element, 'ruby')?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  static String _visibleText(
    XmlElement root, {
    required Set<String> ignoredRoles,
  }) {
    final output = StringBuffer();
    void visit(XmlNode node) {
      if (node is XmlText) {
        if (!node.value.contains('\n') && !node.value.contains('\r')) {
          output.write(node.value);
        }
        return;
      }
      if (node is! XmlElement || ignoredRoles.contains(_role(node))) return;
      final rubyKind = _rubyRole(node);
      if (rubyKind == 'textContainer' || rubyKind == 'text') return;
      for (final child in node.children) {
        visit(child);
      }
    }

    for (final child in root.children) {
      visit(child);
    }
    return output.toString();
  }

  static List<LyricWord> _parseTtmlRubyContainer(
    XmlElement container, {
    required Set<String> ignoredRoles,
  }) {
    XmlElement? baseElement;
    final rawRubyItems = <({String text, Duration? start, Duration? end})>[];
    for (final child in container.descendants.whereType<XmlElement>()) {
      if (ignoredRoles.contains(_role(child))) continue;
      final rubyKind = _rubyRole(child);
      if (rubyKind == 'base' && baseElement == null) {
        baseElement = child;
      } else if (rubyKind == 'text') {
        final text = child.innerText.replaceAll(RegExp(r'[\r\n]+'), '').trim();
        if (text.isNotEmpty) {
          rawRubyItems.add((
            text: text,
            start: _ttmlTime(_xmlAttribute(child, 'begin')),
            end: _ttmlTime(_xmlAttribute(child, 'end')),
          ));
        }
      }
    }
    final baseText = baseElement != null
        ? _visibleText(baseElement, ignoredRoles: ignoredRoles)
        : _visibleText(container, ignoredRoles: ignoredRoles);
    if (baseText.isEmpty) return const [];

    var start =
        _ttmlTime(_xmlAttribute(container, 'begin')) ??
        (baseElement == null
            ? null
            : _ttmlTime(_xmlAttribute(baseElement, 'begin')));
    var end =
        _ttmlTime(_xmlAttribute(container, 'end')) ??
        (baseElement == null
            ? null
            : _ttmlTime(_xmlAttribute(baseElement, 'end')));

    Duration? minRubyStart;
    Duration? maxRubyEnd;
    for (final item in rawRubyItems) {
      if (item.start != null &&
          (minRubyStart == null || item.start! < minRubyStart)) {
        minRubyStart = item.start;
      }
      if (item.end != null &&
          (maxRubyEnd == null || item.end! > maxRubyEnd)) {
        maxRubyEnd = item.end;
      }
    }
    if (start == null || end == null || end <= start) {
      start = minRubyStart;
      end = maxRubyEnd;
    }
    if (start == null || end == null || end <= start) {
      return const [];
    }

    final rubySpans = <LyricRubySpan>[];
    if (rawRubyItems.isNotEmpty) {
      if (rawRubyItems.length == baseText.length &&
          baseText.runes.length == baseText.length) {
        for (var i = 0; i < rawRubyItems.length; i++) {
          final item = rawRubyItems[i];
          rubySpans.add(
            LyricRubySpan(
              text: item.text,
              startIndex: i,
              endIndex: i + 1,
              start: item.start,
              end: item.end,
            ),
          );
        }
      } else {
        rubySpans.add(
          LyricRubySpan(
            text: rawRubyItems.map((item) => item.text).join(),
            startIndex: 0,
            endIndex: baseText.length,
            start: minRubyStart ?? start,
            end: maxRubyEnd ?? end,
          ),
        );
      }
    }

    return [LyricWord(baseText, start, end, ruby: rubySpans)];
  }

  static List<LyricWord> _timedLeafWords(
    XmlElement root, {
    required Set<String> ignoredRoles,
    required bool includeRoot,
  }) {
    List<LyricWord> visit(XmlElement element, bool mayUseElement) {
      if (ignoredRoles.contains(_role(element))) return const [];
      if (mayUseElement &&
          element.name.local == 'span' &&
          _rubyRole(element) == 'container') {
        return _parseTtmlRubyContainer(element, ignoredRoles: ignoredRoles);
      }
      final rubyKind = _rubyRole(element);
      if (rubyKind == 'textContainer' || rubyKind == 'text') {
        return const [];
      }
      final childWords = <LyricWord>[];
      for (final child in element.childElements) {
        childWords.addAll(visit(child, true));
      }
      // Prefer the deepest timed spans. This preserves syllable timings when
      // legacy AMLL files wrap a whole phrase in another span.
      if (childWords.isNotEmpty) return childWords;
      if (!mayUseElement || element.name.local != 'span') return const [];
      final start = _ttmlTime(_xmlAttribute(element, 'begin'));
      final end = _ttmlTime(_xmlAttribute(element, 'end'));
      final content = _visibleText(element, ignoredRoles: ignoredRoles);
      if (content.isEmpty || start == null || end == null || end <= start) {
        return const [];
      }
      return [LyricWord(content, start, end)];
    }

    return visit(root, includeRoot);
  }

  /// Timed TTML spans are often emitted as separate XML elements while the
  /// separating space lives in a plain text node between them. The timed-word
  /// traversal intentionally ignores those untimed nodes, so restore only the
  /// separators that are present in the complete visible line. This avoids
  /// turning English into `Helloworld` without inserting spaces into CJK text
  /// or into a word that was deliberately split into timed syllables.
  static List<LyricWord> _restoreTtmlSpacing(
    List<LyricWord> words,
    String lineText,
  ) {
    if (words.length < 2 || !RegExp(r'\s').hasMatch(lineText)) return words;
    var cursor = 0;
    final restored = <LyricWord>[];
    for (var index = 0; index < words.length; index++) {
      final word = words[index];
      var text = word.text;
      final needle = text.trim();
      if (needle.isEmpty) {
        restored.add(word);
        continue;
      }
      final found = lineText.indexOf(needle, cursor);
      if (found < 0) {
        restored.add(word);
        continue;
      }
      cursor = found + needle.length;
      if (index + 1 < words.length &&
          !RegExp(r'\s$').hasMatch(text) &&
          !RegExp(r'^\s').hasMatch(words[index + 1].text)) {
        final nextNeedle = words[index + 1].text.trim();
        final nextAt = nextNeedle.isEmpty
            ? -1
            : lineText.indexOf(nextNeedle, cursor);
        if (nextAt >= cursor &&
            RegExp(r'\s').hasMatch(lineText.substring(cursor, nextAt))) {
          text = '$text ';
        }
      }
      restored.add(word.copyWith(text: text));
    }
    return restored;
  }

  static final RegExp _leadingOpenParen = RegExp(r'^[\s(（]+');
  static final RegExp _trailingCloseParen = RegExp(r'[\s)）]+$');

  static String _stripOuterParenthesesText(String text) => text
      .replaceFirst(_leadingOpenParen, '')
      .replaceFirst(_trailingCloseParen, '')
      .trim();

  static LyricWord _sliceWord(LyricWord word, int startOffset, [int? endOffset]) {
    final safeStart = startOffset.clamp(0, word.text.length);
    final safeEnd = (endOffset ?? word.text.length).clamp(safeStart, word.text.length);
    final slicedText = word.text.substring(safeStart, safeEnd);
    if (word.ruby.isEmpty) return word.copyWith(text: slicedText);
    final nextRuby = <LyricRubySpan>[];
    for (final span in word.ruby) {
      final spanEnd = span.endIndex ?? word.text.length;
      final shiftedStart = (span.startIndex - safeStart).clamp(0, slicedText.length);
      final shiftedEnd = (spanEnd - safeStart).clamp(shiftedStart, slicedText.length);
      if (shiftedEnd > shiftedStart || span.startIndex >= safeStart && shiftedEnd == slicedText.length && slicedText.isNotEmpty) {
        nextRuby.add(
          span.copyWith(startIndex: shiftedStart, endIndex: shiftedEnd),
        );
      }
    }
    return word.copyWith(text: slicedText, ruby: nextRuby);
  }

  static List<LyricWord> _stripOuterParenthesesWords(List<LyricWord> source) {
    if (source.isEmpty) return source;
    final words = [...source];
    while (words.isNotEmpty) {
      final first = words.first;
      final stripped = first.text.replaceFirst(_leadingOpenParen, '');
      if (stripped == first.text) break;
      if (stripped.isEmpty) {
        words.removeAt(0);
      } else {
        words[0] = _sliceWord(first, first.text.length - stripped.length);
        break;
      }
    }
    while (words.isNotEmpty) {
      final last = words.last;
      final stripped = last.text.replaceFirst(_trailingCloseParen, '');
      if (stripped == last.text) break;
      if (stripped.isEmpty) {
        words.removeLast();
      } else {
        words[words.length - 1] = _sliceWord(last, 0, stripped.length);
        break;
      }
    }
    return words;
  }

  static String _stripBackgroundOuterText(String text) => text
      .replaceFirst(_openParenPrefix, '')
      .replaceFirst(_closeParenWithPunct, '')
      .trim();

  static bool _isFullyEnclosedByParens(String text) {
    final trimmed = text.trim();
    if (!trimmed.startsWith('(') && !trimmed.startsWith('（')) return false;
    var depth = 0;
    var firstCloseAtEnd = -1;
    for (var charIndex = 0; charIndex < trimmed.length; charIndex++) {
      final char = trimmed[charIndex];
      if (char == '(' || char == '（') {
        depth++;
      } else if (char == ')' || char == '）') {
        depth--;
        if (depth < 0) return false;
        if (depth == 0) {
          final remaining = trimmed.substring(charIndex + 1);
          if (_trailingPunctOnly.hasMatch(remaining)) {
            firstCloseAtEnd = charIndex;
            break;
          }
          return false;
        }
      }
    }
    return depth == 0 && firstCloseAtEnd != -1;
  }

  static List<LyricWord> _stripBackgroundFromWords(List<LyricWord> source) {
    if (source.isEmpty) return const [];
    final words = [...source];
    for (var i = 0; i < words.length; i++) {
      final match = _openParenPrefix.firstMatch(words[i].text);
      if (match != null) {
        final stripped = _sliceWord(words[i], match.end);
        words[i] = stripped;
        break;
      }
    }
    for (var i = words.length - 1; i >= 0; i--) {
      final match = _closeParenWithPunct.firstMatch(words[i].text);
      if (match != null) {
        words[i] = _sliceWord(words[i], 0, match.start);
        break;
      }
    }
    return words.where((word) => word.text.isNotEmpty).toList();
  }

  static bool _isFuriganaParen(String mainPart, String bgContent) {
    final runes = mainPart.runes;
    if (runes.isEmpty) return false;
    final lastChar = String.fromCharCode(runes.last);
    return _hanChar.hasMatch(lastChar) && _kanaOnly.hasMatch(bgContent);
  }

  static ({
    String text,
    List<LyricWord> words,
    String? backgroundText,
    List<LyricWord> backgroundWords,
  })
  _extractBackground({required String text, required List<LyricWord> words}) {
    final fullText = words.isEmpty
        ? text
        : words.map((word) => word.text).join();
    if (_isFullyEnclosedByParens(fullText)) {
      final cleanedBgText = _stripBackgroundOuterText(fullText);
      if (cleanedBgText.isNotEmpty) {
        if (words.isEmpty) {
          return (
            text: '',
            words: const [],
            backgroundText: cleanedBgText,
            backgroundWords: const [],
          );
        }
        final cleanedWords = _stripBackgroundFromWords(words);
        if (cleanedWords.isNotEmpty) {
          return (
            text: '',
            words: const [],
            backgroundText: cleanedWords.map((word) => word.text).join(),
            backgroundWords: cleanedWords,
          );
        }
      }
    }

    if (words.isEmpty) {
      final trimmed = text.trimRight();
      final closeMatch = _closeParenWithPunct.firstMatch(trimmed);
      if (closeMatch == null) {
        return (
          text: text,
          words: const [],
          backgroundText: null,
          backgroundWords: const [],
        );
      }
      var depth = 0;
      var openIdx = -1;
      for (var i = closeMatch.start; i >= 0; i--) {
        final char = trimmed[i];
        if (char == ')' || char == '）') {
          depth++;
        } else if (char == '(' || char == '（') {
          depth--;
          if (depth == 0) {
            openIdx = i;
            break;
          }
        }
      }
      if (openIdx <= 0) {
        return (
          text: text,
          words: const [],
          backgroundText: null,
          backgroundWords: const [],
        );
      }
      final mainPart = trimmed.substring(0, openIdx).trimRight();
      final bgContent = _stripBackgroundOuterText(trimmed.substring(openIdx));
      if (mainPart.isEmpty ||
          bgContent.isEmpty ||
          _isFuriganaParen(mainPart, bgContent)) {
        return (
          text: text,
          words: const [],
          backgroundText: null,
          backgroundWords: const [],
        );
      }
      return (
        text: mainPart,
        words: const [],
        backgroundText: bgContent,
        backgroundWords: const [],
      );
    }

    if (!_closeParenWithPunct.hasMatch(words.last.text)) {
      return (
        text: text,
        words: words,
        backgroundText: null,
        backgroundWords: const [],
      );
    }
    var depth = 0;
    var openIndex = -1;
    var openCharIndex = -1;
    for (var wIndex = words.length - 1; wIndex >= 0; wIndex--) {
      final wordText = words[wIndex].text;
      for (var cIndex = wordText.length - 1; cIndex >= 0; cIndex--) {
        final char = wordText[cIndex];
        if (char == ')' || char == '）') {
          depth++;
        } else if (char == '(' || char == '（') {
          depth--;
          if (depth == 0) {
            openIndex = wIndex;
            openCharIndex = cIndex;
            break;
          }
        }
      }
      if (depth == 0 && openIndex != -1) break;
    }
    if (openIndex < 0) {
      return (
        text: text,
        words: words,
        backgroundText: null,
        backgroundWords: const [],
      );
    }
    final boundaryWord = words[openIndex];
    final prefix = boundaryWord.text.substring(0, openCharIndex);
    final suffix = boundaryWord.text.substring(openCharIndex);
    final mainText =
        (words.sublist(0, openIndex).map((w) => w.text).join() + prefix)
            .trimRight();
    final bgRaw = suffix + words.sublist(openIndex + 1).map((w) => w.text).join();
    final bgText = _stripBackgroundOuterText(bgRaw);
    if (mainText.isEmpty ||
        bgText.isEmpty ||
        _isFuriganaParen(mainText, bgText)) {
      return (
        text: text,
        words: words,
        backgroundText: null,
        backgroundWords: const [],
      );
    }
    final rawBgWords = <LyricWord>[
      _sliceWord(boundaryWord, openCharIndex),
      ...words.sublist(openIndex + 1),
    ];
    if (prefix.trim().isNotEmpty &&
        suffix.length > 1 &&
        suffix.substring(1).trim().isEmpty) {
      rawBgWords[0] = rawBgWords[0].copyWith(start: boundaryWord.end);
    }
    final cleanedBgWords = _stripBackgroundFromWords(rawBgWords);
    if (cleanedBgWords.isEmpty) {
      return (
        text: text,
        words: words,
        backgroundText: null,
        backgroundWords: const [],
      );
    }
    final mainWords = words
        .sublist(0, openIndex)
        .where((word) => word.text.isNotEmpty)
        .toList();
    if (prefix.trim().isNotEmpty) {
      final trimmedPrefixLen = prefix.trimRight().length;
      mainWords.add(_sliceWord(boundaryWord, 0, trimmedPrefixLen));
    }
    while (mainWords.isNotEmpty && mainWords.last.text.trimRight().isEmpty) {
      mainWords.removeLast();
    }
    if (mainWords.isNotEmpty) {
      final lastMain = mainWords.last;
      final trimmedLen = lastMain.text.trimRight().length;
      if (trimmedLen < lastMain.text.length) {
        mainWords[mainWords.length - 1] = _sliceWord(lastMain, 0, trimmedLen);
      }
    }
    if (mainWords.isEmpty) {
      return (
        text: text,
        words: words,
        backgroundText: null,
        backgroundWords: const [],
      );
    }
    return (
      text: mainWords.map((word) => word.text).join(),
      words: mainWords,
      backgroundText: cleanedBgWords.map((word) => word.text).join(),
      backgroundWords: cleanedBgWords,
    );
  }

  static final RegExp _openParenPrefix = RegExp(r'^\s*[（(]+');

  static List<({int kanjiCount, String kanaText, Duration? start, Duration? end})>
  _parseKanaUnits(String rawTag) {
    var content = rawTag.trim();
    if (content.toLowerCase().startsWith('[kana:')) {
      content = content.substring(6);
    }
    if (content.endsWith(']')) {
      content = content.substring(0, content.length - 1);
    }
    final units =
        <({int kanjiCount, String kanaText, Duration? start, Duration? end})>[];
    var i = 0;
    while (i < content.length) {
      final code = content.codeUnitAt(i);
      if (code >= 0x31 && code <= 0x39) {
        final kanjiCount = code - 0x30;
        i++;
        final kana = StringBuffer();
        Duration? minStart;
        Duration? maxEnd;
        while (i < content.length) {
          final nextCode = content.codeUnitAt(i);
          if (nextCode >= 0x31 && nextCode <= 0x39) break;
          final nextChar = content[i];
          if (nextChar == '(') {
            final closeParen = content.indexOf(')', i);
            if (closeParen != -1) {
              final timeSlice = content.substring(i + 1, closeParen);
              final comma = timeSlice.indexOf(',');
              if (comma != -1) {
                final startMs = int.tryParse(timeSlice.substring(0, comma));
                final durationMs = int.tryParse(timeSlice.substring(comma + 1));
                if (startMs != null && durationMs != null) {
                  final s = Duration(milliseconds: startMs);
                  final e = Duration(milliseconds: startMs + durationMs);
                  if (minStart == null || s < minStart) minStart = s;
                  if (maxEnd == null || e > maxEnd) maxEnd = e;
                }
              }
              i = closeParen + 1;
              continue;
            }
          }
          kana.write(nextChar);
          i++;
        }
        units.add((
          kanjiCount: kanjiCount,
          kanaText: kana.toString(),
          start: minStart,
          end: maxEnd,
        ));
      } else {
        i++;
      }
    }
    return units;
  }

  static void _applyKanaToLines(List<LyricLine> lines, List<String> kanaTags) {
    final units = kanaTags.expand(_parseKanaUnits).toList();
    if (units.isEmpty || lines.isEmpty) return;

    final mainWordLists = lines.map((line) => [...line.words]).toList();
    final bgWordLists = lines.map((line) => [...line.backgroundWords]).toList();
    final dirtyLines = List<bool>.filled(lines.length, false);

    final slots =
        <({int lineIndex, bool isBg, int wordIndex, int charIndex, int charLength})>[];

    void scanWords(int lineIndex, bool isBg, List<LyricWord> wordList) {
      for (var wordIndex = 0; wordIndex < wordList.length; wordIndex++) {
        final text = wordList[wordIndex].text;
        var charIndex = 0;
        while (charIndex < text.length) {
          final ch = text[charIndex];
          if (_cjkBaseChar.hasMatch(ch)) {
            slots.add((
              lineIndex: lineIndex,
              isBg: isBg,
              wordIndex: wordIndex,
              charIndex: charIndex,
              charLength: 1,
            ));
            charIndex++;
            continue;
          }
          if (_digitChar.hasMatch(ch)) {
            final start = charIndex;
            while (charIndex < text.length && _digitChar.hasMatch(text[charIndex])) {
              charIndex++;
            }
            slots.add((
              lineIndex: lineIndex,
              isBg: isBg,
              wordIndex: wordIndex,
              charIndex: start,
              charLength: charIndex - start,
            ));
            continue;
          }
          charIndex++;
        }
      }
    }

    for (var lineIndex = 0; lineIndex < lines.length; lineIndex++) {
      scanWords(lineIndex, false, mainWordLists[lineIndex]);
      scanWords(lineIndex, true, bgWordLists[lineIndex]);
    }
    if (slots.isEmpty) return;

    var pointer = 0;
    for (final unit in units) {
      if (pointer >= slots.length) break;
      final matchCount = math.min(unit.kanjiCount, slots.length - pointer);
      final targetLocs = slots.sublist(pointer, pointer + matchCount);
      pointer += matchCount;
      if (unit.kanaText.isEmpty || targetLocs.isEmpty) continue;

      final first = targetLocs.first;
      final last = targetLocs.last;
      final list = first.isBg
          ? bgWordLists[first.lineIndex]
          : mainWordLists[first.lineIndex];
      final targetWord = list[first.wordIndex];

      Duration? rubyStart = unit.start;
      Duration? rubyEnd = unit.end;
      if (rubyStart == null || rubyEnd == null) {
        if (targetLocs.length == 1 &&
            targetWord.text.length > 1 &&
            targetWord.end > targetWord.start) {
          final totalMs =
              targetWord.end.inMilliseconds - targetWord.start.inMilliseconds;
          final perChar = totalMs / targetWord.text.length;
          rubyStart = Duration(
            milliseconds:
                targetWord.start.inMilliseconds +
                (first.charIndex * perChar).round(),
          );
          rubyEnd = Duration(
            milliseconds:
                targetWord.start.inMilliseconds +
                ((first.charIndex + first.charLength) * perChar).round(),
          );
        } else {
          final lastWordList = last.isBg
              ? bgWordLists[last.lineIndex]
              : mainWordLists[last.lineIndex];
          final lastWord = lastWordList[last.wordIndex];
          rubyStart = targetWord.start;
          rubyEnd = lastWord.end >= targetWord.start
              ? lastWord.end
              : targetWord.start;
        }
      }

      final sameContainer = targetLocs.every(
        (loc) => loc.lineIndex == first.lineIndex && loc.isBg == first.isBg,
      );
      if (sameContainer && first.wordIndex == last.wordIndex) {
        final endChar = last.charIndex + last.charLength;
        list[first.wordIndex] = targetWord.copyWith(
          ruby: [
            ...targetWord.ruby,
            LyricRubySpan(
              text: unit.kanaText,
              startIndex: first.charIndex,
              endIndex: endChar,
              wordSpan: 1,
              start: rubyStart,
              end: rubyEnd,
            ),
          ],
        );
        dirtyLines[first.lineIndex] = true;
      } else if (sameContainer &&
          last.wordIndex > first.wordIndex &&
          first.charIndex == 0 &&
          last.charIndex + last.charLength ==
              list[last.wordIndex].text.length) {
        list[first.wordIndex] = targetWord.copyWith(
          ruby: [
            ...targetWord.ruby,
            LyricRubySpan(
              text: unit.kanaText,
              startIndex: 0,
              endIndex: targetWord.text.length,
              wordSpan: last.wordIndex - first.wordIndex + 1,
              start: rubyStart,
              end: rubyEnd,
            ),
          ],
        );
        dirtyLines[first.lineIndex] = true;
      } else {
        list[first.wordIndex] = targetWord.copyWith(
          ruby: [
            ...targetWord.ruby,
            LyricRubySpan(
              text: unit.kanaText,
              startIndex: first.charIndex,
              endIndex: sameContainer && first.wordIndex == last.wordIndex
                  ? last.charIndex + last.charLength
                  : first.charIndex + first.charLength,
              wordSpan: 1,
              start: rubyStart,
              end: rubyEnd,
            ),
          ],
        );
        dirtyLines[first.lineIndex] = true;
      }
    }

    for (var i = 0; i < lines.length; i++) {
      if (!dirtyLines[i]) continue;
      final line = lines[i];
      lines[i] = LyricLine(
        start: line.start,
        end: line.end,
        text: line.text,
        translation: line.translation,
        words: mainWordLists[i],
        isInterlude: line.isInterlude,
        agent: line.agent,
        alignRight: line.alignRight,
        backgroundText: line.backgroundText,
        backgroundWords: bgWordLists[i],
        backgroundTranslation: line.backgroundTranslation,
      );
    }
  }

  static String? _normalizeAgent(String? raw) {
    if (raw == null) return null;
    var value = raw.trim();
    final url = RegExp(r'^url\(\s*#([^\)]+)\s*\)$').firstMatch(value);
    if (url != null) value = url.group(1)!;
    if (value.startsWith('#')) value = value.substring(1);
    return value.isEmpty ? null : value;
  }

  static Map<String, String> _appleAuxiliaryText(
    XmlDocument document,
    String containerName,
  ) {
    final containers = document.descendants.whereType<XmlElement>().where(
      (element) => element.name.local.toLowerCase() == containerName,
    );
    if (containers.isEmpty) return const {};
    // AMLL currently exposes one selected translation track. Follow document
    // order so the result is deterministic when several languages exist.
    final tracks = containers.first.childElements.where(
      (element) => element.name.local.toLowerCase() == 'translation',
    );
    if (tracks.isEmpty) return const {};
    final result = <String, String>{};
    for (final text in tracks.first.descendants.whereType<XmlElement>().where(
      (element) => element.name.local.toLowerCase() == 'text',
    )) {
      final key = _xmlAttribute(text, 'for');
      final value = _visibleText(text, ignoredRoles: const {'x-roman'}).trim();
      if (key != null && key.isNotEmpty && value.isNotEmpty) {
        result[key] = value;
      }
    }
    return result;
  }

  static Duration? _ttmlTime(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final value = raw.trim();
    if (value.endsWith('ms')) {
      return Duration(
        milliseconds: double.parse(
          value.substring(0, value.length - 2),
        ).round(),
      );
    }
    if (value.endsWith('s')) {
      return Duration(
        milliseconds:
            (double.parse(value.substring(0, value.length - 1)) * 1000).round(),
      );
    }
    // AMLL also permits seconds-only clock values without a suffix, including
    // values over 60 seconds (for example 45.404, 95 or 95.000).
    if (RegExp(r'^\d+(?:\.\d+)?$').hasMatch(value)) {
      return Duration(
        microseconds: (double.parse(value) * Duration.microsecondsPerSecond)
            .round(),
      );
    }
    // Real AMLL files commonly omit the leading zero in MM:SS (for example
    // 1:02.927). Parse colon-separated fields explicitly so both M:SS and
    // HH:MM:SS remain valid without confusing minutes with hours.
    final parts = value.split(':');
    if (parts.length != 2 && parts.length != 3) return null;
    final secondsMatch = RegExp(
      r'^(\d{1,2})(?:\.(\d+))?$',
    ).firstMatch(parts.last);
    if (secondsMatch == null) return null;
    final seconds = int.parse(secondsMatch.group(1)!);
    if (seconds >= 60) return null;
    var hours = 0;
    late final int minutes;
    if (parts.length == 2) {
      minutes = int.tryParse(parts[0]) ?? -1;
    } else {
      hours = int.tryParse(parts[0]) ?? -1;
      minutes = int.tryParse(parts[1]) ?? -1;
      if (minutes >= 60) return null;
    }
    if (hours < 0 || minutes < 0) return null;
    final fraction = secondsMatch.group(2) ?? '';
    final milliseconds = fraction.isEmpty
        ? 0
        : int.parse('${fraction}000'.substring(0, 3));
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: milliseconds,
    );
  }

  static int activeLine(List<LyricLine> lines, Duration position) {
    if (lines.isEmpty) return -1;
    var low = 0;
    var high = lines.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].start <= position) {
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return high.clamp(0, lines.length - 1);
  }

  static double wordProgress(LyricWord word, Duration position) {
    final span = word.end.inMilliseconds - word.start.inMilliseconds;
    if (span <= 0) return position >= word.start ? 1 : 0;
    return clampDouble(
      (position.inMilliseconds - word.start.inMilliseconds) / span,
      0,
      1,
    );
  }

  static final RegExp _latinWordChar = RegExp(r'[A-Za-z]');
  static final RegExp _kanaOrLongChar = RegExp(
    r'[\p{Script=Hiragana}\p{Script=Katakana}\u30fc]',
    unicode: true,
  );
  static final RegExp _kanaScriptChar = RegExp(
    r'[\p{Script=Hiragana}\p{Script=Katakana}]',
    unicode: true,
  );

  static List<LyricLine> _applyRomajiFurigana(
    List<LyricLine> lines,
    String? romajiSource,
  ) {
    if (lines.isEmpty || romajiSource == null || romajiSource.trim().isEmpty) {
      return lines;
    }
    final hasJapanese = lines.any(
      (line) =>
          _kanaScriptChar.hasMatch(line.text) ||
          (line.backgroundText != null &&
              _kanaScriptChar.hasMatch(line.backgroundText!)),
    );
    if (!hasJapanese) return lines;

    final romajiEntries = <({Duration start, String text})>[];
    for (final input in const LineSplitter().convert(romajiSource)) {
      final trimmed = input.trim();
      if (_isJsonMetadataLine(trimmed)) continue;
      final match = _lineTag.firstMatch(trimmed);
      if (match == null) continue;
      final body = trimmed.substring(match.end).trim();
      if (body.isEmpty || _isJsonMetadataLine(body)) continue;
      romajiEntries.add((start: _time(match), text: body));
    }
    if (romajiEntries.isEmpty) return lines;
    romajiEntries.sort((a, b) => a.start.compareTo(b.start));

    final result = [...lines];
    var romajiCursor = 0;

    for (var lineIndex = 0; lineIndex < result.length; lineIndex++) {
      final line = result[lineIndex];
      final minWindowMs = line.start.inMilliseconds - 700;
      while (romajiCursor < romajiEntries.length &&
          romajiEntries[romajiCursor].start.inMilliseconds < minWindowMs) {
        romajiCursor++;
      }
      if (romajiCursor >= romajiEntries.length) break;

      final nextStartMs = lineIndex + 1 < result.length
          ? result[lineIndex + 1].start.inMilliseconds
          : line.effectiveEnd.inMilliseconds + 30000;
      final lineEndMs = line.effectiveEnd.inMilliseconds;

      final collected = <String>[];
      var cursor = romajiCursor;
      while (cursor < romajiEntries.length) {
        final rMs = romajiEntries[cursor].start.inMilliseconds;
        if (lineIndex + 1 < result.length) {
          if (rMs >= nextStartMs) break;
          if (rMs >= nextStartMs - 750 &&
              (rMs > lineEndMs + 400 ||
                  (nextStartMs - rMs) <= 350 ||
                  (nextStartMs - rMs) < (rMs - line.start.inMilliseconds))) {
            break;
          }
        }
        collected.add(romajiEntries[cursor].text);
        cursor++;
      }
      if (collected.isEmpty) continue;
      romajiCursor = cursor;
      final combinedRomaji = collected.join(' ');

      if (line.text.isEmpty &&
          line.backgroundText != null &&
          line.backgroundText!.isNotEmpty) {
        final bgUpdated = _alignRomajiToSegment(
          text: line.backgroundText!,
          words: line.backgroundWords,
          romajiLine: combinedRomaji,
        );
        if (bgUpdated != null) {
          result[lineIndex] = LyricLine(
            start: line.start,
            end: line.end,
            text: line.text,
            translation: line.translation,
            words: line.words,
            ruby: line.ruby,
            isInterlude: line.isInterlude,
            agent: line.agent,
            alignRight: line.alignRight,
            backgroundText: line.backgroundText,
            backgroundWords: bgUpdated.words,
            backgroundRuby: bgUpdated.lineRuby,
            backgroundTranslation: line.backgroundTranslation,
          );
        }
        continue;
      }

      if (line.text.isNotEmpty) {
        final mainUpdated = _alignRomajiToSegment(
          text: line.text,
          words: line.words,
          romajiLine: combinedRomaji,
        );
        if (mainUpdated != null) {
          result[lineIndex] = LyricLine(
            start: line.start,
            end: line.end,
            text: line.text,
            translation: line.translation,
            words: mainUpdated.words,
            ruby: mainUpdated.lineRuby,
            isInterlude: line.isInterlude,
            agent: line.agent,
            alignRight: line.alignRight,
            backgroundText: line.backgroundText,
            backgroundWords: line.backgroundWords,
            backgroundRuby: line.backgroundRuby,
            backgroundTranslation: line.backgroundTranslation,
          );
        }
      }
    }
    return result;
  }

  static ({List<LyricWord> words, List<LyricRubySpan> lineRuby})?
  _alignRomajiToSegment({
    required String text,
    required List<LyricWord> words,
    required String romajiLine,
  }) {
    if (!_cjkBaseChar.hasMatch(text)) return null;
    if (words.any((w) => w.ruby.isNotEmpty)) return null;

    final stream = _tokenizeRomajiStream(romajiLine);
    if (stream.isEmpty) return null;

    final pieces = _extractLineAlignmentPieces(text: text, words: words);
    if (pieces.isEmpty ||
        !pieces.any((p) => p.kind == _AlignPieceKind.kanji)) {
      return null;
    }

    final matchedKanji = _solveRomajiAlignment(pieces, stream);
    if (matchedKanji == null || matchedKanji.isEmpty) return null;

    if (words.isEmpty) {
      final spans = <LyricRubySpan>[];
      for (final entry in matchedKanji) {
        if (entry.kana.isEmpty) continue;
        spans.add(
          LyricRubySpan(
            text: entry.kana,
            startIndex: entry.piece.globalStart,
            endIndex: entry.piece.globalEnd,
          ),
        );
      }
      return spans.isEmpty ? null : (words: words, lineRuby: spans);
    }

    final updatedWords = [...words];
    var attachedAny = false;
    for (final entry in matchedKanji) {
      if (entry.kana.isEmpty) continue;
      final locs = entry.piece.wordLocations;
      if (locs.isEmpty) continue;
      final first = locs.first;
      final last = locs.last;
      if (first.wordIndex == last.wordIndex) {
        final w = updatedWords[first.wordIndex];
        final startChar = first.charStart;
        final endChar = last.charEnd;
        Duration? rubyStart = w.start;
        Duration? rubyEnd = w.end;
        if (w.text.length > 1 && w.end > w.start) {
          final spanMs = w.end.inMilliseconds - w.start.inMilliseconds;
          rubyStart = Duration(
            milliseconds:
                w.start.inMilliseconds + (spanMs * startChar ~/ w.text.length),
          );
          rubyEnd = Duration(
            milliseconds:
                w.start.inMilliseconds + (spanMs * endChar ~/ w.text.length),
          );
        }
        updatedWords[first.wordIndex] = w.copyWith(
          ruby: [
            ...w.ruby,
            LyricRubySpan(
              text: entry.kana,
              startIndex: startChar,
              endIndex: endChar,
              start: rubyStart,
              end: rubyEnd,
            ),
          ],
        );
        attachedAny = true;
      } else if (last.wordIndex > first.wordIndex &&
          first.charStart == 0 &&
          updatedWords[last.wordIndex].text
              .substring(last.charEnd)
              .trim()
              .isEmpty) {
        final firstWord = updatedWords[first.wordIndex];
        final lastWord = updatedWords[last.wordIndex];
        updatedWords[first.wordIndex] = firstWord.copyWith(
          ruby: [
            ...firstWord.ruby,
            LyricRubySpan(
              text: entry.kana,
              startIndex: 0,
              endIndex: firstWord.text.length,
              wordSpan: last.wordIndex - first.wordIndex + 1,
              start: firstWord.start,
              end: lastWord.end >= firstWord.start ? lastWord.end : firstWord.end,
            ),
          ],
        );
        attachedAny = true;
      }
    }
    return attachedAny ? (words: updatedWords, lineRuby: const []) : null;
  }

  static List<_RomajiStreamUnit> _tokenizeRomajiStream(String romajiLine) {
    final result = <_RomajiStreamUnit>[];
    for (final raw in romajiLine.split(RegExp(r'\s+'))) {
      final cleaned = raw
          .replaceFirst(RegExp(r'^[^\p{L}\p{N}-]+', unicode: true), '')
          .replaceFirst(RegExp(r'[^\p{L}\p{N}-]+$', unicode: true), '');
      if (cleaned.isEmpty) continue;
      final lower = cleaned.toLowerCase();
      if (RegExp(r'^\d+$').hasMatch(lower)) {
        result.add(
          _RomajiStreamUnit(
            hiragana: null,
            tokenRaw: lower,
            tokenId: result.length,
            isTokenStart: true,
            isTokenEnd: true,
          ),
        );
        continue;
      }
      final morae = _parseRomajiToken(lower);
      if (morae != null && morae.isNotEmpty) {
        final tokenId = result.length;
        for (var i = 0; i < morae.length; i++) {
          result.add(
            _RomajiStreamUnit(
              hiragana: morae[i],
              tokenRaw: lower,
              tokenId: tokenId,
              isTokenStart: i == 0,
              isTokenEnd: i == morae.length - 1,
            ),
          );
        }
      } else {
        final asciiWord = lower.replaceAll(RegExp(r'[^a-z0-9]'), '');
        if (asciiWord.isNotEmpty) {
          result.add(
            _RomajiStreamUnit(
              hiragana: null,
              tokenRaw: asciiWord,
              tokenId: result.length,
              isTokenStart: true,
              isTokenEnd: true,
            ),
          );
        }
      }
    }
    return result;
  }

  static const Map<String, String> _romajiTriples = {
    'kya': 'きゃ',
    'kyu': 'きゅ',
    'kyo': 'きょ',
    'gya': 'ぎゃ',
    'gyu': 'ぎゅ',
    'gyo': 'ぎょ',
    'sha': 'しゃ',
    'shi': 'し',
    'shu': 'しゅ',
    'sho': 'しょ',
    'she': 'しぇ',
    'sya': 'しゃ',
    'syu': 'しゅ',
    'syo': 'しょ',
    'chi': 'ち',
    'cha': 'ちゃ',
    'chu': 'ちゅ',
    'cho': 'ちょ',
    'che': 'ちぇ',
    'tya': 'ちゃ',
    'tyu': 'ちゅ',
    'tyo': 'ちょ',
    'tsu': 'つ',
    'tsa': 'つぁ',
    'tsi': 'つぃ',
    'tse': 'つぇ',
    'tso': 'つぉ',
    'nya': 'にゃ',
    'nyu': 'にゅ',
    'nyo': 'にょ',
    'hya': 'ひゃ',
    'hyu': 'ひゅ',
    'hyo': 'ひょ',
    'bya': 'びゃ',
    'byu': 'びゅ',
    'byo': 'びょ',
    'pya': 'ぴゃ',
    'pyu': 'ぴゅ',
    'pyo': 'ぴょ',
    'mya': 'みゃ',
    'myu': 'みゅ',
    'myo': 'みょ',
    'rya': 'りゃ',
    'ryu': 'りゅ',
    'ryo': 'りょ',
    'jya': 'じゃ',
    'jyu': 'じゅ',
    'jyo': 'じょ',
    'zya': 'じゃ',
    'zyu': 'じゅ',
    'zyo': 'じょ',
    'dya': 'ぢゃ',
    'dyu': 'ぢゅ',
    'dyo': 'ぢょ',
    'fya': 'ふゃ',
    'fyu': 'ふゅ',
    'fyo': 'ふょ',
    'thi': 'てぃ',
    'dhi': 'でぃ',
    'thu': 'てゅ',
    'dhu': 'でゅ',
  };

  static const Map<String, String> _romajiPairs = {
    'ka': 'か',
    'ki': 'き',
    'ku': 'く',
    'ke': 'け',
    'ko': 'こ',
    'ga': 'が',
    'gi': 'ぎ',
    'gu': 'ぐ',
    'ge': 'げ',
    'go': 'ご',
    'sa': 'さ',
    'si': 'し',
    'su': 'す',
    'se': 'せ',
    'so': 'そ',
    'za': 'ざ',
    'zi': 'じ',
    'zu': 'ず',
    'ze': 'ぜ',
    'zo': 'ぞ',
    'ta': 'た',
    'ti': 'てぃ',
    'tu': 'つ',
    'te': 'て',
    'to': 'と',
    'da': 'だ',
    'di': 'ぢ',
    'du': 'づ',
    'de': 'で',
    'do': 'ど',
    'na': 'な',
    'ni': 'に',
    'nu': 'ぬ',
    'ne': 'ね',
    'no': 'の',
    'ha': 'は',
    'hi': 'ひ',
    'fu': 'ふ',
    'hu': 'ふ',
    'he': 'へ',
    'ho': 'ほ',
    'ba': 'ば',
    'bi': 'び',
    'bu': 'ぶ',
    'be': 'べ',
    'bo': 'ぼ',
    'pa': 'ぱ',
    'pi': 'ぴ',
    'pu': 'ぷ',
    'pe': 'ぺ',
    'po': 'ぽ',
    'ma': 'ま',
    'mi': 'み',
    'mu': 'む',
    'me': 'め',
    'mo': 'も',
    'ya': 'や',
    'yu': 'ゆ',
    'yo': 'よ',
    'ye': 'いぇ',
    'ra': 'ら',
    'ri': 'り',
    'ru': 'る',
    're': 'れ',
    'ro': 'ろ',
    'la': 'ら',
    'li': 'り',
    'lu': 'る',
    'le': 'れ',
    'lo': 'ろ',
    'wa': 'わ',
    'wi': 'うぃ',
    'wu': 'う',
    'we': 'うぇ',
    'wo': 'を',
    'ja': 'じゃ',
    'ji': 'じ',
    'ju': 'じゅ',
    'je': 'じぇ',
    'jo': 'じょ',
    'fa': 'ふぁ',
    'fi': 'ふぃ',
    'fe': 'ふぇ',
    'fo': 'ふぉ',
    'va': 'ゔぁ',
    'vi': 'ゔぃ',
    'vu': 'ゔ',
    've': 'ゔぇ',
    'vo': 'ゔぉ',
    'qa': 'くぁ',
    'qi': 'くぃ',
    'qu': 'く',
    'qe': 'くぇ',
    'qo': 'くぉ',
  };

  static const Map<String, String> _romajiVowels = {
    'a': 'あ',
    'i': 'い',
    'u': 'う',
    'e': 'え',
    'o': 'お',
  };

  static bool _isRomajiVowelOrY(String ch) =>
      ch == 'a' || ch == 'e' || ch == 'i' || ch == 'o' || ch == 'u' || ch == 'y';

  static bool _isDoubleSokuonConsonant(String ch) =>
      'bcdfghjkmpqrstvwz'.contains(ch);

  static List<String>? _parseRomajiToken(String token) {
    final normalized = token.replaceAll('-', '').trim();
    if (normalized.isEmpty) return null;
    final parts = normalized.split('\'');
    final morae = <String>[];
    for (final part in parts) {
      if (part.isEmpty) continue;
      if (!RegExp(r'^[a-z]+$').hasMatch(part)) return null;
      var i = 0;
      while (i < part.length) {
        if (part[i] == 'n') {
          if (i + 1 == part.length) {
            morae.add('ん');
            i++;
            continue;
          }
          final next = part[i + 1];
          if (next == 'n') {
            if (i + 2 < part.length && _isRomajiVowelOrY(part[i + 2])) {
              morae.add('ん');
              i++;
              continue;
            }
            morae.add('ん');
            i += 2;
            continue;
          }
          if (!_isRomajiVowelOrY(next)) {
            morae.add('ん');
            i++;
            continue;
          }
        }
        if (i + 2 < part.length && part.startsWith('tch', i)) {
          morae.add('っ');
          i++;
          continue;
        }
        if (i + 1 < part.length &&
            part[i] == part[i + 1] &&
            _isDoubleSokuonConsonant(part[i])) {
          morae.add('っ');
          i++;
          continue;
        }
        if (i + 3 <= part.length) {
          final triple = _romajiTriples[part.substring(i, i + 3)];
          if (triple != null) {
            morae.add(triple);
            i += 3;
            continue;
          }
        }
        if (i + 2 <= part.length) {
          final pair = _romajiPairs[part.substring(i, i + 2)];
          if (pair != null) {
            morae.add(pair);
            i += 2;
            continue;
          }
        }
        final vowel = _romajiVowels[part[i]];
        if (vowel != null) {
          morae.add(vowel);
          i++;
          continue;
        }
        return null;
      }
    }
    return morae.isEmpty ? null : morae;
  }

  static String _toHiragana(String input) {
    final buf = StringBuffer();
    for (final code in input.runes) {
      if (code >= 0x30A1 && code <= 0x30F3) {
        buf.writeCharCode(code - 0x60);
      } else if (code == 0x30F4) {
        buf.writeCharCode(0x3094);
      } else if (code == 0x30FD || code == 0x30FE) {
        buf.writeCharCode(code - 0x60);
      } else {
        buf.writeCharCode(code);
      }
    }
    return buf.toString();
  }

  static List<_AlignPiece> _extractLineAlignmentPieces({
    required String text,
    required List<LyricWord> words,
  }) {
    final pieces = <_AlignPiece>[];
    final chars =
        <({String ch, int wordIndex, int charStart, int charEnd, int globalStart, int globalEnd})>[];
    if (words.isEmpty) {
      var pos = 0;
      for (final rune in text.runes) {
        final s = String.fromCharCode(rune);
        chars.add((
          ch: s,
          wordIndex: -1,
          charStart: pos,
          charEnd: pos + s.length,
          globalStart: pos,
          globalEnd: pos + s.length,
        ));
        pos += s.length;
      }
    } else {
      var global = 0;
      for (var w = 0; w < words.length; w++) {
        final wText = words[w].text;
        var local = 0;
        for (final rune in wText.runes) {
          final s = String.fromCharCode(rune);
          chars.add((
            ch: s,
            wordIndex: w,
            charStart: local,
            charEnd: local + s.length,
            globalStart: global,
            globalEnd: global + s.length,
          ));
          local += s.length;
          global += s.length;
        }
      }
    }

    var idx = 0;
    while (idx < chars.length) {
      final ch = chars[idx].ch;
      if (_cjkBaseChar.hasMatch(ch)) {
        final startIdx = idx;
        final locs = <({int wordIndex, int charStart, int charEnd})>[];
        final kanjiBuf = StringBuffer();
        while (idx < chars.length && _cjkBaseChar.hasMatch(chars[idx].ch)) {
          final c = chars[idx];
          kanjiBuf.write(c.ch);
          if (locs.isNotEmpty && locs.last.wordIndex == c.wordIndex) {
            final prev = locs.removeLast();
            locs.add((
              wordIndex: prev.wordIndex,
              charStart: prev.charStart,
              charEnd: c.charEnd,
            ));
          } else {
            locs.add((
              wordIndex: c.wordIndex,
              charStart: c.charStart,
              charEnd: c.charEnd,
            ));
          }
          idx++;
        }
        pieces.add(
          _AlignPiece(
            kind: _AlignPieceKind.kanji,
            text: kanjiBuf.toString(),
            kanjiCount: idx - startIdx,
            globalStart: chars[startIdx].globalStart,
            globalEnd: chars[idx - 1].globalEnd,
            wordLocations: locs,
          ),
        );
        continue;
      }
      if (_kanaOrLongChar.hasMatch(ch)) {
        final startIdx = idx;
        final buf = StringBuffer();
        while (idx < chars.length && _kanaOrLongChar.hasMatch(chars[idx].ch)) {
          buf.write(chars[idx].ch);
          idx++;
        }
        pieces.add(
          _AlignPiece(
            kind: _AlignPieceKind.kana,
            text: _toHiragana(buf.toString()),
            kanjiCount: 0,
            globalStart: chars[startIdx].globalStart,
            globalEnd: chars[idx - 1].globalEnd,
            wordLocations: const [],
          ),
        );
        continue;
      }
      if (_latinWordChar.hasMatch(ch)) {
        final startIdx = idx;
        final buf = StringBuffer();
        while (idx < chars.length &&
            (_latinWordChar.hasMatch(chars[idx].ch) ||
                _digitChar.hasMatch(chars[idx].ch) ||
                chars[idx].ch == '\'')) {
          buf.write(chars[idx].ch);
          idx++;
        }
        final cleanAscii = buf.toString().toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]'),
          '',
        );
        if (cleanAscii.isNotEmpty) {
          pieces.add(
            _AlignPiece(
              kind: _AlignPieceKind.latin,
              text: cleanAscii,
              kanjiCount: 0,
              globalStart: chars[startIdx].globalStart,
              globalEnd: chars[idx - 1].globalEnd,
              wordLocations: const [],
            ),
          );
        }
        continue;
      }
      idx++;
    }
    return pieces;
  }

  static bool _kanaCharMatches(String anchorCh, String romajiCh) {
    if (anchorCh == romajiCh) return true;
    return switch ((anchorCh, romajiCh)) {
      ('は', 'わ') || ('わ', 'は') => true,
      ('へ', 'え') || ('え', 'へ') => true,
      ('を', 'お') || ('お', 'を') => true,
      ('ぢ', 'じ') || ('じ', 'ぢ') => true,
      ('づ', 'ず') || ('ず', 'づ') => true,
      ('ち', 'て') => false,
      _ => false,
    };
  }

  static List<int> _matchKanaAnchor(
    List<_RomajiStreamUnit> stream,
    int streamIdx,
    String anchorHira,
  ) {
    final ends = <int>{};
    void step(int aPos, int sPos) {
      if (aPos == anchorHira.length) {
        ends.add(sPos);
        return;
      }
      final ch = anchorHira[aPos];
      if (ch == 'ー') {
        step(aPos + 1, sPos);
        if (sPos < stream.length) {
          final hira = stream[sPos].hiragana;
          if (hira != null && const {'あ', 'い', 'う', 'え', 'お'}.contains(hira)) {
            step(aPos + 1, sPos + 1);
          }
        }
        return;
      }
      if (sPos >= stream.length) return;
      final unit = stream[sPos].hiragana;
      if (unit == null) return;
      if (unit.length > 1) {
        if (aPos + unit.length <= anchorHira.length &&
            anchorHira.substring(aPos, aPos + unit.length) == unit) {
          step(aPos + unit.length, sPos + 1);
        } else if (unit == 'てぃ' && ch == 'ち') {
          step(aPos + 1, sPos + 1);
        }
        return;
      }
      if (_kanaCharMatches(ch, unit)) {
        step(aPos + 1, sPos + 1);
      }
    }

    step(0, streamIdx);
    return ends.toList()..sort();
  }

  static List<({_AlignPiece piece, String kana})>? _solveRomajiAlignment(
    List<_AlignPiece> pieces,
    List<_RomajiStreamUnit> stream,
  ) {
    final memo = <int, _AlignResult?>{};
    const unreachable = _AlignResult(
      cost: 1 << 29,
      assignments: [],
    );

    _AlignResult? solve(int pIdx, int sIdx) {
      final key = (pIdx << 16) | sIdx;
      if (memo.containsKey(key)) return memo[key];

      if (pIdx == pieces.length) {
        final ok = sIdx == stream.length;
        return memo[key] = ok
            ? const _AlignResult(cost: 0, assignments: [])
            : unreachable;
      }
      final piece = pieces[pIdx];
      var best = unreachable;

      switch (piece.kind) {
        case _AlignPieceKind.kana:
          for (final nextS in _matchKanaAnchor(stream, sIdx, piece.text)) {
            final sub = solve(pIdx + 1, nextS);
            if (sub != null && sub.cost < best.cost) {
              best = sub;
            }
          }
        case _AlignPieceKind.latin:
          if (sIdx < stream.length &&
              stream[sIdx].isTokenStart &&
              stream[sIdx].tokenRaw == piece.text) {
            var endS = sIdx + 1;
            while (endS < stream.length &&
                stream[endS].tokenId == stream[sIdx].tokenId) {
              endS++;
            }
            final sub = solve(pIdx + 1, endS);
            if (sub != null && sub.cost < best.cost) {
              best = sub;
            }
          }
        case _AlignPieceKind.kanji:
          final minMorae = piece.kanjiCount;
          final maxMorae = math.min(
            stream.length - sIdx,
            piece.kanjiCount * 4 + 1,
          );
          final kanaBuf = StringBuffer();
          for (var count = 1; count <= maxMorae; count++) {
            final u = stream[sIdx + count - 1];
            if (u.hiragana == null) break;
            kanaBuf.write(u.hiragana);
            if (count < minMorae) continue;
            final sub = solve(pIdx + 1, sIdx + count);
            if (sub == null || sub.cost >= unreachable.cost) continue;
            final deviation = (count - piece.kanjiCount * 1.8).abs();
            final stepCost = (deviation * 10).round();
            final totalCost = stepCost + sub.cost;
            if (totalCost < best.cost) {
              best = _AlignResult(
                cost: totalCost,
                assignments: [
                  (piece: piece, kana: kanaBuf.toString()),
                  ...sub.assignments,
                ],
              );
            }
          }
      }
      return memo[key] = best;
    }

    final resolved = solve(0, 0);
    if (resolved == null || resolved.cost >= unreachable.cost) return null;
    return resolved.assignments;
  }
}

class _TranslationMatcher {
  const _TranslationMatcher(this._entries);

  final List<({Duration start, String text})> _entries;

  String? match(Duration start, {int maxGapMs = 250}) {
    if (_entries.isEmpty) return null;
    final targetMs = start.inMilliseconds;
    var low = 0;
    var high = _entries.length - 1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      final midMs = _entries[mid].start.inMilliseconds;
      if (midMs == targetMs) return _entries[mid].text;
      if (midMs < targetMs) {
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    String? closest;
    var smallestGap = maxGapMs + 1;
    for (final candidate in [if (high >= 0) _entries[high], if (low < _entries.length) _entries[low]]) {
      final gap = (candidate.start.inMilliseconds - targetMs).abs();
      if (gap < smallestGap) {
        smallestGap = gap;
        closest = candidate.text;
      }
    }
    return closest;
  }
}

enum _AlignPieceKind { kanji, kana, latin }

class _AlignPiece {
  const _AlignPiece({
    required this.kind,
    required this.text,
    required this.kanjiCount,
    required this.globalStart,
    required this.globalEnd,
    required this.wordLocations,
  });

  final _AlignPieceKind kind;
  final String text;
  final int kanjiCount;
  final int globalStart;
  final int globalEnd;
  final List<({int wordIndex, int charStart, int charEnd})> wordLocations;
}

class _RomajiStreamUnit {
  const _RomajiStreamUnit({
    required this.hiragana,
    required this.tokenRaw,
    required this.tokenId,
    required this.isTokenStart,
    required this.isTokenEnd,
  });

  final String? hiragana;
  final String tokenRaw;
  final int tokenId;
  final bool isTokenStart;
  final bool isTokenEnd;
}

class _AlignResult {
  const _AlignResult({required this.cost, required this.assignments});

  final int cost;
  final List<({_AlignPiece piece, String kana})> assignments;
}

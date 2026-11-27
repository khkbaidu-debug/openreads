class KakaoBook {
  KakaoBook({
    required this.title,
    required this.authors,
    this.translators = const [],
    this.publisher,
    this.publicationYear,
    this.isbn,
    this.isbnCandidates = const [],
    this.contents,
    this.thumbnail,
  });

  final String title;
  final List<String> authors;
  final List<String> translators;
  final String? publisher;
  final int? publicationYear;
  final String? isbn;
  final List<String> isbnCandidates;
  final String? contents;
  final String? thumbnail;

  bool matchesIsbn(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();
    if (cleaned.isEmpty) return false;
    return isbnCandidates.any((candidate) => candidate.toUpperCase() == cleaned);
  }

  String get authorLabel {
    if (authors.isNotEmpty) return authors.join(', ');
    if (translators.isNotEmpty) return translators.join(', ');
    return '';
  }

  factory KakaoBook.fromJson(Map<String, dynamic> json) {
    return KakaoBook(
      title: _cleanText(json['title']) ?? '',
      authors: _stringList(json['authors']),
      translators: _stringList(json['translators']),
      publisher: _cleanText(json['publisher']),
      publicationYear: _yearFromDatetime(json['datetime'] as String?),
      isbn: _preferredIsbn(json['isbn'] as String?),
      isbnCandidates: _isbnCandidates(json['isbn'] as String?),
      contents: _cleanText(json['contents']),
      thumbnail: _thumbnailUrl(json['thumbnail'] as String?),
    );
  }

  static List<String> _stringList(dynamic value) {
    if (value is! List) return const [];
    return value
        .map((item) => _cleanText(item?.toString()))
        .whereType<String>()
        .toList();
  }

  static String? _cleanText(String? value) {
    if (value == null) return null;
    final cleaned = value
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static int? _yearFromDatetime(String? datetime) {
    if (datetime == null || datetime.isEmpty) return null;
    return DateTime.tryParse(datetime)?.year;
  }

  static List<String> _isbnCandidates(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    return raw
        .split(RegExp(r'\s+'))
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
  }

  /// Kakao returns ISBN-10 and ISBN-13 separated by a space.
  static String? _preferredIsbn(String? raw) {
    final parts = _isbnCandidates(raw);
    for (final part in parts) {
      if (part.length == 13) return part;
    }
    return parts.isEmpty ? null : parts.first;
  }

  static String? _thumbnailUrl(String? url) {
    if (url == null || url.trim().isEmpty) return null;
    var trimmed = url.trim();
    if (trimmed.startsWith('http://')) {
      trimmed = trimmed.replaceFirst('http://', 'https://');
    }
    // Kakao's default thumbnail is 120px wide. Request a larger
    // rendition of the same image so the saved cover stays sharp.
    return trimmed.replaceFirst('/thumb/R120x174.q85/', '/thumb/R800x0/');
  }
}

class KakaoBookSearchResult {
  KakaoBookSearchResult({
    required this.totalCount,
    required this.isEnd,
    required this.books,
  });

  final int totalCount;
  final bool isEnd;
  final List<KakaoBook> books;

  factory KakaoBookSearchResult.fromJson(Map<String, dynamic> json) {
    final meta = json['meta'] as Map<String, dynamic>? ?? {};
    final documents = json['documents'] as List<dynamic>? ?? [];
    return KakaoBookSearchResult(
      totalCount: meta['total_count'] as int? ?? documents.length,
      isEnd: meta['is_end'] as bool? ?? true,
      books: documents
          .whereType<Map<String, dynamic>>()
          .map(KakaoBook.fromJson)
          .toList(),
    );
  }
}

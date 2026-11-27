import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart';
import 'package:openreads/core/constants/enums/enums.dart';
import 'package:openreads/model/kakao_book.dart';

class KakaoBookService {
  static const restApiKey = '41de0ce81d5bcccbb1a93748beaba7f1';
  static const _host = 'dapi.kakao.com';
  static const _path = '/v3/search/book';

  Future<KakaoBookSearchResult> search({
    required String query,
    required int page,
    int size = 10,
    OLSearchType searchType = OLSearchType.general,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return KakaoBookSearchResult(totalCount: 0, isEnd: true, books: []);
    }

    final params = <String, String>{
      'query': trimmed,
      'page': '$page',
      'size': '$size',
      'sort': 'accuracy',
    };

    final target = _targetFor(searchType);
    if (target != null) {
      params['target'] = target;
    }

    final response = await get(
      Uri.https(_host, _path, params),
      headers: const {'Authorization': 'KakaoAK $restApiKey'},
    );

    if (response.statusCode != 200) {
      throw KakaoBookException(
        'Kakao book search failed (${response.statusCode})',
      );
    }

    return KakaoBookSearchResult.fromJson(
      json.decode(response.body) as Map<String, dynamic>,
    );
  }

  Future<KakaoBook?> searchByIsbn(String isbn) async {
    final cleaned = isbn.replaceAll(RegExp(r'[^0-9Xx]'), '');
    if (cleaned.isEmpty) return null;

    final result = await search(
      query: cleaned,
      page: 1,
      size: 5,
      searchType: OLSearchType.isbn,
    );

    for (final book in result.books) {
      if (book.matchesIsbn(cleaned)) return book;
    }

    return result.books.isEmpty ? null : result.books.first;
  }

  Future<Uint8List?> downloadCover(String url) async {
    try {
      final response = await get(Uri.parse(url));
      if (response.statusCode != 200 || response.bodyBytes.length < 100) {
        return null;
      }
      return response.bodyBytes;
    } catch (e) {
      return null;
    }
  }

  Future<Uint8List?> coverBytesByIsbn(String isbn) async {
    final book = await searchByIsbn(isbn);
    final thumbnail = book?.thumbnail;
    if (thumbnail == null) return null;
    return downloadCover(thumbnail);
  }

  String? _targetFor(OLSearchType searchType) {
    switch (searchType) {
      case OLSearchType.title:
        return 'title';
      case OLSearchType.author:
        return 'person';
      case OLSearchType.isbn:
        return 'isbn';
      case OLSearchType.general:
      case OLSearchType.openlibraryId:
        return null;
    }
  }
}

class KakaoBookException implements Exception {
  KakaoBookException(this.message);

  final String message;

  @override
  String toString() => message;
}

import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:openreads/core/constants/enums/enums.dart';
import 'package:openreads/core/helpers/helpers.dart';
import 'package:openreads/core/themes/app_theme.dart';
import 'package:openreads/generated/locale_keys.g.dart';
import 'package:openreads/logic/bloc/open_library_search_bloc/open_library_search_bloc.dart';
import 'package:openreads/logic/cubit/default_book_status_cubit.dart';
import 'package:openreads/logic/cubit/default_book_tags_cubit.dart';
import 'package:openreads/logic/cubit/edit_book_cubit.dart';
import 'package:openreads/model/kakao_book.dart';
import 'package:openreads/model/reading.dart';
import 'package:openreads/model/book.dart';
import 'package:openreads/resources/kakao_book_service.dart';
import 'package:openreads/ui/add_book_screen/add_book_screen.dart';
import 'package:openreads/ui/add_book_screen/widgets/widgets.dart';
import 'package:openreads/ui/barcode_scanner_screen/barcode_scanner_screen.dart';
import 'package:openreads/ui/common/keyboard_dismissable.dart';
import 'package:openreads/ui/search_ol_screen/widgets/widgets.dart';

class SearchOLScreen extends StatefulWidget {
  const SearchOLScreen({
    super.key,
    this.scan = false,
    required this.status,
  });

  final bool scan;
  final BookStatus status;

  @override
  State<SearchOLScreen> createState() => _SearchOLScreenState();
}

class _SearchOLScreenState extends State<SearchOLScreen>
    with AutomaticKeepAliveClientMixin {
  final _searchController = TextEditingController();
  int offset = 0;
  final _pageSize = 10;
  String? _searchTerm;
  int? numberOfResults;
  int searchTimestamp = 0;

  bool searchActivated = false;
  bool _searchingISBN = false;
  bool _searchingISBNError = false;
  bool _reachedEnd = false;

  final _kakaoBookService = KakaoBookService();

  late final _pagingController = PagingController<int, KakaoBook>(
    fetchPage: (pageKey) => _fetchPage(pageKey),
    getNextPageKey: (state) {
      if (_reachedEnd || state.lastPageIsEmpty) return null;
      final next = state.nextIntPageKey;
      if (next > 50) return null;
      return next;
    },
  );

  String _clip(String value, [int max = 255]) {
    if (value.length <= max) return value;
    return value.substring(0, max);
  }

  void _saveKakaoBook(KakaoBook result) {
    if (!mounted) return;

    final defaultBookFormat = context.read<DefaultBooksFormatCubit>().state;
    final defaultTags = context.read<DefaultBookTagsCubit>().state;
    final addDate = DateTime.now();

    final book = Book(
      title: _clip(result.title),
      author: _clip(result.authorLabel),
      publisher: result.publisher == null ? null : _clip(result.publisher!),
      description: result.contents,
      status: widget.status,
      favourite: false,
      isbn: result.isbn,
      publicationYear: result.publicationYear,
      bookFormat: defaultBookFormat,
      readings: List<Reading>.empty(growable: true),
      tags: defaultTags.isNotEmpty ? defaultTags.join('|||||') : null,
      dateAdded: addDate,
      dateModified: addDate,
    );

    context.read<EditBookCubit>().setBook(book);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AddBookScreen(
          fromOpenLibrary: true,
          coverImageUrl: result.thumbnail,
        ),
      ),
    );
  }

  Future<List<KakaoBook>> _fetchPage(int pageKey) async {
    final searchTimestampSaved = DateTime.now().millisecondsSinceEpoch;
    searchTimestamp = searchTimestampSaved;

    try {
      if (_searchTerm == null) return [];

      final newItems = await _kakaoBookService.search(
        query: _searchTerm!,
        page: pageKey,
        size: _pageSize,
        searchType: _getOLSearchTypeEnum(
          context.read<OpenLibrarySearchBloc>().state,
        ),
      );

      // Ignore results from a search that was replaced by a newer one.
      if (searchTimestamp != searchTimestampSaved) return [];

      _reachedEnd = newItems.isEnd;

      setState(() {
        numberOfResults = newItems.totalCount;
      });

      return newItems.books;
    } catch (error) {
      if (mounted) {
        errorSnackBar(LocaleKeys.internal_error.tr());
      }
      return [];
    }
  }

  void _startNewSearch() {
    if (_searchController.text.isEmpty) return;

    FocusManager.instance.primaryFocus?.unfocus();
    _reachedEnd = false;
    setState(() {
      _searchingISBNError = false;
      _searchingISBN = false;
      searchActivated = true;
      numberOfResults = null;
    });

    if (context.read<OpenLibrarySearchBloc>().state is OpenLibrarySearchISBN) {
      final isbn = _searchController.text.replaceAll('-', '').trim();
      _searchByISBN(isbn);
    } else {
      _searchTerm = _searchController.text;

      _pagingController.refresh();
    }
  }

  void _searchByISBN(String isbn) async {
    setState(() {
      _searchingISBNError = false;
      _searchingISBN = true;
    });
    KakaoBook? book;
    try {
      book = await _kakaoBookService.searchByIsbn(isbn);
    } catch (error) {
      book = null;
      if (mounted) {
        errorSnackBar(LocaleKeys.internal_error.tr());
      }
    }

    if (!mounted) return;

    if (book != null) {
      setState(() {
        searchActivated = false;
        _searchingISBN = false;
      });

      _saveKakaoBook(book);
    } else {
      setState(() {
        _searchingISBN = false;
        _searchingISBNError = true;
      });
    }
  }

  void _startScanner() async {
    if (!(Platform.isAndroid || Platform.isIOS)) {
      errorSnackBar(LocaleKeys.action_not_supported_on_platform_error.tr());
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    context.read<OpenLibrarySearchBloc>().add(const OpenLibrarySearchSetISBN());

    final isbn = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (context) => const BarcodeScannerScreen()),
    );

    if (!mounted) return;

    if (isbn != null) {
      setState(() {
        _searchingISBNError = false;
        searchActivated = true;
        _searchController.text = isbn;
      });

      _searchTerm = isbn;
      // _pagingController.refresh();
      _searchByISBN(isbn);
    }
  }

  OLSearchType _getOLSearchTypeEnum(OpenLibrarySearchState state) {
    if (state is OpenLibrarySearchGeneral) {
      return OLSearchType.general;
    } else if (state is OpenLibrarySearchAuthor) {
      return OLSearchType.author;
    } else if (state is OpenLibrarySearchTitle) {
      return OLSearchType.title;
    } else if (state is OpenLibrarySearchISBN) {
      return OLSearchType.isbn;
    } else {
      return OLSearchType.general;
    }
  }

  _changeSearchType(OLSearchType? value) async {
    final openLibrarySearchBloc = context.read<OpenLibrarySearchBloc>();

    switch (value) {
      case OLSearchType.author:
        openLibrarySearchBloc.add(const OpenLibrarySearchSetAuthor());
        break;
      case OLSearchType.title:
        openLibrarySearchBloc.add(const OpenLibrarySearchSetTitle());
        break;
      case OLSearchType.isbn:
        openLibrarySearchBloc.add(const OpenLibrarySearchSetISBN());
        break;
      default:
        openLibrarySearchBloc.add(const OpenLibrarySearchSetGeneral());
        break;
    }

    // Delay for the state to be updated
    await Future.delayed(const Duration(milliseconds: 100));

    _startNewSearch();
  }

  // Used when search results are empty
  _addBookManually() {
    FocusManager.instance.primaryFocus?.unfocus();

    final searchType = _getOLSearchTypeEnum(
      context.read<OpenLibrarySearchBloc>().state,
    );
    final defaultBookFormat = context.read<DefaultBooksFormatCubit>().state;
    final defaultTags = context.read<DefaultBookTagsCubit>().state;

    final book = Book(
      title: searchType == OLSearchType.title ? _searchController.text : '',
      author: searchType == OLSearchType.author ? _searchController.text : '',
      status: widget.status,
      isbn: searchType == OLSearchType.isbn ? _searchController.text : null,
      bookFormat: defaultBookFormat,
      readings: List<Reading>.empty(growable: true),
      tags: defaultTags.isNotEmpty ? defaultTags.join('|||||') : null,
      dateAdded: DateTime.now(),
      dateModified: DateTime.now(),
    );

    context.read<EditBookCubit>().setBook(book);

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const AddBookScreen(fromOpenLibrary: true),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.scan) {
      _startScanner();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _pagingController.dispose();
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);

    return KeyboardDismissible(
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            LocaleKeys.add_search.tr(),
            style: const TextStyle(fontSize: 18),
          ),
          actions: [
            Opacity(
              opacity: (Platform.isAndroid || Platform.isIOS) ? 1.0 : 0.5,
              child: IconButton(
                onPressed: _startScanner,
                icon: const FaIcon(FontAwesomeIcons.camera, size: 18),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            _buildSearchField(context),
            _buildSearchTypeChips(),
            _buildDivider(),
            _buildNumberOfResults(),
            (searchActivated)
                ? Expanded(
                    child: _searchingISBN
                        ? _buildFirstPageProgressIndicator(context)
                        : _searchingISBNError
                            ? _buildNoItemsFoundIndicator()
                            : _buildSearchResults(),
                  )
                : const SizedBox.shrink(),
          ],
        ),
      ),
    );
  }

  Scrollbar _buildSearchResults() {
    return Scrollbar(
      child: PagingListener(
        controller: _pagingController,
        builder: (context, state, fetchNextPage) =>
            PagedListView<int, KakaoBook>(
          state: state,
          fetchNextPage: fetchNextPage,
          builderDelegate: PagedChildBuilderDelegate<KakaoBook>(
            firstPageProgressIndicatorBuilder: (_) =>
                _buildFirstPageProgressIndicator(context),
            newPageProgressIndicatorBuilder: (_) =>
                _buildNewPageProgressIndicator(context),
            noItemsFoundIndicatorBuilder: (_) => _buildNoItemsFoundIndicator(),
            itemBuilder: (context, item, index) => _buildResultCard(item),
          ),
        ),
      ),
    );
  }

  Center _buildFirstPageProgressIndicator(BuildContext context) {
    return Center(
      child: Platform.isIOS
          ? CupertinoActivityIndicator(
              radius: 20,
              color: Theme.of(context).colorScheme.primary,
            )
          : LoadingAnimationWidget.staggeredDotsWave(
              color: Theme.of(context).colorScheme.primary,
              size: 42,
            ),
    );
  }

  Builder _buildResultCard(KakaoBook item) {
    return Builder(builder: (context) {
      return BookCardOL(
        title: item.title,
        subtitle: null,
        author: item.authorLabel,
        publisher: item.publisher,
        coverKey: null,
        thumbnailUrl: item.thumbnail,
        editions: null,
        pagesMedian: null,
        firstPublishYear: item.publicationYear,
        onAddBookPressed: () => _saveKakaoBook(item),
        onChooseEditionPressed: () {},
      );
    });
  }

  Center _buildNoItemsFoundIndicator() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(
              cornerRadius,
            ),
            onTap: _addBookManually,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                children: [
                  Text(
                    LocaleKeys.no_search_results.tr(),
                    style: const TextStyle(
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    LocaleKeys.click_to_add_book_manually.tr(),
                    style: const TextStyle(
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Center _buildNewPageProgressIndicator(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Platform.isIOS
            ? CupertinoActivityIndicator(
                radius: 20,
                color: Theme.of(context).colorScheme.primary,
              )
            : LoadingAnimationWidget.staggeredDotsWave(
                color: Theme.of(context).colorScheme.primary,
                size: 42,
              ),
      ),
    );
  }

  SingleChildRenderObjectWidget _buildNumberOfResults() {
    return (numberOfResults != null && numberOfResults! != 0)
        ? Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 20),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '$numberOfResults ${LocaleKeys.results_lowercase.tr()}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ],
            ),
          )
        : const SizedBox();
  }

  Padding _buildDivider() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Divider(height: 3),
    );
  }

  Padding _buildSearchTypeChips() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 5),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: BlocBuilder<OpenLibrarySearchBloc, OpenLibrarySearchState>(
          builder: (context, state) {
            return Wrap(
              spacing: 8,
              children: [
                for (var i = 0; i < 4; i++)
                  OLSearchTypeChip(
                    searchType: OLSearchType.values[i],
                    activeSearchType: _getOLSearchTypeEnum(state),
                    onSelected: _changeSearchType,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Padding _buildSearchField(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, 10, 5),
      child: Row(
        children: [
          Expanded(
            child: BookTextField(
              controller: _searchController,
              keyboardType: TextInputType.name,
              maxLength: 99,
              autofocus: true,
              textInputAction: TextInputAction.search,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => _startNewSearch(),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            height: 48,
            child: ElevatedButton(
              onPressed: _startNewSearch,
              style: ElevatedButton.styleFrom(
                elevation: 0,
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(cornerRadius),
                ),
              ),
              child: Text(
                LocaleKeys.search.tr(),
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

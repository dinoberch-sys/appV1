import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

void main() {
  runApp(const RadonBoyApp());
}

class RadonBoyApp extends StatelessWidget {
  const RadonBoyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Radon Boy',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0A0A0A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFF4F4F0),
          surface: Color(0xFF121212),
          onSurface: Color(0xFFF4F4F0),
        ),
      ),
      home: const RadonBoyHome(),
    );
  }
}

class RadonBoyHome extends StatefulWidget {
  const RadonBoyHome({super.key});

  @override
  State<RadonBoyHome> createState() => _RadonBoyHomeState();
}

enum _AppLanguage { mn, en }

class _RadonBoyHomeState extends State<RadonBoyHome> {
  int _tab = 0;
  _AppLanguage _language = _AppLanguage.mn;
  bool _loading = false;
  String? _error;
  List<_Article> _articles = List<_Article>.from(_fallbackArticles);

  @override
  void initState() {
    super.initState();
    _loadScience(showLoading: false);
  }

  Future<void> _loadScience({bool showLoading = true}) async {
    setState(() {
      if (showLoading) _loading = true;
      _error = null;
    });

    final articles = <_Article>[];
    final failedSources = <String>[];

    try {
      final uri = Uri.https('science.nasa.gov', '/wp-json/wp/v2/posts', {
        'per_page': '5',
        '_embed': 'wp:featuredmedia',
        '_fields': 'date,date_gmt,link,title,excerpt,featured_image_url,_links,_embedded',
        'orderby': 'date',
        'order': 'desc',
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) {
        throw Exception('NASA Science feed returned ${response.statusCode}');
      }

      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! List<dynamic>) {
        throw const FormatException('NASA Science feed was not a list');
      }

      final posts = data.whereType<Map<String, dynamic>>().take(5).toList();
      for (var index = 0; index < posts.length; index += 3) {
        final articleResults = await Future.wait(
          posts.skip(index).take(3).map(_articleFromPost),
        );
        articles.addAll(articleResults.whereType<_Article>());
      }
    } on Exception {
      failedSources.add('NASA');
    }

    for (final feed in _partnerFeeds) {
      try {
        final response = await http
            .get(
              Uri.https('api.rss2json.com', '/v1/api.json', {
                'rss_url': feed.url,
              }),
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) {
          throw Exception('${feed.name} feed returned ${response.statusCode}');
        }

        final payload = jsonDecode(utf8.decode(response.bodyBytes));
        if (payload is! Map<String, dynamic> || payload['status'] != 'ok') {
          throw FormatException('${feed.name} feed response was invalid');
        }
        final items = payload['items'];
        if (items is! List<dynamic>) {
          throw FormatException('${feed.name} feed did not contain articles');
        }

        final articleResults = await Future.wait(
          items
              .whereType<Map<String, dynamic>>()
              .where((item) {
                final title = item['title'] as String? ?? '';
                final description = item['description'] as String? ?? '';
                return !title.contains('(Japanese Only)') &&
                    !description.contains('setTimeout');
              })
              .take(3)
              .map((item) => _articleFromFeedItem(item, feed.name)),
        );
        articles.addAll(articleResults.whereType<_Article>());
      } on Exception {
        failedSources.add(feed.name);
      }
    }

    if (articles.isEmpty) articles.addAll(_fallbackArticles);
    articles.sort((a, b) {
      final aDate = DateTime.tryParse(a.published) ?? DateTime(0);
      final bDate = DateTime.tryParse(b.published) ?? DateTime(0);
      return bDate.compareTo(aDate);
    });

    if (!mounted) return;
    setState(() {
      _articles = articles;
      _error = failedSources.isEmpty ? null : failedSources.join(', ');
      _loading = false;
    });
  }

  Future<_Article?> _articleFromPost(Map<String, dynamic> post) async {
    final title = _plainText(post['title']?['rendered'] as String? ?? '');
    final excerpt = _plainText(post['excerpt']?['rendered'] as String? ?? '');
    final embed = post['_embedded'] as Map<String, dynamic>?;
    final mediaList = embed?['wp:featuredmedia'] as List<dynamic>?;
    final media = mediaList?.whereType<Map<String, dynamic>>().firstOrNull;
    final mediaDetails = media?['media_details'] as Map<String, dynamic>?;
    final sizes = mediaDetails?['sizes'] as Map<String, dynamic>?;
    final fullSize = sizes?['full'] as Map<String, dynamic>?;
    final imageUrl =
        fullSize?['source_url'] as String? ??
        media?['source_url'] as String? ??
        post['featured_image_url'] as String?;
    final imageDescription = _plainText(media?['alt_text'] as String? ?? '');
    final url = post['link'] as String?;

    if (title.isEmpty || imageUrl == null || url == null) return null;

    final published = post['date_gmt'] as String? ?? post['date'] as String?;
    final summary = excerpt.isEmpty ? imageDescription : excerpt;
    final detail = _shortDetails(
      excerpt.isEmpty ? imageDescription : '$excerpt $imageDescription',
    );
    return _translateArticle(
      title: title,
      summary: summary,
      detail: detail,
      imageUrl: imageUrl,
      imageDescription: imageDescription,
      published: published ?? '',
      url: url,
      origin: 'NASA SCIENCE',
    );
  }

  Future<_Article?> _articleFromFeedItem(
    Map<String, dynamic> item,
    String origin,
  ) {
    final title = _plainText(item['title'] as String? ?? '');
    final description = item['description'] as String? ?? '';
    final summary = _plainText(description);
    final imageMatch = RegExp(
      r"""<img\b[^>]*\bsrc=["']([^"']+)["']""",
      caseSensitive: false,
    ).firstMatch(description);
    final imageUrl =
        imageMatch?.group(1) ?? (item['thumbnail'] as String?)?.trim();
    final imageDescription = _plainText(
      RegExp(
            r"""\balt=["']([^"']*)["']""",
            caseSensitive: false,
          ).firstMatch(description)?.group(1) ??
          '',
    );
    final url = item['link'] as String?;
    if (title.isEmpty || url == null || url.isEmpty) {
      return Future.value(null);
    }
    final feedImageUrl = imageUrl?.isEmpty == true ? null : imageUrl;
    final displayImageUrl = origin == 'ESA' && feedImageUrl != null
        ? Uri.https('images.weserv.nl', '/', {
            'url': feedImageUrl.replaceFirst(RegExp(r'^https?://'), ''),
          }).toString()
        : feedImageUrl;

    return _translateArticle(
      title: title.replaceFirst(RegExp(r'^\[release\]\s*'), ''),
      summary: summary,
      detail: _shortDetails(summary),
      imageUrl: displayImageUrl,
      imageDescription: imageDescription,
      published: item['pubDate'] as String? ?? '',
      url: url,
      origin: origin,
    );
  }

  Future<_Article> _translateArticle({
    required String title,
    required String summary,
    required String detail,
    required String? imageUrl,
    required String imageDescription,
    required String published,
    required String url,
    required String origin,
  }) async {
    final article = _Article(
      title: title,
      titleMn: title,
      summary: summary,
      summaryMn: summary,
      detail: detail,
      detailMn: detail,
      imageUrl: imageUrl,
      imageDescription: imageDescription,
      published: published,
      url: url,
      origin: origin,
    );
    try {
      final translated = await _translateStory([
        article.title,
        article.summary,
        article.detail,
      ]);
      if (translated.length != 3) {
        throw const FormatException('Translation returned incomplete fields');
      }
      return article.copyWith(
        titleMn: translated[0],
        summaryMn: translated[1],
        detailMn: translated[2],
      );
    } on Exception catch (_) {
      return article.copyWith(translationFailed: true);
    }
  }

  Future<List<String>> _translateStory(List<String> fields) async {
    final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
      'client': 'gtx',
      'sl': 'en',
      'tl': 'mn',
      'dt': 't',
      'q': fields.join('\n'),
    });
    final response = await http.get(uri).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw Exception('Translation returned ${response.statusCode}');
    }

    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! List<dynamic> || data.isEmpty || data.first is! List) {
      throw const FormatException('Translation response was invalid');
    }
    final segments = data.first as List<dynamic>;
    final translatedText = segments
        .whereType<List<dynamic>>()
        .where((segment) => segment.isNotEmpty && segment.first is String)
        .map((segment) => segment.first as String)
        .join();
    return translatedText.split('\n').map((field) => field.trim()).toList();
  }

  String _plainText(String html) {
    return html
        .replaceAll(
          RegExp(r'<(br|/p|/div|/li|/h[1-6])\b[^>]*>', caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&#8217;', '’')
        .replaceAll('&#8216;', '‘')
        .replaceAll('&#8220;', '“')
        .replaceAll('&#8221;', '”')
        .replaceAll('&hellip;', '…')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n\s*'), '\n')
        .trim();
  }

  String _shortDetails(String content) {
    if (content.isEmpty) return '';
    final sentences = RegExp(r'[^.!?]+(?:[.!?]+|$)')
        .allMatches(content)
        .map((match) => match.group(0)!.trim())
        .where((sentence) => sentence.isNotEmpty)
        .take(2)
        .join(' ');
    if (sentences.length <= 360) return sentences;
    return '${sentences.substring(0, 357).trimRight()}…';
  }

  Future<void> _openLink(String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open the source')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _ExplorePage(
        loading: _loading,
        error: _error,
        articles: _articles,
        onRefresh: _loadScience,
        onOpen: _openLink,
        language: _language,
      ),
      _ExperimentsPage(onOpen: _openLink, language: _language),
      _SourcesPage(onOpen: _openLink, language: _language),
    ];

    final safeTab = _tab < pages.length ? _tab : 0;
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 700;
    final isExtended = width >= 1000;
    final exploreLabel = _language == _AppLanguage.mn ? 'Нүүр' : 'Explore';
    final experimentsLabel = _language == _AppLanguage.mn ? 'Туршилт' : 'Lab';
    final sourcesLabel = _language == _AppLanguage.mn
        ? 'Эх сурвалж'
        : 'Sources';

    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      appBar: AppBar(
        backgroundColor: const Color(0xFF000000),
        surfaceTintColor: Colors.transparent,
        titleSpacing: 18,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: Color(0xFFFF3B30),
                shape: BoxShape.circle,
              ),
              child: SizedBox(width: 8, height: 8),
            ),
            SizedBox(width: 10),
            Text(
              'RADON BOY',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.5,
              ),
            ),
          ],
        ),
        actions: [
          Container(
            height: 34,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xFF202020),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _LanguageButton(
                  label: 'MN',
                  selected: _language == _AppLanguage.mn,
                  onTap: () => setState(() => _language = _AppLanguage.mn),
                ),
                _LanguageButton(
                  label: 'EN',
                  selected: _language == _AppLanguage.en,
                  onTap: () => setState(() => _language = _AppLanguage.en),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            tooltip: 'Refresh science feed',
            onPressed: _loadScience,
            icon: const Icon(Icons.refresh, color: Colors.white),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                image: DecorationImage(
                  image: AssetImage('assets/backgrounds/earth_aurora.jpg'),
                  fit: BoxFit.cover,
                ),
              ),
            ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.12, 0.34],
                  colors: [
                    Color(0xFF000000),
                    Color(0xE6000000),
                    Color(0x14000000),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              if (isWide)
                NavigationRail(
                  backgroundColor: const Color(0xB8101010),
                  selectedIndex: safeTab,
                  extended: isExtended,
                  labelType: isExtended ? null : NavigationRailLabelType.all,
                  onDestinationSelected: (value) =>
                      setState(() => _tab = value),
                  destinations: [
                    NavigationRailDestination(
                      icon: const Icon(Icons.explore_outlined),
                      selectedIcon: const Icon(Icons.explore),
                      label: Text(exploreLabel),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.science_outlined),
                      selectedIcon: const Icon(Icons.science),
                      label: Text(experimentsLabel),
                    ),
                    NavigationRailDestination(
                      icon: const Icon(Icons.public_outlined),
                      selectedIcon: const Icon(Icons.public),
                      label: Text(sourcesLabel),
                    ),
                  ],
                ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: pages[safeTab],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : NavigationBar(
              height: 72,
              selectedIndex: safeTab,
              backgroundColor: const Color(0xB8101010),
              indicatorColor: const Color(0xFF303030),
              onDestinationSelected: (value) => setState(() => _tab = value),
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.explore_outlined),
                  selectedIcon: const Icon(Icons.explore),
                  label: exploreLabel,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.science_outlined),
                  selectedIcon: const Icon(Icons.science),
                  label: experimentsLabel,
                ),
                NavigationDestination(
                  icon: const Icon(Icons.public_outlined),
                  selectedIcon: const Icon(Icons.public),
                  label: sourcesLabel,
                ),
              ],
            ),
    );
  }
}

class _LanguageButton extends StatelessWidget {
  const _LanguageButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 28,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF0EFEA) : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFF111111) : const Color(0xFF9A9A9A),
            fontSize: 11,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}

class _ExplorePage extends StatelessWidget {
  const _ExplorePage({
    required this.loading,
    required this.error,
    required this.articles,
    required this.onRefresh,
    required this.onOpen,
    required this.language,
  });

  final bool loading;
  final String? error;
  final List<_Article> articles;
  final VoidCallback onRefresh;
  final ValueChanged<String> onOpen;
  final _AppLanguage language;

  @override
  Widget build(BuildContext context) {
    final videoHeight = (MediaQuery.sizeOf(context).height * 0.48).clamp(
      240.0,
      500.0,
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      children: [
        Text(
          language == _AppLanguage.mn
              ? 'ШИНЖЛЭХ УХААНЫ СҮҮЛИЙН МЭДЭЭ'
              : 'LATEST SCIENCE NEWS',
          style: TextStyle(
            color: Color(0xFF9A9A9A),
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          language == _AppLanguage.mn
              ? 'Нотлох баримтаар\nдэлхийг ойлго.'
              : 'Understand the world\nthrough evidence.',
          style: TextStyle(
            fontFamily: 'Georgia',
            fontSize: 31,
            height: 1.08,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 132,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: const [
              _LiveStory(
                name: 'NASA',
                url: 'https://science.nasa.gov/news/',
                icon: Icons.public,
                logoAsset: 'assets/logos/nasa.png',
                isLive: true,
              ),
              _LiveStory(
                name: 'ESA',
                url: 'https://www.esa.int/Newsroom',
                icon: Icons.satellite_alt,
                logoAsset: 'assets/logos/esa-original.png',
                isLive: false,
              ),
              _LiveStory(
                name: 'CERN',
                url: 'https://home.cern/news',
                icon: Icons.scatter_plot,
                logoAsset: 'assets/logos/cern.png',
                isLive: false,
              ),
              _LiveStory(
                name: 'JAXA',
                url: 'https://global.jaxa.jp/press/',
                icon: Icons.rocket_launch,
                logoAsset: 'assets/logos/jaxa-original.png',
                isLive: false,
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0x660D0D0D),
            border: Border.all(color: const Color(0xFF383838)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(3, 2, 3, 10),
                child: Text(
                  language == _AppLanguage.mn
                      ? 'СОНИРХОЛТОЙ БИЧЛЭГҮҮД'
                      : 'INTERESTING VIDEOS',
                  style: const TextStyle(
                    color: Color(0xFFE7E7E7),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.3,
                  ),
                ),
              ),
              _ScienceVideoPlaylist(height: videoHeight, language: language),
            ],
          ),
        ),
        const SizedBox(height: 32),
        Text(
          language == _AppLanguage.mn
              ? 'ШИНЖЛЭХ УХААНЫ НИЙТЛЭЛҮҮД'
              : 'SCIENCE ARTICLES',
          style: const TextStyle(
            color: Color(0xFFE7E7E7),
            fontSize: 20,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.6,
          ),
        ),
        const SizedBox(height: 18),
        if (error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF171717),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              language == _AppLanguage.mn
                  ? '$error эх сурвалжийн мэдээ ачаалсангүй. Бусад боломжтой мэдээг харуулж байна.'
                  : 'Could not load news from $error. Showing the other available stories.',
              style: const TextStyle(color: Color(0xFFBDBDBD), fontSize: 12),
            ),
          ),
        if (loading)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(color: Colors.white),
            ),
          )
        else
          for (final article in articles)
            _ArticleCard(article: article, onOpen: onOpen, language: language),
      ],
    );
  }
}

class _LiveStory extends StatelessWidget {
  const _LiveStory({
    required this.name,
    required this.url,
    required this.icon,
    this.logoAsset,
    this.isLive = false,
  });

  final String name;
  final String url;
  final IconData icon;
  final String? logoAsset;
  final bool isLive;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(44),
        onTap: () =>
            launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
        child: SizedBox(
          width: 104,
          child: Column(
            children: [
              Container(
                width: 90,
                height: 90,
                padding: const EdgeInsets.all(3),
                decoration: isLive
                    ? const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [Color(0xFFFF3B30), Color(0xFFB00020)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      )
                    : BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF2A2A2A),
                        border: Border.all(
                          color: const Color(0xFF5A5A5A),
                          width: 1,
                        ),
                      ),
                child: Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFF121212),
                    shape: BoxShape.circle,
                  ),
                  padding: const EdgeInsets.all(10),
                  child: ClipOval(
                    child: logoAsset == null
                        ? Icon(icon, size: 36, color: Colors.white)
                        : Image.asset(
                            logoAsset!,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) =>
                                Icon(icon, size: 36, color: Colors.white),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                name,
                style: const TextStyle(
                  color: Color(0xFFE7E7E7),
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
              if (isLive) ...[
                const SizedBox(height: 2),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.only(right: 4),
                      decoration: const BoxDecoration(
                        color: Color(0xFFFF3B30),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const Text(
                      'LIVE',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ExperimentsPage extends StatelessWidget {
  const _ExperimentsPage({required this.onOpen, required this.language});
  final ValueChanged<String> onOpen;
  final _AppLanguage language;

  @override
  Widget build(BuildContext context) {
    final experiments = [
      _Experiment(
        '01',
        'Seed + light',
        'Do seeds germinate differently under light and darkness?',
        ['Clear cups', 'Seeds', 'Cotton', 'Water'],
        'Observe daily for 7 days. Keep every variable equal except light. Never eat or taste any sample.',
      ),
      _Experiment(
        '02',
        'Cloud in a jar',
        'Create a simple model of cloud formation.',
        ['Jar', 'Warm water', 'Ice', 'Matches: adult use only'],
        'An adult must handle the match. Observe condensation safely with gloves and eye protection.',
      ),
      _Experiment(
        '03',
        'Salt water density',
        'Compare how density changes when salt is added.',
        ['Two clear cups', 'Water', 'Salt', 'Egg'],
        'Use fresh and strong salt water. Wash hands after handling the materials.',
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      children: [
        Text(
          language == _AppLanguage.mn ? 'ГЭРИЙН ЛАБОРАТОРИ' : 'HOME LAB',
          style: TextStyle(
            color: Color(0xFF9A9A9A),
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          language == _AppLanguage.mn
              ? 'Нэг хэмжигдэхүүн турша.'
              : 'Test one variable.',
          style: TextStyle(fontFamily: 'Georgia', fontSize: 31, height: 1.08),
        ),
        const SizedBox(height: 18),
        for (final experiment in experiments)
          _ExperimentCard(experiment: experiment, onOpen: onOpen),
      ],
    );
  }
}

class _SourcesPage extends StatelessWidget {
  const _SourcesPage({required this.onOpen, required this.language});
  final ValueChanged<String> onOpen;
  final _AppLanguage language;

  @override
  Widget build(BuildContext context) {
    final sources = [
      _SourceItem(
        'NASA',
        'National Aeronautics and Space Administration',
        'Space, astronomy, Earth science and mission data.',
        'https://science.nasa.gov/',
        Icons.auto_awesome,
      ),
      _SourceItem(
        'ESA',
        'European Space Agency',
        'European space missions and scientific publications.',
        'https://www.esa.int/Newsroom',
        Icons.travel_explore,
      ),
      _SourceItem(
        'JAXA',
        'Japan Aerospace Exploration Agency',
        'Earth observation and space exploration.',
        'https://global.jaxa.jp/press/',
        Icons.rocket,
      ),
      _SourceItem(
        'CERN',
        'European Organization for Nuclear Research',
        'Particle physics and open scientific research.',
        'https://home.cern/news',
        Icons.hub,
      ),
      _SourceItem(
        'Europe PMC',
        'Life sciences literature',
        'Peer-reviewed articles and research abstracts.',
        'https://europepmc.org/',
        Icons.menu_book,
      ),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
      children: [
        Text(
          language == _AppLanguage.mn ? 'АНХНЫ ЭХ СУРВАЛЖ' : 'PRIMARY SOURCES',
          style: TextStyle(
            color: Color(0xFF9A9A9A),
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.8,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          language == _AppLanguage.mn
              ? 'Нотлох баримт руу оч.'
              : 'Go to the evidence.',
          style: TextStyle(fontFamily: 'Georgia', fontSize: 31, height: 1.08),
        ),
        const SizedBox(height: 18),
        for (final source in sources) _SourceCard(item: source, onOpen: onOpen),
        const SizedBox(height: 10),
        const Text(
          'Radon Boy does not promise predictions or medical advice. Every claim should be checked against a primary source.',
          style: TextStyle(color: Color(0xFF777777), fontSize: 12, height: 1.5),
        ),
      ],
    );
  }
}

class _ArticleCard extends StatefulWidget {
  const _ArticleCard({
    required this.article,
    required this.onOpen,
    required this.language,
  });

  final _Article article;
  final ValueChanged<String> onOpen;
  final _AppLanguage language;

  @override
  State<_ArticleCard> createState() => _ArticleCardState();
}

class _ArticleCardState extends State<_ArticleCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final article = widget.article;
    final isMongolian = widget.language == _AppLanguage.mn;
    final title = isMongolian ? article.titleMn : article.title;
    final summary = isMongolian ? article.summaryMn : article.summary;
    final detail = isMongolian ? article.detailMn : article.detail;
    final published = DateTime.tryParse(article.published)?.toLocal();
    final origin = article.origin == 'NASA SCIENCE' && isMongolian
        ? 'НАСА · ШИНЖЛЭХ УХААН'
        : article.origin;
    final imageUrl = article.imageUrl;
    final imageHeight = imageUrl == null
        ? 132.0
        : MediaQuery.sizeOf(context).width >= 700
        ? 280.0
        : 210.0;
    final logoAsset = switch (article.origin.toUpperCase()) {
      'ESA' => 'assets/logos/esa-original.png',
      'JAXA' => 'assets/logos/jaxa-original.png',
      'CERN' => 'assets/logos/cern.png',
      _ => 'assets/logos/nasa.png',
    };

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: const Color(0xD9151515),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF242424)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: imageHeight,
            width: double.infinity,
            child: imageUrl == null
                ? ColoredBox(
                    color: const Color(0xFF171717),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Image.asset(
                            logoAsset,
                            width: 76,
                            height: 76,
                            fit: BoxFit.contain,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            isMongolian
                                ? 'Эх сурвалж зураг хавсаргаагүй'
                                : 'No image provided by the source feed',
                            style: const TextStyle(
                              color: Color(0xFFAAAAAA),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    semanticLabel: article.imageDescription,
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return const ColoredBox(
                        color: Color(0xFF171717),
                        child: Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        ),
                      );
                    },
                    errorBuilder: (context, error, stackTrace) => ColoredBox(
                      color: const Color(0xFF171717),
                      child: Center(
                        child: Text(
                          isMongolian
                              ? 'Зургийг ачаалж чадсангүй'
                              : 'Image unavailable',
                          style: const TextStyle(
                            color: Color(0xFFAAAAAA),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        published == null
                            ? origin
                            : '$origin · ${published.year}.${published.month.toString().padLeft(2, '0')}.${published.day.toString().padLeft(2, '0')}',
                        style: const TextStyle(
                          color: Color(0xFF9A9A9A),
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: _expanded
                          ? (isMongolian ? 'Хураах' : 'Show less')
                          : (isMongolian
                                ? 'Товч мэдээлэл харах'
                                : 'Show key details'),
                      onPressed: () => setState(() => _expanded = !_expanded),
                      icon: Icon(
                        _expanded ? Icons.close : Icons.more_horiz,
                        color: const Color(0xFFE7E7E7),
                      ),
                    ),
                  ],
                ),
                Text(
                  title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Georgia',
                    fontSize: 19,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFBCBCBC),
                    fontSize: 13,
                    height: 1.42,
                  ),
                ),
                if (article.translationFailed && isMongolian) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Монгол орчуулга түр боломжгүй тул эх текстийг харуулж байна.',
                    style: TextStyle(color: Color(0xFFFFCC80), fontSize: 11),
                  ),
                ],
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeInOut,
                  child: _expanded
                      ? Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFF202020),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              detail.isEmpty
                                  ? (isMongolian
                                        ? 'Энэ мэдээний нэмэлт тайлбар эх сурвалж дээр бий.'
                                        : 'Read the original story for more details.')
                                  : detail,
                              style: const TextStyle(
                                color: Color(0xFFE0E0E0),
                                fontSize: 13,
                                height: 1.45,
                              ),
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => widget.onOpen(article.url),
                  icon: const Icon(Icons.north_east, size: 16),
                  label: Text(
                    isMongolian ? 'Илүү ихийг мэдэх' : 'Read the full story',
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({required this.item, required this.onOpen});
  final _SourceItem item;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: const Color(0xD9151515),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => onOpen(item.url),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: Color(0xFF292929),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(item.icon, size: 21),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFAAAAAA),
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.north_east, size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExperimentCard extends StatelessWidget {
  const _ExperimentCard({required this.experiment, required this.onOpen});
  final _Experiment experiment;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF0EFEA),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'EXP. ${experiment.number}',
            style: const TextStyle(
              color: Color(0xFF777777),
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            experiment.title,
            style: const TextStyle(
              color: Color(0xFF111111),
              fontFamily: 'Georgia',
              fontSize: 21,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            experiment.question,
            style: const TextStyle(
              color: Color(0xFF343434),
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: experiment.materials
                .map(
                  (item) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE2E1DB),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      item,
                      style: const TextStyle(
                        color: Color(0xFF555555),
                        fontSize: 11,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 12),
          Text(
            experiment.safety,
            style: const TextStyle(
              color: Color(0xFF777777),
              fontSize: 11,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () => onOpen('https://science.nasa.gov/learn/'),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'NASA LAB GUIDANCE',
                  style: TextStyle(
                    color: Color(0xFF111111),
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(width: 6),
                Icon(Icons.north_east, size: 14, color: Color(0xFF111111)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Article {
  const _Article({
    required this.title,
    required this.titleMn,
    required this.summary,
    required this.summaryMn,
    required this.detail,
    required this.detailMn,
    required this.imageUrl,
    required this.imageDescription,
    required this.published,
    required this.url,
    required this.origin,
    this.translationFailed = false,
  });

  final String title;
  final String titleMn;
  final String summary;
  final String summaryMn;
  final String detail;
  final String detailMn;
  final String? imageUrl;
  final String imageDescription;
  final String published;
  final String url;
  final String origin;
  final bool translationFailed;

  _Article copyWith({
    String? titleMn,
    String? summaryMn,
    String? detailMn,
    bool? translationFailed,
  }) {
    return _Article(
      title: title,
      titleMn: titleMn ?? this.titleMn,
      summary: summary,
      summaryMn: summaryMn ?? this.summaryMn,
      detail: detail,
      detailMn: detailMn ?? this.detailMn,
      imageUrl: imageUrl,
      imageDescription: imageDescription,
      published: published,
      url: url,
      origin: origin,
      translationFailed: translationFailed ?? this.translationFailed,
    );
  }
}

class _SourceItem {
  const _SourceItem(
    this.name,
    this.description,
    this.detail,
    this.url,
    this.icon,
  );
  final String name;
  final String description;
  final String detail;
  final String url;
  final IconData icon;
}

class _PartnerFeed {
  const _PartnerFeed(this.name, this.url);

  final String name;
  final String url;
}

class _ScienceVideoClip {
  const _ScienceVideoClip(this.nasaId);

  final String nasaId;
}

class _ScienceVideoTopic {
  const _ScienceVideoTopic(this.query, this.keywords);

  final String query;
  final List<String> keywords;

  bool matches(String text) => keywords.any(text.contains);
}

const _scienceVideoTopics = <_ScienceVideoTopic>[
  _ScienceVideoTopic('cloud chamber', ['cloud chamber', 'cloud-chamber']),
  _ScienceVideoTopic('nuclear reactor', ['reactor', 'nuclear energy']),
  _ScienceVideoTopic('astrophotography', [
    'astrophotography',
    'night sky',
    'space photography',
    'telescope',
    'nebula',
    'galaxy',
  ]),
  _ScienceVideoTopic('lunar eclipse', ['lunar eclipse', 'eclipse of the moon']),
  _ScienceVideoTopic('solar eclipse', ['solar eclipse', 'eclipse of the sun']),
  _ScienceVideoTopic('aurora', ['aurora', 'northern lights', 'steve']),
  _ScienceVideoTopic('nebula telescope', [
    'nebula',
    'star formation',
    'telescope',
  ]),
  _ScienceVideoTopic('black hole', ['black hole', 'event horizon']),
  _ScienceVideoTopic('exoplanet', [
    'exoplanet',
    'extrasolar planet',
    'planet transit',
  ]),
  _ScienceVideoTopic('particle physics', [
    'particle',
    'cosmic ray',
    'antimatter',
    'collider',
    'high energy physics',
  ]),
  _ScienceVideoTopic('solar flare', [
    'solar flare',
    'coronal mass ejection',
    'solar eruption',
  ]),
  _ScienceVideoTopic('meteor shower', ['meteor', 'meteoroid']),
  _ScienceVideoTopic('space station Earth', [
    'space station',
    'international space station',
    'earth from space',
    'earth at night',
  ]),
];

const _previouslyUsedScienceVideoIds = <String>{
  'GSFC_20160624_SDO_m12292_DoubleEclipse',
  'GSFC_20160624_STEREO_m12292_Image',
  'GSFC_20180314_Aurora_m12865_Steve',
};

const _verifiedScienceSoundClips = <_ScienceVideoClip>[
  _ScienceVideoClip('JPL-20210222-M2020f-0003a-M2020_Audio_A_002'),
  _ScienceVideoClip('JPL-20210222-M2020f-0003b-M2020_Audio_B_002'),
];

const _scienceVideoHistoryKey = 'science_video_seen_ids_v1';
const _maximumScienceVideoPage = 10;

class _ScienceVideoPlaylist extends StatefulWidget {
  const _ScienceVideoPlaylist({required this.height, required this.language});

  final double height;
  final _AppLanguage language;

  @override
  State<_ScienceVideoPlaylist> createState() => _ScienceVideoPlaylistState();
}

class _ScienceVideoPlaylistState extends State<_ScienceVideoPlaylist>
    with AutomaticKeepAliveClientMixin {
  final List<_ScienceVideoClip> _queue = [];
  final Set<String> _queuedVideoIds = {};
  final Set<String> _seenVideoIds = {..._previouslyUsedScienceVideoIds};
  VideoPlayerController? _controller;
  SharedPreferences? _preferences;
  Future<void>? _candidateLoad;
  String? _error;
  int _nextPage = 1;
  bool _isAdvancing = false;
  bool _lastSearchFailed = false;
  bool _historyWarning = false;
  bool _soundEnabled = false;
  bool _audioError = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _startPlaylist();
  }

  Future<void> _startPlaylist() async {
    try {
      _preferences = await SharedPreferences.getInstance();
      _seenVideoIds.addAll(
        _preferences!.getStringList(_scienceVideoHistoryKey) ?? const [],
      );
      for (final clip in _verifiedScienceSoundClips) {
        if (!_seenVideoIds.contains(clip.nasaId) &&
            _queuedVideoIds.add(clip.nasaId)) {
          _queue.add(clip);
        }
      }
      await _loadMoreCandidates();
      await _advanceToNextClip();
    } on Exception catch (error) {
      debugPrint('Science video playlist could not start: $error');
      if (mounted) setState(() => _error = 'unavailable');
    }
  }

  Future<void> _loadMoreCandidates() {
    final inProgress = _candidateLoad;
    if (inProgress != null) return inProgress;
    if (_nextPage > _maximumScienceVideoPage) {
      return Future<void>.value();
    }

    final page = _nextPage++;
    late final Future<void> request;
    request = _searchScienceVideos(page).whenComplete(() {
      if (identical(_candidateLoad, request)) _candidateLoad = null;
    });
    _candidateLoad = request;
    return request;
  }

  Future<void> _searchScienceVideos(int page) async {
    final batches = await Future.wait(
      _scienceVideoTopics.map((topic) => _searchTopic(topic, page)),
    );
    _lastSearchFailed = batches.every((batch) => batch.failed);

    final candidates = <_ScienceVideoClip>[];
    for (final batch in batches) {
      candidates.addAll(batch.clips);
    }

    final date = DateTime.now();
    candidates.shuffle(
      math.Random(date.year * 10000 + date.month * 100 + date.day + page),
    );
    for (final candidate in candidates) {
      if (_seenVideoIds.contains(candidate.nasaId) ||
          !_queuedVideoIds.add(candidate.nasaId)) {
        continue;
      }
      _queue.add(candidate);
    }
  }

  Future<_ScienceVideoSearchBatch> _searchTopic(
    _ScienceVideoTopic topic,
    int page,
  ) async {
    try {
      final uri = Uri.https('images-api.nasa.gov', '/search', {
        'q': topic.query,
        'media_type': 'video',
        'page_size': '12',
        'page': '$page',
      });
      final response = await http.get(uri).timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) {
        throw http.ClientException(
          'NASA video search returned ${response.statusCode}',
          uri,
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Unexpected NASA video search response');
      }
      final collection = decoded['collection'];
      if (collection is! Map<String, dynamic>) {
        throw const FormatException('NASA video search has no collection');
      }
      final items = collection['items'];
      if (items is! List) {
        throw const FormatException('NASA video search has no results list');
      }

      final clips = <_ScienceVideoClip>[];
      for (final item in items) {
        if (item is! Map<String, dynamic>) continue;
        final rawData = item['data'];
        if (rawData is! List || rawData.isEmpty) continue;
        final data = rawData.first;
        if (data is! Map<String, dynamic>) continue;
        final id = data['nasa_id'];
        if (id is! String || id.isEmpty) continue;

        final title = data['title'] is String ? data['title'] as String : '';
        final description = data['description'] is String
            ? data['description'] as String
            : '';
        final searchableText = '$title $description'.toLowerCase();
        if (!topic.matches(searchableText) ||
            _isPresenterFocusedVideo(searchableText)) {
          continue;
        }
        clips.add(_ScienceVideoClip(id));
      }
      return _ScienceVideoSearchBatch(clips, failed: false);
    } on Exception catch (error) {
      debugPrint('NASA ${topic.query} video search failed: $error');
      return const _ScienceVideoSearchBatch([], failed: true);
    }
  }

  bool _isPresenterFocusedVideo(String text) {
    const excludedPhrases = [
      'interview',
      'ask an expert',
      'ask nasa',
      'we asked',
      'science live',
      'press conference',
      'briefing',
      'podcast',
      'webinar',
      'roundtable',
      'q&a',
      'q and a',
      'this week @nasa',
      'official nasa broadcast',
      'conversation with',
      'talks with',
      "what's up",
      'skywatching tips',
      'behind the spacecraft',
      'astronauts share',
      'tips for viewing',
      'explained by',
      'hosted by',
    ];
    return excludedPhrases.any(text.contains);
  }

  Future<String> _resolveVideoUrl(_ScienceVideoClip clip) async {
    final uri = Uri.https('images-api.nasa.gov', '/asset/${clip.nasaId}');
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw http.ClientException(
        'NASA video asset returned ${response.statusCode}',
        uri,
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Unexpected NASA video asset response');
    }
    final collection = decoded['collection'];
    if (collection is! Map<String, dynamic>) {
      throw const FormatException('NASA video asset has no collection');
    }
    final items = collection['items'];
    if (items is! List) {
      throw const FormatException('NASA video asset has no files list');
    }

    final urls = <String>[];
    for (final item in items) {
      if (item is Map<String, dynamic> && item['href'] is String) {
        final href = item['href'] as String;
        if (href.toLowerCase().endsWith('.mp4')) urls.add(href);
      }
    }
    String? selectedUrl;
    for (final suffix in ['~medium.mp4', '~mobile.mp4', '~large.mp4', '.mp4']) {
      for (final url in urls) {
        if (url.endsWith(suffix)) {
          selectedUrl = url;
          break;
        }
      }
      if (selectedUrl != null) break;
    }
    if (selectedUrl == null) {
      throw const FormatException('NASA video has no playable MP4 rendition');
    }
    return Uri.parse(selectedUrl).replace(scheme: 'https').toString();
  }

  Future<void> _advanceToNextClip() async {
    if (_isAdvancing || !mounted) return;
    _isAdvancing = true;
    try {
      while (mounted) {
        if (_queue.isEmpty) {
          if (_nextPage > _maximumScienceVideoPage && _candidateLoad == null) {
            if (mounted) {
              setState(() {
                _error = _lastSearchFailed ? 'unavailable' : 'empty';
              });
            }
            return;
          }
          await _loadMoreCandidates();
          if (_queue.isEmpty && _lastSearchFailed) {
            if (mounted) setState(() => _error = 'unavailable');
            return;
          }
          if (_queue.isEmpty) continue;
        }

        final clip = _queue.removeAt(0);
        if (_seenVideoIds.contains(clip.nasaId)) continue;

        VideoPlayerController? nextController;
        try {
          final url = await _resolveVideoUrl(clip);
          nextController = VideoPlayerController.networkUrl(
            Uri.parse(url),
            videoPlayerOptions: VideoPlayerOptions(
              mixWithOthers: true,
              webOptions: VideoPlayerWebOptions(
                allowContextMenu: false,
                allowRemotePlayback: false,
              ),
            ),
          );
          await nextController.initialize();
          await nextController.setVolume(_soundEnabled ? 1 : 0);
          await nextController.setLooping(false);
          if (!mounted) {
            await nextController.dispose();
            return;
          }
          await nextController.play();
          if (!mounted) {
            await nextController.dispose();
            return;
          }

          nextController.addListener(_handleVideoChanged);
          final previousController = _controller;
          setState(() {
            _controller = nextController;
            _error = null;
            _audioError = false;
          });
          if (previousController != null) {
            previousController.removeListener(_handleVideoChanged);
            await previousController.dispose();
          }
          await _rememberVideo(clip.nasaId);
          if (_queue.length <= 2) unawaited(_loadMoreCandidates());
          return;
        } on Exception catch (error) {
          debugPrint('NASA video ${clip.nasaId} could not play: $error');
          if (nextController != null) {
            nextController.removeListener(_handleVideoChanged);
            await nextController.dispose();
          }
        }
      }
    } finally {
      _isAdvancing = false;
    }
  }

  Future<void> _rememberVideo(String nasaId) async {
    _seenVideoIds.add(nasaId);
    try {
      await _preferences?.setStringList(
        _scienceVideoHistoryKey,
        _seenVideoIds.toList(),
      );
    } on Exception catch (error) {
      debugPrint('Science video history could not be saved: $error');
      if (mounted) setState(() => _historyWarning = true);
    }
  }

  void _handleVideoChanged() {
    if (_controller?.value.isCompleted ?? false) {
      unawaited(_advanceToNextClip());
    }
  }

  Future<void> _toggleSound() async {
    final controller = _controller;
    if (controller == null) return;

    final soundEnabled = !_soundEnabled;
    try {
      await controller.setVolume(soundEnabled ? 1 : 0);
      if (mounted) {
        setState(() {
          _soundEnabled = soundEnabled;
          _audioError = false;
        });
      }
    } on Exception catch (error) {
      debugPrint('Science video audio could not be changed: $error');
      if (mounted) setState(() => _audioError = true);
    }
  }

  @override
  void dispose() {
    _controller
      ?..removeListener(_handleVideoChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final controller = _controller;
    final initialized = controller?.value.isInitialized ?? false;
    final videoSize = initialized ? controller!.value.size : Size.zero;
    final loadingMessage = _error == 'unavailable'
        ? (widget.language == _AppLanguage.mn
              ? 'Шинжлэх ухааны бичлэг ачаалж чадсангүй. Интернэт холболтоо шалгана уу.'
              : 'Science videos are unavailable. Check your internet connection.')
        : (widget.language == _AppLanguage.mn
              ? 'Одоогоор шинэ бичлэг олдсонгүй'
              : 'No new footage is available right now');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            height: widget.height,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (initialized)
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: videoSize.width,
                      height: videoSize.height,
                      child: VideoPlayer(controller!),
                    ),
                  )
                else
                  ColoredBox(
                    color: const Color(0xFF101010),
                    child: Center(
                      child: _error == null
                          ? const CircularProgressIndicator(color: Colors.white)
                          : Text(
                              loadingMessage,
                              style: const TextStyle(
                                color: Color(0xFFBDBDBD),
                                fontSize: 13,
                              ),
                            ),
                    ),
                  ),
                if (initialized && _historyWarning)
                  Positioned(
                    right: 14,
                    bottom: 14,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xB8000000),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 7,
                        ),
                        child: Text(
                          widget.language == _AppLanguage.mn
                              ? 'ҮЗСЭН ТҮҮХ ХАДГАЛАГДСАНГҮЙ'
                              : 'WATCH HISTORY NOT SAVED',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  left: 14,
                  bottom: 14,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xB8000000),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7,
                      ),
                      child: Text(
                        'NASA · '
                        '${widget.language == _AppLanguage.mn ? 'ШИНЖЛЭХ УХААНЫ ДҮРС' : 'SCIENCE FOOTAGE'}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (initialized) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: true,
              label: _soundEnabled
                  ? (widget.language == _AppLanguage.mn
                        ? 'Дууг унтраах'
                        : 'Turn sound off')
                  : (widget.language == _AppLanguage.mn
                        ? 'Дууг асаах'
                        : 'Turn sound on'),
              child: Material(
                color: const Color(0xFF171717),
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  onTap: () => unawaited(_toggleSound()),
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _soundEnabled ? Icons.volume_up : Icons.volume_off,
                          color: _soundEnabled
                              ? const Color(0xFFF4F4F0)
                              : const Color(0xFFAAAAAA),
                          size: 17,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          widget.language == _AppLanguage.mn
                              ? (_soundEnabled ? 'ДУУТАЙ' : 'ДУУГҮЙ')
                              : (_soundEnabled ? 'SOUND ON' : 'MUTED'),
                          style: const TextStyle(
                            color: Color(0xFFE7E7E7),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_audioError)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                widget.language == _AppLanguage.mn
                    ? 'Энэ бичлэгийн дууг өөрчилж чадсангүй.'
                    : 'Could not change this video’s audio.',
                style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 11),
              ),
            ),
        ],
      ],
    );
  }
}

class _ScienceVideoSearchBatch {
  const _ScienceVideoSearchBatch(this.clips, {required this.failed});

  final List<_ScienceVideoClip> clips;
  final bool failed;
}

const _partnerFeeds = <_PartnerFeed>[
  _PartnerFeed('ESA', 'https://www.esa.int/rssfeed/TopNews'),
  _PartnerFeed('JAXA', 'https://global.jaxa.jp/rss/press.rdf'),
];

class _Experiment {
  const _Experiment(
    this.number,
    this.title,
    this.question,
    this.materials,
    this.safety,
  );
  final String number;
  final String title;
  final String question;
  final List<String> materials;
  final String safety;
}

const _fallbackArticles = <_Article>[
  _Article(
    title: 'Aqua Satellite Eyes Punjab Fires',
    titleMn: 'Aqua хиймэл дагуул Пенжабын түймрийг ажиглав',
    summary: 'The satellite’s changing orbit provided an unusual view of late-afternoon crop fires in northern India.',
    summaryMn: 'Хиймэл дагуулын тойрог замын өөрчлөлт Хойд Энэтхэгт тариалангийн талбай шатаж буйг ер бусын өнцгөөс харуулжээ.',
    detail: 'Satellite images help researchers observe fires and changes in land use.',
    detailMn: 'Хиймэл дагуулын зураглал нь түймэр болон газар ашиглалтын өөрчлөлтийг ажиглахад тусалдаг.',
    imageUrl: 'https://assets.science.nasa.gov/dynamicimage/assets/science/esd/eo/images/iotd/2026/aqua-satellite-eyes-punjab-fires/indiacropburning_amo_20261108_th.jpg?w=1440&h=960&fit=clip',
    imageDescription: 'Smoke from crop fires over the agricultural landscape of northern India.',
    published: '2026-12-16T05:01:00',
    url: 'https://science.nasa.gov/earth/earth-observatory/aqua-satellite-eyes-punjab-fires/',
    origin: 'NASA SCIENCE',
  ),
  _Article(
    title: 'Hubble Reveals the Darker Side of Star Formation',
    titleMn: 'Хаббл од үүсэх бүсийн өөр талыг илрүүлэв',
    summary: 'This Hubble image features a rarely seen site of star formation, the Coalsack Nebula.',
    summaryMn: 'Хабблын энэ зурагт од ховорхон үүсдэг Нүүрсний уут мананцар харагдана.',
    detail: 'The image shows dense clouds of gas and dust where stars form.',
    detailMn: 'Зурагт одод үүсдэг нягт хий, тоосон үүлсийг харуулжээ.',
    imageUrl: 'https://assets.science.nasa.gov/dynamicimage/assets/science/missions/hubble/nebulae/absorption/Hubble_NorthernCoalsack_potm2612a.jpg?w=3943&h=3801&fit=clip',
    imageDescription: 'Dense clouds of gas and dust in the Coalsack Nebula.',
    published: '2026-12-15T13:25:33',
    url: 'https://science.nasa.gov/missions/hubble/hubble-reveals-the-darker-side-of-star-formation/',
    origin: 'NASA SCIENCE',
  ),
  _Article(
    title: 'Many Shades of Lake Magadi',
    titleMn: 'Магади нуурын олон өнгө',
    summary: 'The hypersaline lake in southern Kenya displays various pinks, greens, and reds.',
    summaryMn: 'Кенийн өмнөд хэсэгт орших давс ихтэй нуур ягаан, ногоон, улаан өнгөөр алаглана.',
    detail:
        'Satellite imagery captures the changing colors across the lakebed.',
    detailMn:
        'Хиймэл дагуулын зурагт нуурын ёроолын өнгөний ялгаа тод харагдана.',
    imageUrl: 'https://assets.science.nasa.gov/dynamicimage/assets/science/esd/eo/images/iotd/2026/many-shades-of-lake-magadi/lakemagadi_oli2_20261213_th.jpg?w=1440&h=960&fit=clip',
    imageDescription:
        'Pink, white, and green portions of Lake Magadi in Kenya.',
    published: '2026-12-15T05:01:00',
    url: 'https://science.nasa.gov/earth/earth-observatory/many-shades-of-lake-magadi/',
    origin: 'NASA SCIENCE',
  ),
];

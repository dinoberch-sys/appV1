import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'phone_frame.dart';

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
      home: const PhoneFrame(child: RadonBoyHome()),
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

    try {
      final uri = Uri.parse(
        'https://www.ebi.ac.uk/europepmc/webservices/rest/search'
        '?query=(physics%20OR%20space%20OR%20biology)&format=json&pageSize=8',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) {
        throw Exception('Science feed returned ${response.statusCode}');
      }

      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final resultList = data['resultList']?['result'] as List<dynamic>?;
      final articles = (resultList ?? []).map((item) {
        final map = item as Map<String, dynamic>;
        final title = (map['title'] as String? ?? 'Untitled study').trim();
        final journal = (map['journalTitle'] as String? ?? 'Scientific journal')
            .trim();
        final year = (map['pubYear'] as String? ?? '').trim();
        final abstractText = (map['abstractText'] as String? ?? '')
            .replaceAll(RegExp(r'<[^>]*>'), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        final id = (map['id'] as String? ?? '').trim();
        final source = (map['source'] as String? ?? 'MED').trim();
        return _Article(
          title: title,
          source: '$journal${year.isEmpty ? '' : ' · $year'}',
          summary: abstractText.isEmpty
              ? 'Open the original record to read this scientific study.'
              : abstractText,
          url: id.isEmpty
              ? 'https://europepmc.org'
              : 'https://europepmc.org/article/$source/$id',
          origin: 'EUROPE PMC',
        );
      }).toList();

      setState(() {
        _articles = articles.isEmpty ? _fallbackArticles : articles;
        _loading = false;
      });
    } catch (error) {
      setState(() {
        _articles = _fallbackArticles;
        _error = 'Live search is offline. Showing verified starter sources.';
        _loading = false;
      });
    }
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

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0A),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A0A0A),
        surfaceTintColor: Colors.transparent,
        titleSpacing: 18,
        title: const Text(
          'RADON BOY',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
          ),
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
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: pages[safeTab],
      ),
      bottomNavigationBar: NavigationBar(
        height: 72,
        selectedIndex: safeTab,
        backgroundColor: const Color(0xFF101010),
        indicatorColor: const Color(0xFF303030),
        onDestinationSelected: (value) => setState(() => _tab = value),
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore),
            label: _language == _AppLanguage.mn ? 'Нүүр' : 'Explore',
          ),
          NavigationDestination(
            icon: Icon(Icons.science_outlined),
            selectedIcon: Icon(Icons.science),
            label: _language == _AppLanguage.mn ? 'Туршилт' : 'Lab',
          ),
          NavigationDestination(
            icon: Icon(Icons.public_outlined),
            selectedIcon: Icon(Icons.public),
            label: _language == _AppLanguage.mn ? 'Эх сурвалж' : 'Sources',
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
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      children: [
        Text(
          language == _AppLanguage.mn ? 'ШАЛГАРСАН МЭДЛЭЛ' : 'THE FIELD GUIDE',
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
                url: 'https://earthobservatory.nasa.gov/',
                icon: Icons.public,
                logoAsset: 'assets/logos/nasa.png',
                isLive: true,
              ),
              _LiveStory(
                name: 'ESA',
                url: 'https://www.esa.int/ESA_Multimedia/Videos',
                icon: Icons.satellite_alt,
                logoAsset: 'assets/logos/esa-original.png',
                isLive: false,
              ),
              _LiveStory(
                name: 'CERN',
                url: 'https://home.cern/science',
                icon: Icons.scatter_plot,
                logoAsset: 'assets/logos/cern.png',
                isLive: false,
              ),
              _LiveStory(
                name: 'JAXA',
                url: 'https://global.jaxa.jp/',
                icon: Icons.rocket_launch,
                logoAsset: 'assets/logos/jaxa-original.png',
                isLive: false,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (error != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF171717),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              error!,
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
            _ArticleCard(article: article, onOpen: onOpen),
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
        'https://www.esa.int/',
        Icons.travel_explore,
      ),
      _SourceItem(
        'JAXA',
        'Japan Aerospace Exploration Agency',
        'Earth observation and space exploration.',
        'https://global.jaxa.jp/',
        Icons.rocket,
      ),
      _SourceItem(
        'CERN',
        'European Organization for Nuclear Research',
        'Particle physics and open scientific research.',
        'https://home.cern/',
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

class _ArticleCard extends StatelessWidget {
  const _ArticleCard({required this.article, required this.onOpen});
  final _Article article;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF151515),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF242424)),
      ),
      child: InkWell(
        onTap: () => onOpen(article.url),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              article.origin,
              style: const TextStyle(
                color: Color(0xFF9A9A9A),
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              article.title,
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
              article.summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFBCBCBC),
                fontSize: 13,
                height: 1.42,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    article.source,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFF777777),
                      fontSize: 11,
                    ),
                  ),
                ),
                const Icon(Icons.north_east, size: 16, color: Colors.white),
              ],
            ),
          ],
        ),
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
        color: const Color(0xFF151515),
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
    required this.source,
    required this.summary,
    required this.url,
    required this.origin,
  });
  final String title;
  final String source;
  final String summary;
  final String url;
  final String origin;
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
    title: 'Why measuring uncertainty matters',
    source: 'CERN · Open science',
    summary: 'Scientific conclusions become stronger when evidence, uncertainty and reproducibility are shown together.',
    url: 'https://home.cern/science',
    origin: 'CERN',
  ),
  _Article(
    title: 'Earth observation reveals a changing planet',
    source: 'NASA · Earth science',
    summary: 'Satellites observe atmosphere, oceans, land and ice to build long-term evidence about Earth systems.',
    url: 'https://science.nasa.gov/earth/',
    origin: 'NASA',
  ),
  _Article(
    title: 'How particle collisions expand knowledge',
    source: 'CERN · Particle physics',
    summary: 'Controlled experiments separate rare signals from background events and test precise theoretical predictions.',
    url: 'https://home.cern/science/physics',
    origin: 'CERN',
  ),
];

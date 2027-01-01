import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';
import 'package:pauselock_app/src/theme/app_theme.dart';

class BuildsPage extends StatefulWidget {
  const BuildsPage({super.key});

  @override
  State<BuildsPage> createState() => _BuildsPageState();
}

class _BuildsPageState extends State<BuildsPage> {
  List<Map<String, dynamic>> _heroes = [];
  Map<int, Map<String, dynamic>> _guides = {};
  Map<int, Map<String, dynamic>> _items = {};
  Map<String, dynamic>? _previewHero;
  String? _error;
  String _role = 'All';
  int? _complexity;
  bool _loading = true;

  static const _roles = ['All', 'Assassin', 'Brawler', 'Marksman', 'Mystic'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final responses = await Future.wait([
        PauselockClient.getAllHeroes(),
        PauselockClient.getCuratedBuilds(),
        PauselockClient.getAllItems(),
      ]);
      if (!mounted) return;
      final heroes = (responses[0] as HeroDataResponse)
          .heroes
          .whereType<Map>()
          .map((hero) => Map<String, dynamic>.from(hero))
          .toList()
        ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
      final document = responses[1] as Map<String, dynamic>;
      setState(() {
        _heroes = heroes;
        _guides = {
          for (final build in document['builds'] as List)
            build['heroId'] as int: Map<String, dynamic>.from(build),
        };
        _items = responses[2] as Map<int, Map<String, dynamic>>;
        _previewHero = _guides.isNotEmpty
            ? heroes.firstWhere((hero) => _guides.containsKey(hero['id']),
                orElse: () => heroes.first)
            : heroes.firstOrNull;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '$error';
          _loading = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> get _filteredHeroes => _heroes.where((hero) {
        final roleMatches = _role == 'All' ||
            '${hero['heroType'] ?? hero['primaryAttribute']}'.toLowerCase() ==
                _role.toLowerCase();
        final complexityMatches =
            _complexity == null || hero['complexity'] == _complexity;
        return roleMatches && complexityMatches;
      }).toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D13),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: AppTheme.primaryColor))
            : _error != null && _heroes.isEmpty
                ? _errorState()
                : CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: _buildHeading()),
                      SliverToBoxAdapter(child: _buildFilters()),
                      SliverToBoxAdapter(child: _buildCatalog()),
                      const SliverToBoxAdapter(child: SizedBox(height: 40)),
                    ],
                  ),
      ),
    );
  }

  Widget _buildHeading() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 38, 32, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'DEADLOCK HEROES & BUILDS',
            style: TextStyle(
              color: Colors.white,
              fontSize: 38,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.8,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '${_heroes.length} heroes, ${_guides.length} editable build guides. Core progressions, situational items, and ability orders.',
            style: const TextStyle(
                color: AppTheme.textSecondary, fontSize: 14, height: 1.5),
          ),
        ],
      ),
    );
  }

  Widget _buildFilters() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final role in _roles)
            ChoiceChip(
              label: Text(role == 'All' ? 'All roles' : role),
              selected: _role == role,
              onSelected: (_) => setState(() => _role = role),
            ),
          const SizedBox(width: 12),
          const Text('Complexity',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
          for (var i = 0; i <= 4; i++)
            ChoiceChip(
              label: Text(i == 0 ? 'Any' : '$i'),
              selected: _complexity == (i == 0 ? null : i),
              onSelected: (_) =>
                  setState(() => _complexity = i == 0 ? null : i),
            ),
          const SizedBox(width: 12),
          const Text(
            'Point at a hero to preview its build. Click to open the full guide.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildCatalog() {
    final heroes = _filteredHeroes;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 22, 32, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final preview = _previewHero == null
              ? const SizedBox.shrink()
              : _buildPreview(_previewHero!);
          if (constraints.maxWidth < 800) {
            return Column(
              children: [
                _buildHeroGrid(heroes, crossAxisCount: 4),
                const SizedBox(height: 16),
                preview,
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                  flex: 7, child: _buildHeroGrid(heroes, crossAxisCount: 6)),
              const SizedBox(width: 24),
              Expanded(flex: 3, child: preview),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeroGrid(List<Map<String, dynamic>> heroes,
      {required int crossAxisCount}) {
    if (heroes.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(30),
        child: Text('No heroes match these filters.'),
      );
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        childAspectRatio: 0.87,
        crossAxisSpacing: 7,
        mainAxisSpacing: 7,
      ),
      itemCount: heroes.length + 1,
      itemBuilder: (context, index) {
        if (index == heroes.length) return _randomCard(heroes);
        return _heroCard(heroes[index]);
      },
    );
  }

  Widget _heroCard(Map<String, dynamic> hero) {
    final image = '${hero['bannerPortraitUrl'] ?? hero['iconUrl'] ?? ''}';
    final hasGuide = _guides.containsKey(hero['id']);
    return InkWell(
      key: ValueKey('hero-build-${hero['id']}'),
      onTap: () {
        setState(() => _previewHero = hero);
        if (hasGuide) context.go('/builds/${hero['id']}');
      },
      onHover: (_) => setState(() => _previewHero = hero),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: _previewHero?['id'] == hero['id']
                ? AppTheme.primaryColor
                : AppTheme.borderColor,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (image.isNotEmpty)
              CachedNetworkImage(
                imageUrl: image,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                errorWidget: (_, __, ___) =>
                    const Icon(Icons.person, color: AppTheme.textMuted),
              ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.center,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xF010111A)],
                ),
              ),
            ),
            Positioned(
              left: 9,
              bottom: 8,
              right: 6,
              child: Text(
                '${hero['name']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700),
              ),
            ),
            if (!hasGuide)
              const Positioned(
                top: 6,
                right: 6,
                child: Icon(Icons.schedule, size: 14, color: Colors.white70),
              ),
          ],
        ),
      ),
    );
  }

  Widget _randomCard(List<Map<String, dynamic>> heroes) {
    return InkWell(
      onTap: () {
        if (heroes.isEmpty) return;
        final hero = heroes[Random().nextInt(heroes.length)];
        setState(() => _previewHero = hero);
        if (_guides.containsKey(hero['id'])) {
          context.go('/builds/${hero['id']}');
        }
      },
      borderRadius: BorderRadius.circular(9),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: AppTheme.borderColor),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.casino_outlined, color: Color(0xFFAC8DFF), size: 26),
            SizedBox(height: 5),
            Text('Random', style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _buildPreview(Map<String, dynamic> hero) {
    final guide = _guides[hero['id']];
    final image = '${hero['bannerPortraitUrl'] ?? hero['iconUrl'] ?? ''}';
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF13151F),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (image.isNotEmpty)
            CachedNetworkImage(
              imageUrl: image,
              height: 160,
              width: double.infinity,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
            ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${hero['name']}',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 5),
                Text(
                  '${hero['heroType'] ?? hero['primaryAttribute'] ?? 'Hero'} · Complexity ${hero['complexity'] ?? '—'}',
                  style: const TextStyle(
                      color: AppTheme.textSecondary, fontSize: 12),
                ),
                const SizedBox(height: 16),
                Text(
                  guide?['playstyle'] ?? 'Guide coming soon',
                  style: const TextStyle(
                      color: AppTheme.primaryColor,
                      fontWeight: FontWeight.w700,
                      fontSize: 13),
                ),
                if (guide != null) ...[
                  const SizedBox(height: 14),
                  for (final phase in ['early', 'mid', 'late'])
                    _previewPhase(guide['phases'][phase], phase),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () => context.go('/builds/${hero['id']}'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFAC8DFF),
                      foregroundColor: const Color(0xFF171126),
                      minimumSize: const Size(double.infinity, 42),
                    ),
                    child: const Text('Open the build guide'),
                  ),
                ] else
                  const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: Text(
                      'This hero has no curated guide yet. Check back after the next catalog update.',
                      style:
                          TextStyle(color: AppTheme.textSecondary, height: 1.5),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewPhase(Map<String, dynamic> phase, String label) {
    final core = (phase['core'] as List?) ?? const [];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(
            width: 42,
            child: Text(
              label[0].toUpperCase() + label.substring(1),
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
            ),
          ),
          for (final item in core)
            Padding(
              padding: const EdgeInsets.only(right: 5),
              child: _previewItem(item as Map),
            ),
        ],
      ),
    );
  }

  Widget _previewItem(Map item) {
    final metadata = _items[item['itemId']];
    final image = '${item['imageUrl'] ?? metadata?['imageUrl'] ?? ''}';
    return Tooltip(
      message: '${item['name'] ?? metadata?['name'] ?? 'Item'}',
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: AppTheme.surfaceColorMedium,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppTheme.borderColor),
        ),
        child: image.isEmpty
            ? const Icon(Icons.inventory_2, size: 15)
            : CachedNetworkImage(imageUrl: image, fit: BoxFit.cover),
      ),
    );
  }

  Widget _errorState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.cloud_off, color: AppTheme.errorColor, size: 44),
          const SizedBox(height: 16),
          const Text('Hero builds could not be loaded'),
          const SizedBox(height: 10),
          Text(_error ?? '', textAlign: TextAlign.center),
          const SizedBox(height: 18),
          ElevatedButton(onPressed: _load, child: const Text('Try again')),
        ],
      ),
    );
  }
}

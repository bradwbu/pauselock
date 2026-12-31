import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pauselock_app/src/services/local_storage_service.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';
import 'package:pauselock_app/src/theme/app_theme.dart';
import 'package:pauselock_app/src/utils/formatters.dart';
import 'package:pauselock_app/src/widgets/live_refresh_header.dart';

class HeroDetailPage extends StatefulWidget {
  final int heroId;
  const HeroDetailPage({super.key, required this.heroId});

  @override
  State<HeroDetailPage> createState() => _HeroDetailPageState();
}

class _HeroDetailPageState extends State<HeroDetailPage> {
  bool _isFavorite = false;
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _error;
  Map<String, dynamic>? _hero;
  List<dynamic> _builds = [];
  Map<int, Map<String, dynamic>> _items = {};
  DateTime? _refreshedAt;
  int _selectedTab = 0;
  int _selectedAbility = 0;

  @override
  void initState() {
    super.initState();
    _checkFavorite();
    _loadData();
  }

  void _checkFavorite() {
    final favorites = LocalStorageService.getFavoriteHeroes();
    setState(() => _isFavorite = favorites.contains(widget.heroId));
  }

  Future<void> _toggleFavorite() async {
    if (_isFavorite) {
      await LocalStorageService.removeFavoriteHero(widget.heroId);
    } else {
      await LocalStorageService.addFavoriteHero(widget.heroId);
    }
    _checkFavorite();
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    if (_isRefreshing) return;
    setState(() {
      _isLoading = _hero == null;
      _isRefreshing = forceRefresh;
      _error = null;
    });
    try {
      if (forceRefresh) await PauselockClient.getAllHeroes(forceRefresh: true);
      final results = await Future.wait([
        PauselockClient.getHeroById(widget.heroId),
        PauselockClient.getBuildsByHero(widget.heroId),
        PauselockClient.getAllItems(),
        PauselockClient.getAllHeroes(filter: {'limit': 1}),
      ]);
      if (!mounted) return;
      setState(() {
        _hero = results[0] as Map<String, dynamic>?;
        _builds = results[1] as List<dynamic>? ?? [];
        _items = results[2] as Map<int, Map<String, dynamic>>;
        _refreshedAt = (results[3] as HeroDataResponse).refreshedAt;
        _isLoading = false;
        _isRefreshing = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final hero = _hero;
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(
        title: Text(hero?['name']?.toString().toUpperCase() ?? 'HERO'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/heroes'),
        ),
        actions: [
          IconButton(
            tooltip: _isFavorite ? 'Remove favorite' : 'Add favorite',
            icon: Icon(_isFavorite ? Icons.favorite : Icons.favorite_border),
            color: _isFavorite ? AppTheme.errorColor : AppTheme.textMuted,
            onPressed: _toggleFavorite,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : hero == null
              ? _buildError()
              : Column(
                  children: [
                    LiveRefreshHeader(
                      refreshedAt: _refreshedAt,
                      isRefreshing: _isRefreshing,
                      onRefresh: () => _loadData(forceRefresh: true),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          'Refresh failed: $_error',
                          style: const TextStyle(color: AppTheme.warningColor),
                        ),
                      ),
                    _buildHeader(hero),
                    _buildTabs(),
                    Expanded(child: _buildTabContent(hero)),
                  ],
                ),
    );
  }

  Widget _buildHeader(Map<String, dynamic> hero) {
    final tier = hero['tier']?.toString() ?? 'Unranked';
    final banner = hero['bannerPortraitUrl']?.toString() ?? '';
    return SizedBox(
      height: 220,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (banner.isNotEmpty)
            Image.network(
              banner,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) =>
                  Container(color: AppTheme.surfaceColor),
            )
          else
            Container(color: AppTheme.surfaceColor),
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [Colors.transparent, AppTheme.backgroundColor],
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    _pill('${formatPercent(hero['winRate'])} WR',
                        AppTheme.successColor),
                    _pill('${formatPercent(hero['pickRate'])} PR',
                        AppTheme.primaryColor),
                    _pill('TIER $tier', _tierColor(tier)),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '${hero['matchesPlayed'] ?? 0} matches · '
                  '${formatCompactNumber(hero['wins'])} wins / '
                  '${formatCompactNumber(hero['losses'])} losses',
                  style: const TextStyle(
                      color: AppTheme.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(text,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w600)),
      );

  Widget _buildTabs() {
    const labels = ['Overview & Abilities', 'Builds', 'Lore'];
    return Row(
      children: List.generate(labels.length, (index) {
        final selected = _selectedTab == index;
        return Expanded(
          child: InkWell(
            onTap: () => setState(() => _selectedTab = index),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: selected
                        ? AppTheme.primaryColor
                        : AppTheme.borderColor,
                    width: 2,
                  ),
                ),
              ),
              child: Text(
                labels[index],
                textAlign: TextAlign.center,
                style: TextStyle(
                  color:
                      selected ? Colors.white : AppTheme.textSecondary,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildTabContent(Map<String, dynamic> hero) {
    return switch (_selectedTab) {
      0 => _buildOverview(hero),
      1 => _buildBuilds(),
      _ => _buildLore(hero),
    };
  }

  Widget _buildOverview(Map<String, dynamic> hero) {
    final stats = [
      ('Max Health', '${hero['baseHealth'] ?? 0}'),
      ('Bullet Damage', '${hero['baseBulletDamage'] ?? 0}'),
      ('Light Melee', '${hero['baseDamageMin'] ?? 0}'),
      ('Heavy Melee', '${hero['baseDamageMax'] ?? 0}'),
      ('Move Speed', '${hero['baseMoveSpeed'] ?? 0} m/s'),
      ('Sprint Speed', '${hero['sprintSpeed'] ?? 0} m/s'),
      ('Health Regen', '${hero['baseHealthRegen'] ?? 0}/s'),
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          decoration: AppTheme.glassDecoration,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'WIN/LOSS-DERIVED TIER: ${hero['tier'] ?? 'Unranked'}',
                style: TextStyle(
                  color: _tierColor(hero['tier']?.toString() ?? ''),
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Observed win rate: ${formatPercent(hero['winRate'])} · '
                'Tier score: ${formatPercent(hero['tierScore'])}',
                style: const TextStyle(color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 8),
              const Text(
                'Calculated from live wins and losses. A 1,000-match, 50% '
                'prior reduces extreme ratings from small samples; it is '
                'not included in the observed win rate.',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...stats.map(
          (stat) => ListTile(
            title: Text(stat.$1),
            trailing: Text(stat.$2),
            dense: true,
          ),
        ),
        const SizedBox(height: 16),
        _buildAbilities(hero['abilities'] as List<dynamic>? ?? []),
      ],
    );
  }

  Widget _buildAbilities(List<dynamic> abilities) {
    if (abilities.isEmpty) {
      return const Text(
        'No ability data is available for this hero.',
        style: TextStyle(color: AppTheme.textSecondary),
      );
    }
    final selectedIndex = _selectedAbility.clamp(0, abilities.length - 1);
    final selected = abilities[selectedIndex];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('ABILITIES', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: List.generate(abilities.length, (index) {
            final ability = abilities[index];
            return ChoiceChip(
              label: Text(ability['name']?.toString() ?? 'Ability'),
              selected: selectedIndex == index,
              onSelected: (_) => setState(() => _selectedAbility = index),
            );
          }),
        ),
        if (selected is Map) ...[
          const SizedBox(height: 12),
          Text(
            selected['name']?.toString() ?? 'Ability',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (selected['description'] != null)
            Text(selected['description'].toString()),
        ],
      ],
    );
  }

  Widget _buildBuilds() {
    if (_builds.isEmpty) {
      return const Center(child: Text('No live builds are available.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _builds.length,
      itemBuilder: (context, index) {
        final build = _builds[index];
        final itemIds = build['itemIds'] as List<dynamic>? ?? [];
        return Card(
          child: ListTile(
            onTap: () => context.go('/build/${build['id']}'),
            title: Text(build['buildName']?.toString() ?? 'Build'),
            subtitle: Text(
              '${build['author'] ?? 'Unknown'} · '
              '${itemIds.map((id) => _items[asInt(id)]?['name'] ?? id).take(3).join(', ')}',
            ),
            trailing: Text('${build['upvotes'] ?? 0}\nfavorites',
                textAlign: TextAlign.end),
          ),
        );
      },
    );
  }

  Widget _buildLore(Map<String, dynamic> hero) {
    final sections = [
      ('LORE', hero['lore']),
      ('PLAYSTYLE', hero['playstyle']),
      ('ROLE', hero['roleDescription']),
    ].where((section) => section.$2?.toString().isNotEmpty == true).toList();
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (sections.isEmpty)
          Text(hero['description']?.toString() ?? 'No lore available.'),
        ...sections.map(
          (section) => Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(section.$1,
                    style: const TextStyle(color: AppTheme.accentColor)),
                const SizedBox(height: 8),
                Text(section.$2.toString()),
              ],
            ),
          ),
        ),
        TextButton(
          onPressed: () => context.go('/lore/${widget.heroId}'),
          child: const Text('View full lore page'),
        ),
      ],
    );
  }

  Widget _buildError() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off,
                  color: AppTheme.errorColor, size: 48),
              const SizedBox(height: 12),
              Text(_error ?? 'Live hero data is unavailable.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () => _loadData(forceRefresh: true),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry live data'),
              ),
            ],
          ),
        ),
      );

  Color _tierColor(String tier) => switch (tier) {
        'S+' => const Color(0xFFFF4466),
        'S' => const Color(0xFFFF9900),
        'A' => const Color(0xFF00D4FF),
        'B' => const Color(0xFF00FF88),
        'C' => const Color(0xFFA0AABF),
        _ => AppTheme.textSecondary,
      };
}

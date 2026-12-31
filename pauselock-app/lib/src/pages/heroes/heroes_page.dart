import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';
import 'package:pauselock_app/src/theme/app_theme.dart';
import 'package:pauselock_app/src/widgets/live_refresh_header.dart';

/// Live, data-derived hero rankings. This page deliberately has no editorial
/// voting, invented trends, or counter data: every number comes from the API.
class HeroesPage extends StatefulWidget {
  const HeroesPage({super.key});

  @override
  State<HeroesPage> createState() => _HeroesPageState();
}

class _HeroesPageState extends State<HeroesPage> {
  static const _tierOrder = ['S+', 'S', 'A', 'B', 'C'];
  static const _tierLabels = {
    'S+': 'Exceptional performance',
    'S': 'Meta defining',
    'A': 'Strong picks',
    'B': 'Viable picks',
    'C': 'Situational picks',
  };
  static const _roles = [
    'All',
    'Assassin',
    'Brawler',
    'Marksman',
    'Mystic',
  ];

  final _searchController = TextEditingController();
  final Set<int> _expandedHeroes = {};
  List<Map<String, dynamic>> _heroes = [];
  String _selectedRole = 'All';
  String _sortBy = 'tier';
  bool _sortAscending = false;
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _error;
  DateTime? _lastRefreshedAt;

  @override
  void initState() {
    super.initState();
    _loadHeroes();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadHeroes({bool forceRefresh = false}) async {
    if (_isRefreshing) return;
    setState(() {
      _isLoading = _heroes.isEmpty;
      _isRefreshing = forceRefresh;
      _error = null;
    });
    try {
      final response =
          await PauselockClient.getAllHeroes(forceRefresh: forceRefresh);
      if (!mounted) return;
      setState(() {
        _heroes = response.heroes
            .whereType<Map>()
            .map((hero) => Map<String, dynamic>.from(hero))
            .toList();
        _lastRefreshedAt = response.refreshedAt;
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

  double _number(Map<String, dynamic> hero, String key) =>
      (hero[key] as num?)?.toDouble() ?? -1;

  String _tier(Map<String, dynamic> hero) => hero['tier']?.toString() ?? 'C';

  List<Map<String, dynamic>> get _rankedHeroes {
    final query = _searchController.text.trim().toLowerCase();
    final result = _heroes.where((hero) {
      final role = (hero['heroType'] ?? hero['primaryAttribute'] ?? '')
          .toString()
          .toLowerCase();
      final roleMatches =
          _selectedRole == 'All' || role == _selectedRole.toLowerCase();
      final nameMatches = query.isEmpty ||
          '${hero['name'] ?? ''}'.toLowerCase().contains(query) ||
          '${hero['fullName'] ?? ''}'.toLowerCase().contains(query);
      return roleMatches && nameMatches;
    }).toList();

    int compare(Map<String, dynamic> a, Map<String, dynamic> b) {
      final comparison = switch (_sortBy) {
        'name' => '${a['name'] ?? ''}'.compareTo('${b['name'] ?? ''}'),
        'winRate' => _number(a, 'winRate').compareTo(_number(b, 'winRate')),
        'pickRate' => _number(a, 'pickRate').compareTo(_number(b, 'pickRate')),
        'banRate' => _number(a, 'banRate').compareTo(_number(b, 'banRate')),
        'matches' =>
          _number(a, 'matchesPlayed').compareTo(_number(b, 'matchesPlayed')),
        _ =>
          _tierOrder.indexOf(_tier(a)).compareTo(_tierOrder.indexOf(_tier(b))),
      };
      if (comparison != 0) return comparison;
      final performance =
          _number(b, 'winRate').compareTo(_number(a, 'winRate'));
      return performance != 0
          ? performance
          : '${a['name'] ?? ''}'.compareTo('${b['name'] ?? ''}');
    }

    result.sort((a, b) => _sortAscending ? compare(b, a) : compare(a, b));
    return result;
  }

  List<Map<String, dynamic>> get _topHeroes {
    final ranked = _heroes.toList()
      ..sort((a, b) {
        final tier = _tierOrder
            .indexOf(_tier(a))
            .compareTo(_tierOrder.indexOf(_tier(b)));
        return tier != 0
            ? tier
            : _number(b, 'winRate').compareTo(_number(a, 'winRate'));
      });
    return ranked.take(3).toList();
  }

  void _sort(String column) {
    setState(() {
      if (_sortBy == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortBy = column;
        _sortAscending = column == 'name';
      }
    });
  }

  Color _tierColor(String tier) => switch (tier) {
        'S+' => const Color(0xFFFFC857),
        'S' => const Color(0xFF86DC63),
        'A' => const Color(0xFFAC8DFF),
        'B' => const Color(0xFF65A8F5),
        _ => const Color(0xFF9AA5B5),
      };

  @override
  Widget build(BuildContext context) {
    final heroes = _rankedHeroes;
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D13),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.35, -0.85),
            radius: 1.3,
            colors: [Color(0xFF211B37), Color(0xFF0B0D13), Color(0xFF0B0D13)],
          ),
        ),
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: _buildHeroHeader()),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: LiveRefreshHeader(
                    refreshedAt: _lastRefreshedAt,
                    isRefreshing: _isRefreshing,
                    onRefresh: () => _loadHeroes(forceRefresh: true),
                  ),
                ),
              ),
              SliverToBoxAdapter(child: _buildFilters()),
              if (_isLoading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(100),
                    child: Center(
                      child: CircularProgressIndicator(
                        color: AppTheme.primaryColor,
                      ),
                    ),
                  ),
                )
              else if (_error != null && _heroes.isEmpty)
                SliverToBoxAdapter(child: _buildErrorState())
              else ...[
                if (_error != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(32, 12, 32, 0),
                      child: Text(
                        'Refresh failed: $_error. Showing the last successful live response.',
                        style: const TextStyle(color: AppTheme.warningColor),
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 20, 32, 12),
                    child: Text(
                      '${heroes.length} heroes · Click a row for wins, losses, tier score, and ban rate. '
                      'Tiers use a 1,000-match, 50% prior to reduce small-sample extremes.',
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ),
                ),
                if (heroes.isEmpty)
                  SliverToBoxAdapter(child: _buildEmptyState())
                else
                  SliverToBoxAdapter(child: _buildRankings(heroes)),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 48)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeroHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 36, 32, 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 800;
          final title = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'HERO ANALYTICS  /  LIVE DATA',
                style: TextStyle(
                  color: AppTheme.primaryColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.8,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'HERO\nTIER LIST',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 48,
                  height: 0.98,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.6,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                'Every hero, ranked by real match outcomes.\nNo votes. No editorial picks. Just the data.',
                style: TextStyle(
                  color: AppTheme.textSecondary.withValues(alpha: 0.95),
                  fontSize: 15,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: AppTheme.highlightColor.withValues(alpha: 0.08),
                  border: Border.all(
                    color: AppTheme.highlightColor.withValues(alpha: 0.3),
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_heroes.length} LIVE HERO PROFILES',
                  style: const TextStyle(
                    color: AppTheme.highlightColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                const SizedBox(height: 24),
                _buildTopThree(height: 190),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: title),
              const SizedBox(width: 32),
              Expanded(child: _buildTopThree(height: 265)),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTopThree({required double height}) {
    if (_heroes.isEmpty) return SizedBox(height: height);
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < _topHeroes.length; i++)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 32),
                child: _buildPodiumCard(_topHeroes[i], i + 1),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPodiumCard(Map<String, dynamic> hero, int rank) {
    final tier = _tier(hero);
    final color = _tierColor(tier);
    final image =
        '${hero['bannerPortraitUrl'] ?? hero['backgroundUrl'] ?? hero['iconUrl'] ?? ''}';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: InkWell(
        onTap: () => context.go('/heroes/${hero['id']}'),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          height: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppTheme.surfaceColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: color.withValues(alpha: 0.4)),
            boxShadow: [
              BoxShadow(color: color.withValues(alpha: 0.12), blurRadius: 30),
            ],
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (image.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: image,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  errorWidget: (_, __, ___) => const SizedBox.shrink(),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Color(0xD910111B),
                      Color(0xFF10111B)
                    ],
                    stops: [0.3, 0.7, 1],
                  ),
                ),
              ),
              Positioned(
                top: 8,
                left: 0,
                right: 0,
                child: CircleAvatar(
                  radius: 15,
                  backgroundColor: const Color(0xFF12141E),
                  child: Text(
                    '$rank',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                ),
              ),
              Positioned(
                left: 10,
                right: 8,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${hero['name']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _tierBadge(tier, size: 20),
                        const SizedBox(width: 6),
                        Text(
                          _percent(hero['winRate']),
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilters() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 14, 32, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 320,
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search a hero',
                prefixIcon: Icon(Icons.search, size: 20),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final role in _roles)
                ChoiceChip(
                  label: Text(role == 'All'
                      ? 'All roles'
                      : role == 'Marksman'
                          ? 'Marksmen'
                          : '${role}s'),
                  selected: _selectedRole == role,
                  onSelected: (_) => setState(() => _selectedRole = role),
                  selectedColor: AppTheme.secondaryColor.withValues(alpha: 0.3),
                  backgroundColor: AppTheme.surfaceColor,
                  side: BorderSide(
                    color: _selectedRole == role
                        ? const Color(0xFFAC8DFF)
                        : AppTheme.borderColor,
                  ),
                  labelStyle: TextStyle(
                    color: _selectedRole == role
                        ? Colors.white
                        : AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRankings(List<Map<String, dynamic>> heroes) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 700) return _buildMobileList(heroes);
          return Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: const Color(0xFF12151D),
              border: Border.all(color: const Color(0xFF282C39)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                _buildTableHeader(),
                if (_sortBy != 'tier')
                  for (var i = 0; i < heroes.length; i++)
                    _buildHeroRow(heroes[i], i + 1)
                else
                  for (final tier in _tierOrder) ...[
                    if (heroes.any((hero) => _tier(hero) == tier))
                      _buildTierBand(
                        tier,
                        heroes.where((hero) => _tier(hero) == tier).length,
                      ),
                    for (final hero
                        in heroes.where((hero) => _tier(hero) == tier))
                      _buildHeroRow(hero, heroes.indexOf(hero) + 1),
                  ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildTableHeader() {
    return Container(
      height: 46,
      color: const Color(0xFF191C26),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          _headerCell('#', 'tier', 46),
          _headerCell('Hero', 'name', 190, flex: true),
          _headerCell('Win rate', 'winRate', 155),
          _headerCell('Pick rate', 'pickRate', 90),
          _headerCell('Matches', 'matches', 100),
          const SizedBox(
            width: 36,
            child: Icon(Icons.expand_more, color: AppTheme.textMuted, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _headerCell(String label, String column, double width,
      {bool flex = false}) {
    final selected = _sortBy == column;
    final content = InkWell(
      onTap: () => _sort(column),
      child: SizedBox(
        height: 46,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? Colors.white : AppTheme.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            ),
            if (selected)
              Icon(
                _sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
                size: 12,
                color: AppTheme.primaryColor,
              ),
          ],
        ),
      ),
    );
    return flex
        ? Expanded(child: content)
        : SizedBox(width: width, child: content);
  }

  Widget _buildTierBand(String tier, int count) {
    final color = _tierColor(tier);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.withValues(alpha: 0.17),
            color.withValues(alpha: 0.015)
          ],
        ),
        border: Border(
          top: BorderSide(color: color.withValues(alpha: 0.4)),
          bottom: const BorderSide(color: Color(0xFF282C39)),
        ),
      ),
      child: Row(
        children: [
          _tierBadge(tier, size: 30),
          const SizedBox(width: 12),
          Text(
            '$tier TIER',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$count heroes · ${_tierLabels[tier]}',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroRow(Map<String, dynamic> hero, int rank) {
    final tier = _tier(hero);
    final color = _tierColor(tier);
    final expanded = _expandedHeroes.contains(hero['id']);
    return Column(
      children: [
        InkWell(
          key: ValueKey('hero-analytics-row-${hero['id']}'),
          onTap: () => setState(() {
            expanded
                ? _expandedHeroes.remove(hero['id'])
                : _expandedHeroes.add(hero['id'] as int);
          }),
          onDoubleTap: () => context.go('/heroes/${hero['id']}'),
          child: Container(
            height: 70,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: expanded ? color.withValues(alpha: 0.06) : null,
              border: Border(
                left: BorderSide(color: color.withValues(alpha: 0.7), width: 2),
                bottom: const BorderSide(color: Color(0xFF242834)),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 46,
                  child: Text(
                    '$rank',
                    style: const TextStyle(
                        color: AppTheme.textMuted, fontSize: 13),
                  ),
                ),
                Expanded(
                  flex: 190,
                  child: Row(
                    children: [
                      _heroAvatar(hero, size: 42),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '${hero['name']}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 155, child: _winRateMeter(hero)),
                SizedBox(
                  width: 90,
                  child: Text(
                    _percent(hero['pickRate']),
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
                SizedBox(
                  width: 100,
                  child: Text(
                    _compactNumber(hero['matchesPlayed']),
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    color: AppTheme.textMuted,
                    size: 18,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (expanded) _buildDetails(hero),
      ],
    );
  }

  Widget _winRateMeter(Map<String, dynamic> hero) {
    final rate = _number(hero, 'winRate');
    if (rate < 0) return const Text('—');
    final position = ((rate - 35) / 30).clamp(0.0, 1.0);
    return Row(
      children: [
        SizedBox(
          width: 52,
          child: Text(
            _percent(rate),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SizedBox(
              height: 20,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(height: 2, color: AppTheme.borderColor),
                  Positioned(
                    left: constraints.maxWidth / 2,
                    child: Container(
                        width: 1, height: 9, color: AppTheme.textMuted),
                  ),
                  Positioned(
                    left: (constraints.maxWidth - 8) * position,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: rate >= 50
                            ? AppTheme.highlightColor
                            : const Color(0xFFFF7085),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: (rate >= 50
                                    ? AppTheme.highlightColor
                                    : const Color(0xFFFF7085))
                                .withValues(alpha: 0.5),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDetails(Map<String, dynamic> hero) {
    final tier = _tier(hero);
    return Container(
      padding: const EdgeInsets.fromLTRB(74, 18, 24, 20),
      color: const Color(0xFF171A24),
      child: Wrap(
        spacing: 36,
        runSpacing: 18,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _detailValue(
              'WINS', '${hero['wins'] ?? '—'}', AppTheme.highlightColor),
          _detailValue(
              'LOSSES', '${hero['losses'] ?? '—'}', const Color(0xFFFF7085)),
          _detailValue(
              'TIER SCORE',
              hero['tierScore'] == null ? '—' : _percent(hero['tierScore']),
              _tierColor(tier)),
          _detailValue(
              'BAN RATE', _percent(hero['banRate']), AppTheme.textPrimary),
          _detailValue(
              'ROLE',
              '${hero['heroType'] ?? hero['primaryAttribute'] ?? '—'}',
              AppTheme.textPrimary),
          TextButton.icon(
            onPressed: () => context.go('/heroes/${hero['id']}'),
            icon: const Icon(Icons.arrow_outward, size: 16),
            label: const Text('Hero details'),
          ),
        ],
      ),
    );
  }

  Widget _detailValue(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(
                color: AppTheme.textMuted, fontSize: 10, letterSpacing: 1)),
        const SizedBox(height: 4),
        Text(value,
            style: TextStyle(
                color: color, fontSize: 16, fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _buildMobileList(List<Map<String, dynamic>> heroes) {
    return Column(
      children: [
        for (var i = 0; i < heroes.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: AppTheme.surfaceColor,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: ValueKey('hero-mobile-card-${heroes[i]['id']}'),
                onTap: () => context.go('/heroes/${heroes[i]['id']}'),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: 24,
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(color: AppTheme.textMuted),
                            ),
                          ),
                          _heroAvatar(heroes[i], size: 44),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${heroes[i]['name']}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 16),
                            ),
                          ),
                          _tierBadge(_tier(heroes[i]), size: 28),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _detailValue(
                              'WIN RATE',
                              _percent(heroes[i]['winRate']),
                              AppTheme.highlightColor),
                          _detailValue(
                              'PICK RATE',
                              _percent(heroes[i]['pickRate']),
                              AppTheme.textPrimary),
                          _detailValue(
                              'MATCHES',
                              _compactNumber(heroes[i]['matchesPlayed']),
                              AppTheme.textPrimary),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _heroAvatar(Map<String, dynamic> hero, {required double size}) {
    final tier = _tier(hero);
    final image = '${hero['iconUrl'] ?? hero['bannerPortraitUrl'] ?? ''}';
    return SizedBox(
      width: size + 6,
      height: size + 6,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(size / 2),
            child: image.isEmpty
                ? Container(color: AppTheme.surfaceColorMedium)
                : CachedNetworkImage(
                    imageUrl: image,
                    width: size,
                    height: size,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => Container(
                      color: AppTheme.surfaceColorMedium,
                      child: const Icon(Icons.person, size: 22),
                    ),
                  ),
          ),
          Positioned(right: -2, bottom: -2, child: _tierBadge(tier, size: 17)),
        ],
      ),
    );
  }

  Widget _tierBadge(String tier, {required double size}) {
    final color = _tierColor(tier);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: Colors.black.withValues(alpha: 0.4)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Text(
            tier,
            style: TextStyle(
              color: const Color(0xFF101510),
              fontWeight: FontWeight.w900,
              fontSize: size * 0.55,
            ),
          ),
        ),
      ),
    );
  }

  String _percent(dynamic value) =>
      value is num ? '${value.toStringAsFixed(1)}%' : '—';

  String _compactNumber(dynamic value) {
    if (value is! num) return '—';
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(1)}M';
    if (value >= 1000) return '${(value / 1000).toStringAsFixed(1)}K';
    return '$value';
  }

  Widget _buildErrorState() {
    return Padding(
      padding: const EdgeInsets.all(48),
      child: Center(
        child: Column(
          children: [
            const Icon(Icons.cloud_off, color: AppTheme.errorColor, size: 48),
            const SizedBox(height: 16),
            const Text('Live hero data is unavailable',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Text(_error ?? '',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppTheme.textSecondary)),
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: () => _loadHeroes(forceRefresh: true),
              icon: const Icon(Icons.refresh),
              label: const Text('Try live refresh'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.all(48),
      child: Center(
        child: Column(
          children: [
            const Text('No heroes match these filters.'),
            TextButton(
              onPressed: () => setState(() {
                _selectedRole = 'All';
                _searchController.clear();
              }),
              child: const Text('Clear filters'),
            ),
          ],
        ),
      ),
    );
  }
}

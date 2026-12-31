import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pauselock_app/src/theme/app_theme.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';
import 'package:pauselock_app/src/utils/formatters.dart';
import 'package:pauselock_app/src/widgets/live_refresh_header.dart';
import 'package:shimmer/shimmer.dart';

class BuildsPage extends StatefulWidget {
  final int? heroId;
  const BuildsPage({super.key, this.heroId});

  @override
  State<BuildsPage> createState() => _BuildsPageState();
}

class _BuildsPageState extends State<BuildsPage> {
  String _sortBy = 'popularity';
  bool _featuredOnly = false;
  List<dynamic> _featuredBuilds = [];
  List<dynamic> _allBuilds = [];
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _error;
  DateTime? _refreshedAt;
  Map<int, Map<String, dynamic>> _itemsCache = {};

  @override
  void initState() {
    super.initState();
    _loadBuilds();
  }

  Future<void> _loadBuilds({bool forceRefresh = false}) async {
    if (_isRefreshing) return;
    setState(() {
      _isLoading = _allBuilds.isEmpty;
      _isRefreshing = forceRefresh;
      _error = null;
    });
    try {
      final heroes =
          await PauselockClient.getAllHeroes(forceRefresh: forceRefresh);
      _itemsCache = await PauselockClient.getAllItems();
      final featured = await PauselockClient.getFeaturedBuilds(limit: 3);
      final builds = await PauselockClient.getBuilds(filter: {
        'sortBy': _sortBy,
        'featuredOnly': _featuredOnly,
        if (widget.heroId != null) 'heroId': widget.heroId,
      });
      if (!mounted) return;
      setState(() {
        _featuredBuilds = featured ?? [];
        _allBuilds = builds ?? [];
        _refreshedAt = heroes.refreshedAt;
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

  List<Map<String, dynamic>> _resolveItems(
      List<dynamic> itemIds, List<dynamic> fallbackNames) {
    return List.generate(itemIds.length, (i) {
      final id = itemIds[i];
      final intId = int.tryParse('$id') ?? 0;
      final cached = _itemsCache[intId];
      if (cached != null) return cached;
      final fallbackName =
          i < fallbackNames.length ? '${fallbackNames[i]}' : 'Item $id';
      return <String, dynamic>{
        'id': intId,
        'name': fallbackName,
        'slotType': '',
        'imageUrl': '',
      };
    });
  }

  IconData _itemIcon(Map<String, dynamic>? item) {
    if (item == null) return Icons.inventory_2;
    final slot = (item['slotType'] ?? '').toString();
    if (slot == 'weapon') return Icons.gps_fixed;
    if (slot == 'spirit') return Icons.auto_awesome;
    if (slot == 'vitality') return Icons.favorite;
    final name = (item['name'] ?? '').toString().toLowerCase();
    if (name.contains('bullet') ||
        name.contains('round') ||
        name.contains('shot')) {
      return Icons.gps_fixed;
    }
    if (name.contains('health') ||
        name.contains('armor') ||
        name.contains('regen') ||
        name.contains('lifesteal')) {
      return Icons.favorite;
    }
    if (name.contains('spirit') ||
        name.contains('mystic') ||
        name.contains('cooldown')) {
      return Icons.auto_awesome;
    }
    if (name.contains('headshot') || name.contains('crit')) {
      return Icons.ads_click;
    }
    if (name.contains('heal')) return Icons.healing;
    return Icons.inventory_2;
  }

  List<dynamic> get _filteredBuilds {
    var builds = _allBuilds;
    if (_featuredOnly) {
      builds = builds.where((b) => b['isFeatured'] == true).toList();
    }
    if (_sortBy == 'popularity') {
      builds.sort((a, b) => (b['upvotes'] ?? 0).compareTo(a['upvotes'] ?? 0));
    } else if (_sortBy == 'recent') {
      builds.sort(
          (a, b) => (b['createdAt'] ?? '').compareTo(a['createdAt'] ?? ''));
    }
    return builds;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.backgroundGradient),
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: () => _loadBuilds(forceRefresh: true),
            child: CustomScrollView(
              slivers: [
                SliverAppBar(
                  floating: true,
                  backgroundColor: Colors.transparent,
                  title: ShaderMask(
                    shaderCallback: (bounds) =>
                        AppTheme.primaryGradient.createShader(bounds),
                    child: const Text('BUILDS',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                  actions: [
                    IconButton(
                      icon: const Icon(Icons.search),
                      onPressed: () {},
                    ),
                  ],
                ),
                SliverToBoxAdapter(child: _buildFilters(context)),
                SliverToBoxAdapter(
                  child: LiveRefreshHeader(
                    refreshedAt: _refreshedAt,
                    isRefreshing: _isRefreshing,
                    onRefresh: () => _loadBuilds(forceRefresh: true),
                  ),
                ),
                SliverToBoxAdapter(child: _buildFeaturedSection(context)),
                if (_isLoading)
                  SliverList(
                    delegate: SliverChildListDelegate([
                      _buildLoadingCard(),
                      _buildLoadingCard(),
                      _buildLoadingCard(),
                    ]),
                  )
                else if (_error != null)
                  SliverToBoxAdapter(child: _buildErrorState())
                else if (_filteredBuilds.isEmpty)
                  SliverToBoxAdapter(child: _buildEmptyState())
                else
                  SliverList(
                    delegate: SliverChildListDelegate(
                      _filteredBuilds.map((build) {
                        _cacheItemsFromBuild(build);
                        return _buildBuildCard(
                          context,
                          asInt(build['id']),
                          build['buildName'] ?? 'Unknown Build',
                          build['heroName'] ?? 'Unknown Hero',
                          formatCompactNumber(build['upvotes']),
                          '${build['upvotes'] ?? 0}',
                          build['isFeatured'] ?? false,
                          (build['itemIds'] as List<dynamic>?) ?? [],
                          (build['items'] as List<dynamic>?) ?? [],
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _cacheItemsFromBuild(Map<String, dynamic> build) {
    final details = (build['itemDetails'] as List<dynamic>?) ?? [];
    for (final detail in details) {
      if (detail is Map && detail['id'] != null) {
        final id = detail['id'] is int
            ? detail['id']
            : int.tryParse('${detail['id']}') ?? 0;
        if (id > 0 && !_itemsCache.containsKey(id)) {
          _itemsCache[id] = Map<String, dynamic>.from(detail);
        }
      }
    }
  }

  Widget _buildLoadingCard() {
    return Shimmer.fromColors(
      baseColor: AppTheme.surfaceColorLight,
      highlightColor: AppTheme.surfaceColor,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        height: 80,
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Container(
      padding: const EdgeInsets.all(48),
      child: Column(
        children: [
          const Icon(Icons.error_outline, color: AppTheme.errorColor, size: 48),
          const SizedBox(height: 16),
          Text('Failed to load builds',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(_error ?? 'Pull down to retry',
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: () => _loadBuilds(forceRefresh: true),
            icon: const Icon(Icons.refresh),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.all(48),
      child: Column(
        children: [
          const Icon(Icons.build_circle_outlined,
              color: AppTheme.textSecondary, size: 48),
          const SizedBox(height: 16),
          Text('No builds found',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            _featuredOnly
                ? 'No featured builds available. Try disabling the filter.'
                : 'No builds match your current filters.',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildFilters(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Container(
        decoration: AppTheme.glassDecorationSmall,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Text('Sort by:', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(width: 8),
            _buildFilterChip('Popularity', _sortBy == 'popularity',
                () => setState(() => _sortBy = 'popularity')),
            const SizedBox(width: 8),
            _buildFilterChip('Recent', _sortBy == 'recent',
                () => setState(() => _sortBy = 'recent')),
            const Spacer(),
            FilterChip(
              label: const Text('Featured'),
              selected: _featuredOnly,
              onSelected: (val) => setState(() => _featuredOnly = val),
              backgroundColor: AppTheme.surfaceColorLight,
              selectedColor: AppTheme.primaryColor.withValues(alpha: 0.3),
              checkmarkColor: AppTheme.primaryColor,
              labelStyle: TextStyle(
                  color: _featuredOnly
                      ? AppTheme.primaryColor
                      : AppTheme.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, bool selected, VoidCallback onTap) {
    return GestureDetector(
      onTap: () {
        onTap();
        _loadBuilds();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.primaryColor.withValues(alpha: 0.2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: selected ? AppTheme.primaryColor : Colors.transparent),
        ),
        child: Text(label,
            style: TextStyle(
                color:
                    selected ? AppTheme.primaryColor : AppTheme.textSecondary,
                fontSize: 12)),
      ),
    );
  }

  Widget _buildFeaturedSection(BuildContext context) {
    if (_featuredBuilds.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('FEATURED BUILDS',
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          SizedBox(
            height: 200,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: _featuredBuilds.length,
              itemBuilder: (context, index) {
                final build = _featuredBuilds[index];
                return InkWell(
                  onTap: () => context.go('/build/${build['id']}'),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: 180,
                    margin: const EdgeInsets.only(right: 12),
                    decoration: AppTheme.glassDecoration,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 80,
                          decoration: BoxDecoration(
                            gradient: AppTheme.primaryGradient,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Center(
                              child: Icon(Icons.build,
                                  color: Colors.white, size: 40)),
                        ),
                        const SizedBox(height: 12),
                        Text(build['buildName'] ?? 'Unknown',
                            style: Theme.of(context).textTheme.titleSmall),
                        Text('By ${build['author'] ?? 'Unknown'}',
                            style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: () {
                            final ids =
                                (build['itemIds'] as List<dynamic>?) ?? [];
                            return ids.take(4).map<Widget>((id) {
                              final intId = int.tryParse('$id') ?? 0;
                              final item = _itemsCache[intId];
                              if (item != null &&
                                  item['imageUrl']!.toString().isNotEmpty) {
                                return Image.network(
                                  item['imageUrl'],
                                  width: 18,
                                  height: 18,
                                  errorBuilder: (_, __, ___) => Icon(
                                    _itemIcon(item),
                                    size: 14,
                                    color: AppTheme.accentColor,
                                  ),
                                );
                              }
                              return Icon(
                                _itemIcon(item),
                                size: 14,
                                color: AppTheme.accentColor,
                              );
                            }).toList();
                          }(),
                        ),
                        const Spacer(),
                        Row(
                          children: [
                            const Icon(Icons.thumb_up,
                                size: 14, color: AppTheme.successColor),
                            const SizedBox(width: 4),
                            Text(
                              '${formatCompactNumber(build['upvotes'])} favorites',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: AppTheme.successColor),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBuildCard(
      BuildContext context,
      int id,
      String name,
      String hero,
      String favorites,
      String matches,
      bool isFeatured,
      List<dynamic> itemIds,
      List<dynamic> itemNames) {
    final resolvedItems = _resolveItems(itemIds, itemNames);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: AppTheme.glassDecoration,
      child: ListTile(
        contentPadding: const EdgeInsets.all(16),
        leading: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            gradient: AppTheme.primaryGradient,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.shield, color: Colors.white),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(name,
                  style: Theme.of(context).textTheme.titleSmall,
                  overflow: TextOverflow.ellipsis),
            ),
            if (isFeatured) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.accentColor.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text('FEATURED',
                    style: TextStyle(
                        color: AppTheme.accentColor,
                        fontSize: 10,
                        fontWeight: FontWeight.bold)),
              ),
            ],
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Hero: $hero', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: resolvedItems.take(3).map((item) {
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (item['imageUrl'] != null &&
                          item['imageUrl'].toString().isNotEmpty)
                        Image.network(
                          item['imageUrl'],
                          width: 12,
                          height: 12,
                          errorBuilder: (_, __, ___) => Icon(_itemIcon(item),
                              size: 12, color: AppTheme.primaryColor),
                        )
                      else
                        Icon(_itemIcon(item),
                            size: 12, color: AppTheme.primaryColor),
                      const SizedBox(width: 4),
                      Text(
                        item['name']?.toString() ?? '',
                        style: const TextStyle(
                          fontSize: 10,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(favorites,
                style: const TextStyle(
                    color: AppTheme.successColor, fontWeight: FontWeight.bold)),
            Text('favorites',
                style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        onTap: () => context.go('/build/$id'),
      ),
    );
  }
}

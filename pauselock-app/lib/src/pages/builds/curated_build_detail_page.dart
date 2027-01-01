import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';
import 'package:pauselock_app/src/theme/app_theme.dart';

class CuratedBuildDetailPage extends StatefulWidget {
  final int heroId;
  const CuratedBuildDetailPage({super.key, required this.heroId});

  @override
  State<CuratedBuildDetailPage> createState() => _CuratedBuildDetailPageState();
}

class _CuratedBuildDetailPageState extends State<CuratedBuildDetailPage> {
  Map<String, dynamic>? _hero;
  Map<String, dynamic>? _guide;
  Map<int, Map<String, dynamic>> _items = {};
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(CuratedBuildDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.heroId != widget.heroId) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final responses = await Future.wait([
        PauselockClient.getHeroById(widget.heroId),
        PauselockClient.getCuratedBuildByHero(widget.heroId),
        PauselockClient.getAllItems(),
      ]);
      if (!mounted) return;
      final guide = responses[1] as Map<String, dynamic>?;
      if (guide == null) {
        setState(() {
          _error = 'No curated build guide is available for this hero.';
          _loading = false;
        });
        return;
      }
      setState(() {
        _hero = responses[0] as Map<String, dynamic>?;
        _guide = guide;
        _items = responses[2] as Map<int, Map<String, dynamic>>;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D13),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: AppTheme.primaryColor))
            : _guide == null
                ? _errorState()
                : CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: _buildHeader()),
                      SliverToBoxAdapter(child: _buildPhases()),
                      SliverToBoxAdapter(child: _buildAbilities()),
                      SliverToBoxAdapter(child: _buildSkillOrder()),
                      SliverToBoxAdapter(child: _buildSource()),
                      const SliverToBoxAdapter(child: SizedBox(height: 48)),
                    ],
                  ),
      ),
    );
  }

  Widget _buildHeader() {
    final image = '${_hero?['bannerPortraitUrl'] ?? _hero?['iconUrl'] ?? ''}';
    final name = '${_hero?['name'] ?? 'Hero'}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 28, 32, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextButton.icon(
            onPressed: () => context.go('/builds'),
            icon: const Icon(Icons.arrow_back, size: 17),
            label: const Text('All hero builds'),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final portrait = Container(
                width: constraints.maxWidth < 650 ? 180 : 260,
                height: constraints.maxWidth < 650 ? 220 : 320,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceColor,
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(150), bottom: Radius.circular(20)),
                  border: Border.all(
                      color: AppTheme.secondaryColor.withValues(alpha: 0.5)),
                ),
                child: image.isEmpty
                    ? const Icon(Icons.person, size: 100)
                    : CachedNetworkImage(
                        imageUrl: image,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                      ),
              );
              final content = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 42,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${_guide!['buildName']}',
                    style: const TextStyle(
                        color: AppTheme.primaryColor,
                        fontSize: 18,
                        fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 24,
                    runSpacing: 12,
                    children: [
                      _metric('WIN RATE', _percent(_hero?['winRate'])),
                      _metric('PICK RATE', _percent(_hero?['pickRate'])),
                      _metric('LIVE TIER', '${_hero?['tier'] ?? '—'}'),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Text(
                    '${_guide!['description']}',
                    style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 14,
                        height: 1.6),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppTheme.secondaryColor.withValues(alpha: 0.13),
                      border: Border.all(
                          color:
                              AppTheme.secondaryColor.withValues(alpha: 0.35)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.science_outlined,
                            color: Color(0xFFAC8DFF), size: 18),
                        SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            'CURATED CANDIDATE · READY FOR PLAYTEST FEEDBACK',
                            style: TextStyle(
                                color: Color(0xFFAC8DFF),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SelectableText(
                    'In-game build ID: ${_guide!['referenceBuildId']}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700),
                  ),
                  const Text(
                    'Copy this ID into the in-game build browser. It is a reference, not a Pauselock performance claim.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                  ),
                ],
              );
              if (constraints.maxWidth < 650) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [portrait, const SizedBox(height: 20), content],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  portrait,
                  const SizedBox(width: 34),
                  Expanded(child: content),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        Text(label,
            style: const TextStyle(color: AppTheme.textMuted, fontSize: 10)),
      ],
    );
  }

  Widget _buildPhases() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_hero?['name'] ?? 'Hero'} Build',
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          const Text(
            'Follow the core progression in order. Use the optional items to adapt to the enemy team.',
            style: TextStyle(color: AppTheme.textSecondary, height: 1.5),
          ),
          const SizedBox(height: 22),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final phases = [
                for (final phase in ['early', 'mid', 'late'])
                  _phaseCard(phase, _guide!['phases'][phase]),
              ];
              if (width < 1000) {
                return Column(children: phases);
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < phases.length; i++) ...[
                    Expanded(child: phases[i]),
                    if (i < phases.length - 1) const SizedBox(width: 18),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _phaseCard(String key, Map<String, dynamic> phase) {
    final title =
        {'early': 'Early game', 'mid': 'Mid game', 'late': 'Late game'}[key]!;
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF141720),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
                  const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          _itemGroup('Core', phase['core'] as List, true),
          const SizedBox(height: 18),
          _itemGroup('Situational', phase['optional'] as List, false),
        ],
      ),
    );
  }

  Widget _itemGroup(String label, List items, bool core) {
    final cost = items.fold<int>(
        0, (sum, item) => sum + ((item as Map)['cost'] as num? ?? 0).toInt());
    return Column(
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(label,
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            Text('${items.length} items',
                style:
                    const TextStyle(color: AppTheme.textMuted, fontSize: 11)),
            Text(
              '${_number(cost)} souls',
              style: const TextStyle(
                  color: AppTheme.highlightColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const Divider(height: 18),
        for (final item in items) _itemRow(item as Map<String, dynamic>, core),
      ],
    );
  }

  Widget _itemRow(Map<String, dynamic> item, bool core) {
    final metadata = _items[item['itemId']];
    final image = '${item['imageUrl'] ?? metadata?['imageUrl'] ?? ''}';
    final name =
        '${item['name'] ?? metadata?['name'] ?? 'Unavailable item ${item['itemId']}'}';
    final category = '${item['slotType'] ?? metadata?['slotType'] ?? ''}';
    final color = switch (category) {
      'weapon' => const Color(0xFFD9AB62),
      'spirit' => const Color(0xFFAB8AEF),
      'vitality' => const Color(0xFF71C693),
      _ => AppTheme.borderColor,
    };
    final note = '${item['note'] ?? ''}';
    final cost = (item['cost'] as num?)?.toInt() ??
        (metadata?['cost'] as num?)?.toInt() ??
        0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: core ? 46 : 38,
            height: core ? 46 : 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.13),
              border: Border.all(color: color),
              borderRadius: BorderRadius.circular(6),
            ),
            child: image.isEmpty
                ? Icon(Icons.inventory_2, color: color, size: 20)
                : CachedNetworkImage(imageUrl: image, fit: BoxFit.cover),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 13),
                ),
                if (note.isNotEmpty)
                  Text(
                    note,
                    style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 11,
                        height: 1.35),
                  ),
                if ('${item['imbueAbility'] ?? ''}'.isNotEmpty)
                  Text(
                    'Imbue: ${item['imbueAbility']}',
                    style:
                        const TextStyle(color: Color(0xFFAC8DFF), fontSize: 10),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            _number(cost),
            style: const TextStyle(
                color: AppTheme.highlightColor,
                fontSize: 11,
                fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _buildAbilities() {
    final abilities = _guide!['abilities'] as Map<String, dynamic>;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 26, 32, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_hero?['name'] ?? 'Hero'} abilities',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          const Text(
            'Base ability effects and their three upgrade tiers.',
            style: TextStyle(color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 18),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoColumns = constraints.maxWidth >= 750;
              final cardWidth = twoColumns
                  ? (constraints.maxWidth - 16) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  for (var i = 1; i <= 4; i++)
                    SizedBox(
                      width: cardWidth,
                      child: _abilityCard('Ability $i', abilities['ability$i']),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _abilityCard(String slot, Map<String, dynamic> ability) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF141720),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${ability['name']}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            '$slot · ${ability['cooldown']} cooldown',
            style: const TextStyle(color: AppTheme.primaryColor, fontSize: 11),
          ),
          const SizedBox(height: 10),
          Text(
            '${ability['description']}',
            style: const TextStyle(
                color: AppTheme.textSecondary, fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final stat in ability['stats'] as List)
                Text(
                  '${stat['label']}: ${stat['value']}',
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
            ],
          ),
          const SizedBox(height: 14),
          for (final tier in ability['tiers'] as List)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'T${tier['tier']}  ',
                      style: const TextStyle(
                          color: AppTheme.primaryColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text: '${tier['description']}',
                      style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 11,
                          height: 1.3),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSkillOrder() {
    final order = _guide!['skillOrder'] as List;
    final abilities = _guide!['abilities'] as Map<String, dynamic>;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 30, 32, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_hero?['name'] ?? 'Hero'} skill order',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 8),
          const Text(
            'Levels 1–16. Square markers unlock abilities; diamonds are upgrade tiers.',
            style: TextStyle(color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 18),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < order.length; i++)
                  _skillLevel(i + 1, order[i], abilities),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _skillLevel(
      int level, Map<String, dynamic> skill, Map<String, dynamic> abilities) {
    final ability = abilities[skill['ability']];
    final unlock = skill['unlock'] == true;
    return Container(
      width: 76,
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: unlock ? AppTheme.surfaceColorMedium : const Color(0xFF141720),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: unlock ? AppTheme.primaryColor : AppTheme.borderColor,
        ),
      ),
      child: Column(
        children: [
          Text('LEVEL $level',
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 9)),
          const SizedBox(height: 8),
          Text(
            '${ability['name']}',
            maxLines: 2,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Text(
            unlock ? 'UNLOCK' : 'T${skill['tier']}',
            style: TextStyle(
              color: unlock ? AppTheme.primaryColor : const Color(0xFFAC8DFF),
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSource() {
    final source = _guide!['source'] as Map<String, dynamic>;
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 30, 32, 0),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Build research and iteration',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              'Initial recommendation structure researched from ${source['name']}. '
              'Live hero metrics come from the Deadlock API. These are starting points for your in-game testing—not verified best-build claims.',
              style:
                  const TextStyle(color: AppTheme.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 6),
            SelectableText(
              '${source['url']}',
              style: const TextStyle(color: Color(0xFFAC8DFF), fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  String _percent(dynamic value) =>
      value is num ? '${value.toStringAsFixed(1)}%' : '—';

  String _number(int value) {
    final digits = '$value';
    return digits.replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (match) => '${match[1]},');
  }

  Widget _errorState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.menu_book_outlined,
              size: 46, color: AppTheme.textMuted),
          const SizedBox(height: 16),
          Text(_error ?? 'Build guide unavailable',
              textAlign: TextAlign.center),
          const SizedBox(height: 18),
          ElevatedButton(onPressed: _load, child: const Text('Try again')),
          TextButton(
              onPressed: () => context.go('/builds'),
              child: const Text('All hero builds')),
        ],
      ),
    );
  }
}

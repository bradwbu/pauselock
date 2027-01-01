import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pauselock_app/src/theme/app_theme.dart';
import 'package:pauselock_app/src/services/local_storage_service.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';
import 'package:pauselock_app/src/services/auth_service.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  int? _accountId;
  Map<String, dynamic>? _playerStats;
  List<Map<String, dynamic>> _favoriteHeroes = [];
  List<Map<String, dynamic>> _favoriteBuilds = [];
  bool _isLoading = true;
  String? _error;
  int _selectedTab = 0;

  static const List<String> _tabs = [
    'OVERVIEW',
    'HEROES',
    'MATCHES',
    'SETTINGS'
  ];

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      _accountId = LocalStorageService.getAccountId();
      if (_accountId == null && AuthService.isLoggedIn) {
        _accountId = AuthService.currentUser?['steamAccountId'];
      }
      if (_accountId != null) {
        _playerStats = await PauselockClient.getPlayerStats(_accountId!);
      }
      final heroIds = LocalStorageService.getFavoriteHeroes();
      final buildIds = LocalStorageService.getFavoriteBuilds();
      final heroes = <Map<String, dynamic>>[];
      for (final id in heroIds) {
        final hero = await PauselockClient.getHeroById(id);
        if (hero != null) heroes.add(hero);
      }
      final builds = <Map<String, dynamic>>[];
      for (final id in buildIds) {
        final build = await PauselockClient.getBuildById(id);
        if (build != null) builds.add(build);
      }
      if (mounted) {
        setState(() {
          _favoriteHeroes = heroes;
          _favoriteBuilds = builds;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to load profile.';
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        backgroundColor: AppTheme.backgroundColor,
        body: Center(
            child: CircularProgressIndicator(color: AppTheme.highlightColor)),
      );
    }
    if (_error != null) return _buildErrorState();

    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(),
          _buildTabBar(),
          Expanded(child: _buildTabContent()),
        ],
      ),
    );
  }

  // ─── HEADER ────────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    final isLoggedIn = AuthService.isLoggedIn;
    final username = AuthService.currentUser?['username'] ?? '';
    final role = AuthService.currentUser?['role'] ?? '';
    final playerName = _playerStats?['playerName']?.toString() ?? '';
    final avatarUrl = _playerStats?['avatarUrl']?.toString() ?? '';
    final rank = _playerStats?['rank'] ?? 0;
    final rankName = _getRankName(rank);
    final wins = _playerStats?['wins'] ?? 0;
    final losses = _playerStats?['losses'] ?? 0;
    final winRate = (_playerStats?['winRate'] ?? 0.0) as num;
    final kda = _playerStats?['kda']?.toString() ?? '—';
    final totalMatches = _playerStats?['totalMatches'] ?? 0;

    return Container(
      color: AppTheme.surfaceColor,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Avatar ──────────────────────────────────────────────────────
              _buildAvatar(avatarUrl, rank > 0 ? '$rank' : null),
              const SizedBox(width: 16),

              // ── Name + badges ────────────────────────────────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          playerName.isNotEmpty
                              ? playerName
                              : (username.isNotEmpty ? username : 'Guest'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (isLoggedIn && role.isNotEmpty)
                          _buildRoleBadge(role),
                      ],
                    ),
                    const SizedBox(height: 6),
                    // Rank row
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color:
                                AppTheme.primaryColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: AppTheme.primaryColor
                                    .withValues(alpha: 0.5),
                                width: 1),
                          ),
                          child: Center(
                            child: Text(
                              rank > 0 ? '$rank' : '—',
                              style: const TextStyle(
                                color: AppTheme.primaryColor,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              rankName,
                              style: const TextStyle(
                                color: AppTheme.primaryColor,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (_playerStats != null)
                              Text(
                                '$wins W  /  $losses L',
                                style: const TextStyle(
                                    color: AppTheme.textMuted, fontSize: 10),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ── Right side: rank stats + top heroes ─────────────────────────
              if (_playerStats != null)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Rank cluster
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _buildHeaderStatCluster('WIN RATE',
                            '${winRate.round()}%', AppTheme.highlightColor),
                        const SizedBox(height: 10),
                        _buildHeaderStatCluster(
                            'KDA', kda, AppTheme.accentColor),
                        const SizedBox(height: 10),
                        _buildHeaderStatCluster(
                            'MATCHES', '$totalMatches', AppTheme.textSecondary),
                      ],
                    ),
                    const SizedBox(width: 24),
                    // Top heroes
                    if (_favoriteHeroes.isNotEmpty) _buildTopHeroesPanel(),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _buildAvatar(String avatarUrl, String? rankLabel) {
    return Stack(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppTheme.borderColor, width: 1.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: avatarUrl.isNotEmpty
                ? Image.network(
                    avatarUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _avatarPlaceholder(),
                  )
                : _avatarPlaceholder(),
          ),
        ),
        if (rankLabel != null)
          Positioned(
            bottom: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: const BoxDecoration(
                color: AppTheme.primaryColor,
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(4),
                  bottomRight: Radius.circular(5),
                ),
              ),
              child: Text(
                rankLabel,
                style: const TextStyle(
                    color: Colors.black,
                    fontSize: 9,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ),
      ],
    );
  }

  Widget _avatarPlaceholder() {
    return Container(
      color: AppTheme.surfaceColorMedium,
      child: const Icon(Icons.person, color: Colors.white38, size: 36),
    );
  }

  Widget _buildRoleBadge(String role) {
    final isAdmin = role == 'admin';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: (isAdmin ? AppTheme.errorColor : AppTheme.primaryColor)
            .withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(
          color: (isAdmin ? AppTheme.errorColor : AppTheme.primaryColor)
              .withValues(alpha: 0.5),
          width: 1,
        ),
      ),
      child: Text(
        role.toUpperCase(),
        style: TextStyle(
          color: isAdmin ? AppTheme.errorColor : AppTheme.primaryColor,
          fontSize: 9,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.8,
        ),
      ),
    );
  }

  Widget _buildHeaderStatCluster(String label, String value, Color valueColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          label,
          style: const TextStyle(
              color: AppTheme.textMuted, fontSize: 9, letterSpacing: 0.8),
        ),
        Text(
          value,
          style: TextStyle(
            color: valueColor,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
      ],
    );
  }

  Widget _buildTopHeroesPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'TOP HEROES',
          style: TextStyle(
              color: AppTheme.textMuted, fontSize: 9, letterSpacing: 1),
        ),
        const SizedBox(height: 4),
        ..._favoriteHeroes.take(3).map((hero) => Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: Image.network(
                      hero['iconUrl'] ?? '',
                      width: 26,
                      height: 26,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        width: 26,
                        height: 26,
                        color: AppTheme.surfaceColorMedium,
                        child: const Icon(Icons.person,
                            size: 14, color: Colors.white38),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hero['name']?.toString() ?? '',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600),
                      ),
                      const Text(
                        'Favorite',
                        style:
                            TextStyle(color: AppTheme.textMuted, fontSize: 9),
                      ),
                    ],
                  ),
                ],
              ),
            )),
      ],
    );
  }

  // ─── TAB BAR ───────────────────────────────────────────────────────────────

  Widget _buildTabBar() {
    return Container(
      color: AppTheme.surfaceColor,
      child: Column(
        children: [
          Container(height: 1, color: AppTheme.borderColor),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: List.generate(_tabs.length, (i) {
                final isActive = _selectedTab == i;
                return GestureDetector(
                  onTap: () => setState(() => _selectedTab = i),
                  child: Container(
                    margin: const EdgeInsets.only(right: 2),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: isActive
                              ? AppTheme.highlightColor
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                    child: Text(
                      _tabs[i],
                      style: TextStyle(
                        color: isActive
                            ? AppTheme.highlightColor
                            : AppTheme.textSecondary,
                        fontSize: 12,
                        fontWeight:
                            isActive ? FontWeight.w700 : FontWeight.w500,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  // ─── TAB CONTENT ───────────────────────────────────────────────────────────

  Widget _buildTabContent() {
    switch (_selectedTab) {
      case 0:
        return _buildOverviewTab();
      case 1:
        return _buildHeroesTab();
      case 2:
        return _buildMatchesTab();
      case 3:
        return _buildSettingsTab();
      default:
        return _buildOverviewTab();
    }
  }

  // ─── OVERVIEW TAB ──────────────────────────────────────────────────────────

  Widget _buildOverviewTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth > 680;
          if (isWide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: _buildOverviewMain()),
                const SizedBox(width: 12),
                SizedBox(width: 260, child: _buildOverviewSidebar()),
              ],
            );
          }
          return Column(children: [
            _buildOverviewMain(),
            const SizedBox(height: 12),
            _buildOverviewSidebar(),
          ]);
        },
      ),
    );
  }

  Widget _buildOverviewMain() {
    final wins = _playerStats?['wins'] ?? 0;
    final losses = _playerStats?['losses'] ?? 0;
    final winRate = (_playerStats?['winRate'] ?? 0.0) as num;
    final kda = _playerStats?['kda']?.toString() ?? '—';
    final rank = _playerStats?['rank'] ?? 0;

    return Column(
      children: [
        // ── Key stats row ──────────────────────────────────────────────────────
        if (_playerStats != null) ...[
          Row(
            children: [
              Expanded(
                  child: _buildBigStatCard('WIN RATE', '${winRate.round()}%',
                      '$wins W — $losses L', AppTheme.highlightColor)),
              const SizedBox(width: 8),
              Expanded(
                  child: _buildBigStatCard('KDA RATIO', kda,
                      'Kills / Deaths / Assists', AppTheme.accentColor)),
              const SizedBox(width: 8),
              Expanded(
                  child: _buildBigStatCard(
                      'RANK',
                      _getRankName(rank),
                      rank > 0 ? 'Tier $rank' : 'Unranked',
                      AppTheme.primaryColor)),
            ],
          ),
          const SizedBox(height: 12),
        ],

        // ── Detailed stats panels ──────────────────────────────────────────────
        if (_playerStats != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                  child: _buildStatsPanel('MATCHES', [
                _statEntry(
                    'Total Matches', '${_playerStats!['totalMatches'] ?? 0}'),
                _statEntry('Wins', '${_playerStats!['wins'] ?? 0}',
                    AppTheme.highlightColor),
                _statEntry('Losses', '${_playerStats!['losses'] ?? 0}',
                    AppTheme.errorColor),
                _statEntry(
                    'Win Rate',
                    '${winRate.round()}%',
                    winRate >= 50
                        ? AppTheme.highlightColor
                        : AppTheme.errorColor),
              ])),
              const SizedBox(width: 8),
              Expanded(
                  child: _buildStatsPanel('COMBAT', [
                _statEntry('KDA', kda, AppTheme.accentColor),
                _statEntry('Rank', _getRankName(rank), AppTheme.primaryColor),
                if (_playerStats!['badgeLevel'] != null)
                  _statEntry('Badge Level', '${_playerStats!['badgeLevel']}',
                      AppTheme.warningColor),
                if (_playerStats!['hoursPlayed'] != null)
                  _statEntry('Hours Played', '${_playerStats!['hoursPlayed']}h',
                      AppTheme.textSecondary),
              ])),
            ],
          ),

        if (_playerStats == null) ...[
          const SizedBox(height: 24),
          _buildLinkAccountCard(),
        ],

        // ── Saved Builds ───────────────────────────────────────────────────────
        if (_favoriteBuilds.isNotEmpty) ...[
          const SizedBox(height: 12),
          _buildSavedBuildsPanel(),
        ],
      ],
    );
  }

  Widget _buildBigStatCard(
      String label, String value, String subtitle, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: AppTheme.cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.borderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 9,
                letterSpacing: 1,
                fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
                color: color,
                fontSize: 26,
                fontWeight: FontWeight.w800,
                height: 1),
          ),
          const SizedBox(height: 3),
          Text(
            subtitle,
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsPanel(String title, List<Widget> rows) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.borderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
                color: AppTheme.highlightColor,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8),
          ),
          const SizedBox(height: 10),
          ...rows,
        ],
      ),
    );
  }

  Widget _statEntry(String label, String value, [Color? valueColor]) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style:
                  const TextStyle(color: AppTheme.textSecondary, fontSize: 11)),
          Text(value,
              style: TextStyle(
                  color: valueColor ?? Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _buildLinkAccountCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppTheme.cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.borderColor, width: 1),
      ),
      child: Column(
        children: [
          const Icon(Icons.link_off, color: AppTheme.textMuted, size: 36),
          const SizedBox(height: 12),
          const Text(
            'No Steam account linked',
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
          ),
          const SizedBox(height: 4),
          const Text(
            'Link your Steam account to see stats, rank, and match history.',
            style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: () => context.go('/account'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.highlightColor,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              textStyle:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
            ),
            child: const Text('LINK STEAM ACCOUNT'),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedBuildsPanel() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.borderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('SAVED BUILDS',
                  style: TextStyle(
                      color: AppTheme.highlightColor,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8)),
              GestureDetector(
                onTap: () => context.go('/builds'),
                child: const Text('Browse all',
                    style:
                        TextStyle(color: AppTheme.accentColor, fontSize: 10)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ..._favoriteBuilds.take(5).map((build) => _buildBuildRow(build)),
        ],
      ),
    );
  }

  Widget _buildBuildRow(Map<String, dynamic> build) {
    return GestureDetector(
      onTap: () => context.go('/build/${build['id']}'),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.surfaceColorMedium,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            const Icon(Icons.construction,
                color: AppTheme.primaryColor, size: 14),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(build['buildName']?.toString() ?? '',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w500)),
                  Text(build['heroName']?.toString() ?? '',
                      style: const TextStyle(
                          color: AppTheme.textMuted, fontSize: 10)),
                ],
              ),
            ),
            GestureDetector(
              onTap: () async {
                await LocalStorageService.removeFavoriteBuild(build['id']);
                _loadProfile();
              },
              child:
                  const Icon(Icons.close, size: 12, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewSidebar() {
    return Column(
      children: [
        // ── Top Heroes ─────────────────────────────────────────────────────────
        if (_favoriteHeroes.isNotEmpty) ...[
          _buildSidebarPanel(
            'HERO POOL',
            Column(
              children: [
                ..._favoriteHeroes.take(5).map((hero) => _buildHeroRow(hero)),
                const SizedBox(height: 4),
                GestureDetector(
                  onTap: () => context.go('/heroes'),
                  child: const Text(
                    'Browse Heroes →',
                    style: TextStyle(color: AppTheme.accentColor, fontSize: 10),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // ── Quick actions ──────────────────────────────────────────────────────
        _buildSidebarPanel(
          'QUICK ACTIONS',
          Column(
            children: [
              if (_accountId != null)
                _buildActionTile(
                    Icons.bar_chart,
                    'Full Stats',
                    'Match history & analytics',
                    () => context.go('/stats/$_accountId')),
              _buildActionTile(Icons.person_outline, 'Edit Profile',
                  'Update name and email', () => context.go('/account')),
              _buildActionTile(Icons.link, 'Steam Link',
                  'Manage Steam connection', () => context.go('/account')),
              if (AuthService.isAdmin)
                _buildActionTile(Icons.admin_panel_settings, 'Admin Panel',
                    'Manage site content', () => context.go('/admin')),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSidebarPanel(String title, Widget child) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.borderColor, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: const TextStyle(
                  color: AppTheme.highlightColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _buildHeroRow(Map<String, dynamic> hero) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Image.network(
              hero['iconUrl'] ?? '',
              width: 30,
              height: 30,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => Container(
                width: 30,
                height: 30,
                color: AppTheme.surfaceColorMedium,
                child:
                    const Icon(Icons.person, size: 16, color: Colors.white38),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              hero['name']?.toString() ?? '',
              style:
                  const TextStyle(color: AppTheme.textSecondary, fontSize: 11),
            ),
          ),
          GestureDetector(
            onTap: () async {
              await LocalStorageService.removeFavoriteHero(hero['id']);
              _loadProfile();
            },
            child: const Icon(Icons.close, size: 12, color: AppTheme.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildActionTile(
      IconData icon, String title, String subtitle, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.surfaceColorMedium,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Icon(icon, color: AppTheme.primaryColor, size: 14),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w500)),
                  Text(subtitle,
                      style: const TextStyle(
                          color: AppTheme.textMuted, fontSize: 9)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right,
                color: AppTheme.textMuted, size: 14),
          ],
        ),
      ),
    );
  }

  // ─── HEROES TAB ────────────────────────────────────────────────────────────

  Widget _buildHeroesTab() {
    if (_favoriteHeroes.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.people_outline,
                color: AppTheme.textMuted, size: 48),
            const SizedBox(height: 12),
            const Text('No favorite heroes yet',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            const Text('Favorite heroes from the Heroes page.',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => context.go('/heroes'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.highlightColor,
                foregroundColor: Colors.black,
              ),
              child: const Text('Browse Heroes'),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        // Table header
        Container(
          color: AppTheme.surfaceColor,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              const SizedBox(width: 36),
              const Expanded(
                flex: 3,
                child: Text('HERO',
                    style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8)),
              ),
              _tableHeader('WIN RATE', flex: 2),
              _tableHeader('GAMES', flex: 1),
              _tableHeader('KDA', flex: 1),
              const SizedBox(width: 32),
            ],
          ),
        ),
        Container(height: 1, color: AppTheme.borderColor),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: _favoriteHeroes.length,
            separatorBuilder: (_, __) => Container(
                height: 1, color: AppTheme.borderColor.withValues(alpha: 0.4)),
            itemBuilder: (context, index) {
              final hero = _favoriteHeroes[index];
              return _buildHeroTableRow(hero, index);
            },
          ),
        ),
      ],
    );
  }

  Widget _tableHeader(String label, {int flex = 1}) {
    return Expanded(
      flex: flex,
      child: Text(
        label,
        textAlign: TextAlign.right,
        style: const TextStyle(
            color: AppTheme.textMuted,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8),
      ),
    );
  }

  Widget _buildHeroTableRow(Map<String, dynamic> hero, int index) {
    return GestureDetector(
      onTap: () => context.go('/heroes/${hero['id']}'),
      child: Container(
        color: index.isEven
            ? Colors.transparent
            : AppTheme.surfaceColor.withValues(alpha: 0.3),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Image.network(
                hero['iconUrl'] ?? '',
                width: 30,
                height: 30,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  width: 30,
                  height: 30,
                  color: AppTheme.surfaceColorMedium,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: Text(
                hero['name']?.toString() ?? '',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w500),
              ),
            ),
            // Win rate placeholder
            const Expanded(
              flex: 2,
              child: Text(
                '—',
                textAlign: TextAlign.right,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
              ),
            ),
            // Games placeholder
            const Expanded(
              flex: 1,
              child: Text(
                '—',
                textAlign: TextAlign.right,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
              ),
            ),
            // KDA placeholder
            const Expanded(
              flex: 1,
              child: Text(
                '—',
                textAlign: TextAlign.right,
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () async {
                await LocalStorageService.removeFavoriteHero(hero['id']);
                _loadProfile();
              },
              child:
                  const Icon(Icons.close, size: 13, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  // ─── MATCHES TAB ──────────────────────────────────────────────────────────

  Widget _buildMatchesTab() {
    if (_accountId == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppTheme.surfaceColorMedium,
                ),
                child: const Icon(Icons.link_off,
                    color: AppTheme.textMuted, size: 32),
              ),
              const SizedBox(height: 16),
              const Text('Steam account not linked',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              const Text(
                'Connect your Steam account to access your match history, hero stats, and performance analytics.',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () => context.go('/account'),
                icon: const Icon(Icons.link, size: 16),
                label: const Text('LINK STEAM ACCOUNT'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.highlightColor,
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  textStyle: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          // Banner card
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.cardColor,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: AppTheme.highlightColor.withValues(alpha: 0.3),
                  width: 1),
            ),
            child: Row(
              children: [
                const Icon(Icons.sports_esports,
                    color: AppTheme.highlightColor, size: 28),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Match History Available',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 14)),
                      Text(
                          'View your full stats, match history, and performance data.',
                          style: TextStyle(
                              color: AppTheme.textSecondary, fontSize: 11)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: () => context.go('/stats/$_accountId'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.highlightColor,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    textStyle: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 11),
                  ),
                  child: const Text('VIEW STATS'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Shortcuts grid
          Row(
            children: [
              Expanded(
                  child: _buildMatchShortcut(
                      Icons.bar_chart,
                      'Performance',
                      'Win rates & trends',
                      () => context.go('/stats/$_accountId'))),
              const SizedBox(width: 8),
              Expanded(
                  child: _buildMatchShortcut(
                      Icons.people,
                      'Heroes',
                      'Hero-specific data',
                      () => context.go('/stats/$_accountId'))),
              const SizedBox(width: 8),
              Expanded(
                  child: _buildMatchShortcut(
                      Icons.history,
                      'History',
                      'Recent matches',
                      () => context.go('/stats/$_accountId'))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMatchShortcut(
      IconData icon, String title, String subtitle, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: AppTheme.cardColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppTheme.borderColor, width: 1),
        ),
        child: Column(
          children: [
            Icon(icon, color: AppTheme.primaryColor, size: 22),
            const SizedBox(height: 8),
            Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(subtitle,
                style: const TextStyle(color: AppTheme.textMuted, fontSize: 10),
                textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  // ─── SETTINGS TAB ──────────────────────────────────────────────────────────

  Widget _buildSettingsTab() {
    if (!AuthService.isLoggedIn) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock_outline, color: AppTheme.textMuted, size: 40),
            const SizedBox(height: 12),
            const Text('Sign in to manage your account',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            const Text('Create an account to save builds and track your stats.',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => context.go('/auth'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryColor,
                foregroundColor: Colors.white,
              ),
              child: const Text('SIGN IN'),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Account section ──────────────────────────────────────────────────
          _buildSettingsSection('ACCOUNT', [
            _buildSettingsTile(Icons.person_outline, 'Edit Profile',
                'Change display name and email', () => context.go('/account')),
            _buildSettingsTile(Icons.lock_outline, 'Change Password',
                'Update your password', () => context.go('/account')),
          ]),
          const SizedBox(height: 12),

          // ── Game section ─────────────────────────────────────────────────────
          _buildSettingsSection('GAME', [
            _buildSettingsTile(
                Icons.link,
                'Steam Account',
                'Link or unlink your Steam profile',
                () => context.go('/account')),
            if (_accountId != null)
              _buildSettingsTile(
                  Icons.bar_chart,
                  'My Stats',
                  'View full match history',
                  () => context.go('/stats/$_accountId')),
          ]),

          if (AuthService.isAdmin) ...[
            const SizedBox(height: 12),
            _buildSettingsSection('ADMIN', [
              _buildSettingsTile(Icons.admin_panel_settings, 'Admin Panel',
                  'Manage site content and users', () => context.go('/admin')),
            ]),
          ],

          const SizedBox(height: 20),
          // ── Sign out ─────────────────────────────────────────────────────────
          GestureDetector(
            onTap: () async {
              await AuthService.logout();
              _loadProfile();
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 13),
              decoration: BoxDecoration(
                color: AppTheme.errorColor.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                    color: AppTheme.errorColor.withValues(alpha: 0.25),
                    width: 1),
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.logout, color: AppTheme.errorColor, size: 15),
                  SizedBox(width: 8),
                  Text('SIGN OUT',
                      style: TextStyle(
                          color: AppTheme.errorColor,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          letterSpacing: 0.8)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsSection(String title, List<Widget> tiles) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            title,
            style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: AppTheme.cardColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppTheme.borderColor, width: 1),
          ),
          child: Column(
            children: List.generate(
                tiles.length,
                (i) => Column(
                      children: [
                        tiles[i],
                        if (i < tiles.length - 1)
                          const ColoredBox(
                              color: AppTheme.borderColor,
                              child:
                                  SizedBox(height: 1, width: double.infinity)),
                      ],
                    )),
          ),
        ),
      ],
    );
  }

  Widget _buildSettingsTile(
      IconData icon, String title, String subtitle, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Icon(icon, color: AppTheme.primaryColor, size: 16),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13)),
                  Text(subtitle,
                      style: const TextStyle(
                          color: AppTheme.textMuted, fontSize: 11)),
                ],
              ),
            ),
            const Icon(Icons.chevron_right,
                color: AppTheme.textMuted, size: 16),
          ],
        ),
      ),
    );
  }

  // ─── HELPERS ───────────────────────────────────────────────────────────────

  String _getRankName(int rank) {
    const names = {
      2: 'Initiate',
      3: 'Seeker',
      4: 'Alchemist',
      5: 'Ritualist',
      6: 'Emissary',
      7: 'Archon',
      8: 'Oracle',
      9: 'Phantom',
      10: 'Ascendant',
      11: 'Eternus',
    };
    return names[rank] ?? 'Unranked';
  }

  Widget _buildErrorState() {
    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline,
                color: AppTheme.errorColor, size: 40),
            const SizedBox(height: 12),
            const Text('Failed to load profile',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 14)),
            const SizedBox(height: 4),
            Text(_error ?? '',
                style: const TextStyle(
                    color: AppTheme.textSecondary, fontSize: 12)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadProfile,
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryColor,
                  foregroundColor: Colors.white),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

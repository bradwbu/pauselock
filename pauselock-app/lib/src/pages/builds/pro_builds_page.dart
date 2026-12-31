import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:pauselock_app/src/services/pauselock_client.dart';
import 'package:pauselock_app/src/theme/app_theme.dart';
import 'package:pauselock_app/src/widgets/live_refresh_header.dart';

class ProBuildsPage extends StatefulWidget {
  const ProBuildsPage({super.key});

  @override
  State<ProBuildsPage> createState() => _ProBuildsPageState();
}

class _ProBuildsPageState extends State<ProBuildsPage> {
  bool _isLoading = true;
  List<dynamic> _builds = [];
  bool _isRefreshing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _fetchFeaturedBuilds();
  }

  Future<void> _fetchFeaturedBuilds({bool forceRefresh = false}) async {
    if (_isRefreshing) return;
    setState(() {
      _isLoading = _builds.isEmpty;
      _isRefreshing = forceRefresh;
      _error = null;
    });
    try {
      if (forceRefresh) {
        await PauselockClient.getAllHeroes(forceRefresh: true);
      }
      final builds = await PauselockClient.getFeaturedBuilds(limit: 20);
      if (!mounted) return;
      setState(() {
        _builds = builds ?? [];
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Featured Builds'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _isRefreshing
                ? null
                : () => _fetchFeaturedBuilds(forceRefresh: true),
          )
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor))
          : _error != null
              ? Center(child: Text('Live data unavailable: $_error'))
              : _builds.isEmpty
                  ? const Center(
                      child: Text('No featured builds available at this time.'),
                    )
              : Column(
                  children: [
                    LiveRefreshHeader(
                      refreshedAt: null,
                      isRefreshing: _isRefreshing,
                      onRefresh: () => _fetchFeaturedBuilds(forceRefresh: true),
                    ),
                    Expanded(
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _builds.length,
                        itemBuilder: _buildCard,
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildCard(BuildContext context, int index) {
    final build = _builds[index];

    final buildName = build['buildName'] ?? 'Unknown Build';
    final author = build['author'] ?? 'Community author';
    final favorites = build['upvotes'] ?? 0;
    final weeklyFavorites = build['weeklyFavorites'] ?? 0;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => context.push('/build/${build['id']}'),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  build['heroIconUrl']?.toString() ?? '',
                  width: 60,
                  height: 60,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    width: 60,
                    height: 60,
                    child: Icon(Icons.person),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(buildName,
                        style: Theme.of(context).textTheme.titleMedium),
                    Text('By $author',
                        style: Theme.of(context).textTheme.bodyMedium),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$favorites favorites',
                      style: const TextStyle(
                          color: AppTheme.successColor,
                          fontWeight: FontWeight.bold)),
                  if (weeklyFavorites > 0)
                    Text('$weeklyFavorites this week',
                        style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              const SizedBox(width: 16),
              const Icon(Icons.chevron_right, color: Colors.white54),
            ],
          ),
        ),
      ),
    );
  }
}

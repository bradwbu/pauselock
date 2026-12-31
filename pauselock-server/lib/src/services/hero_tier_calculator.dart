/// Deterministic hero tiers derived exclusively from wins and losses.
///
/// A 1,000-match, 50% prior reduces the impact of tiny samples while
/// preserving the ordering of actual results. The prior is not returned as
/// observed wins, losses, matches, or win rate.
class HeroTierCalculator {
  static const priorMatches = 1000;

  static const thresholds = {
    'S+': 54.0,
    'S': 52.0,
    'A': 50.0,
    'B': 47.0,
  };

  static String? classify(int wins, int losses) {
    final completed = wins + losses;
    if (completed <= 0) return null;
    final score = scoreFor(wins, losses);
    if (score >= thresholds['S+']!) return 'S+';
    if (score >= thresholds['S']!) return 'S';
    if (score >= thresholds['A']!) return 'A';
    if (score >= thresholds['B']!) return 'B';
    return 'C';
  }

  static double scoreFor(int wins, int losses) {
    final completed = wins + losses;
    if (completed <= 0) return 0;
    return (wins + priorMatches * 0.5) * 100 / (completed + priorMatches);
  }

  static double? observedWinRate(int wins, int losses) {
    final completed = wins + losses;
    return completed <= 0 ? null : wins * 100 / completed;
  }
}

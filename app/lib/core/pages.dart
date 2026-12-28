enum PageId {
  home('Home', 'home', {}),
  system('System', 'system', {'system', 'network'}),
  claude('Claude', 'claude', {'claude'}),
  calendar('Calendar', 'calendar', {'calendar'}),
  zoho('Zoho', 'ticket', {'zoho'}), // Liquid only, where it takes Calendar's place
  weather('Weather', 'weather', {}),
  music('Music', 'music', {'media', 'shortcuts', 'media.beat'}), // shortcuts: the laptop's volume; media.beat: the cat dances
  hotspot('Hotspot', 'hotspot', {'hotspot'}),
  house('House', 'house', {'house'}), // Liquid only: the batteries at home and Homeflix
  timer('Timer', 'timer', {}),
  slack('Slack', 'slack', {'slack'}),
  github('GitHub', 'github', {'github', 'gitlab'}),
  shortcuts('Shortcuts', 'shortcuts', {'shortcuts'}),
  pet('Pet', 'paw', {});

  const PageId(this.label, this.icon, this.topics);
  final String label;

  /// Key into the icon set (lib/ui/icons.dart).
  final String icon;

  /// Agent topics this page needs in addition to [homeTopics].
  final Set<String> topics;
}

/// Always subscribed so Home stays current. github is included because some themes' Home
/// pages use it (Diorama's plant); slack because a new message opens the Slack page from
/// anywhere. Both are cheap (GitHub is cached for 15 min; Slack only sends on new messages).
/// claude.ask: Claude Code waiting on you shows a banner on every page.
/// zoho: Liquid's Home has the Zoho timer card.
const homeTopics = {'system', 'claude', 'media', 'calendar', 'github', 'slack', 'headphones', 'pet', 'claude.ask', 'zoho'};

Set<String> topicsFor(PageId p) => {...homeTopics, ...p.topics};

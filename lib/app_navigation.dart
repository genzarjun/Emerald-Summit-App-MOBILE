import 'package:flutter/foundation.dart';

/// The selected bottom-nav tab index, hoisted to a global so non-widget code
/// (e.g. the announcements Realtime handler tapping the in-app banner) can
/// switch tabs. [RootNav] both drives and reflects this.
final ValueNotifier<int> rootTab = ValueNotifier<int>(0);

// Tab indices in [RootNav], in bottom-bar order. Kept here (not as bare
// literals) so dashboard shortcuts and the banner tap stay correct if the bar
// is ever reordered.
const int kHomeTabIndex = 0;
const int kScheduleTabIndex = 1;
const int kDiscoverTabIndex = 2;
const int kNewsTabIndex = 3;
const int kArchieTabIndex = 4;

/// Shows the Ask Archie tab and its chat. While false there is no Archie tab
/// at all. To turn it on, switch the server on too (`ARCHIE_ENABLED`): follow
/// the README's "Archie chat" steps first.
const bool kArchieChatEnabled = false;

/// Opens the bell's Notifications list from code outside the widget tree (the
/// in-app banner for a personal notice). [RootNav] sets it; null before then.
VoidCallback? openNotifications;

/// Opens News from code outside the widget tree (a tapped push or in-app
/// banner), closing whatever is open on top of the tabs so the post shows.
/// [RootNav] sets it; null before then.
VoidCallback? openNews;

/// A tab's name for diagnostics ("Home", "Schedule", …).
String tabName(int index) => switch (index) {
      kHomeTabIndex => 'Home',
      kScheduleTabIndex => 'Schedule',
      kDiscoverTabIndex => 'Explore',
      kNewsTabIndex => 'Announcements',
      kArchieTabIndex => 'Ask Archie',
      _ => '$index',
    };

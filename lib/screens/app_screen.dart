import '../basic/offline_downloads.dart';
import '../configs/download_ongoing_notification.dart';
import 'dart:async';
import '../basic/web_dav_sync.dart';
import 'package:flutter/material.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';
import 'package:jasmine/configs/versions.dart';
import 'package:jasmine/screens/browser_screen.dart';
import 'package:jasmine/screens/bookshelf_screen.dart';
import 'package:jasmine/screens/comic_search_screen.dart';
import 'package:jasmine/screens/components/floating_search_bar.dart';

import 'components/comic_floating_search_bar.dart';

class AppScreen extends StatefulWidget {
  const AppScreen({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _AppScreenState();
}

class _AppScreenState extends State<AppScreen> {
  final _searchBarController = FloatingSearchBarController();
  bool _offlineActive = false;

  void _onOfflineChanged() {
    final active = offlineDownloads.books.values.any(
      (book) => book.state == '下载中' || book.state == '等待下载',
    );
    if (active == _offlineActive) return;
    _offlineActive = active;
    // Page progress can arrive every 150ms. Only start/stop transitions wake
    // the notification poller; normal progress uses its existing 2s cadence.
    unawaited(syncDownloadOngoingNotification());
  }

  late final List<AppScreenData> _screens = [
    AppScreenData(
      BrowserScreenWrapper(searchBarController: _searchBarController),
      '浏览',
      const Icon(TablerIcons.book),
      const Icon(TablerIcons.bookFilled),
    ),
    AppScreenData(
      BookshelfScreen(
        onBrowse: () => _onItemTapped(0),
        isActive: () => _selectedIndex == 1,
      ),
      '书架',
      const Icon(TablerIcons.library),
      const Icon(TablerIcons.libraryFilled),
    ),
  ];

  @override
  void initState() {
    super.initState();
    versionEvent.subscribe(_versionSub);
    offlineDownloads.addListener(_onOfflineChanged);
    _onOfflineChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(webDavSyncAuto(context));
      // Opening Downloads retries initialization if storage is temporarily unavailable.
      offlineDownloads.init().ignore();
      versionPop(context);
    });
  }

  @override
  void dispose() {
    versionEvent.unsubscribe(_versionSub);
    offlineDownloads.removeListener(_onOfflineChanged);
    _pageController.dispose();
    super.dispose();
  }

  _versionSub(_) {
    if (mounted) versionPop(context);
  }

  var _selectedIndex = 0;
  late final _pageController = PageController(initialPage: 0);

  void _onItemTapped(int index) {
    setState(() {
      _selectedIndex = index;
    });
    _pageController.jumpToPage(index);
  }

  @override
  Widget build(BuildContext context) {
    return ComicFloatingSearchBarScreen(
      onQuery: (value) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) {
              return ComicSearchScreen(initKeywords: value);
            },
          ),
        );
      },
      controller: _searchBarController,
      child: Scaffold(
        body: PageView(
          physics: const NeverScrollableScrollPhysics(),
          allowImplicitScrolling: false,
          controller: _pageController,
          onPageChanged: (index) {
            setState(() {
              _selectedIndex = index;
            });
          },
          children: _screens.map((e) => e.screen).toList(),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _selectedIndex,
          onDestinationSelected: _onItemTapped,
          destinations: _screens
              .map(
                (e) => NavigationDestination(
                  icon: e.icon,
                  selectedIcon: e.activeIcon,
                  label: e.title,
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class AppScreenData {
  final Widget screen;
  final String title;
  final Widget icon;
  final Widget activeIcon;

  const AppScreenData(this.screen, this.title, this.icon, this.activeIcon);
}

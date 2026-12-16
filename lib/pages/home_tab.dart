import 'package:flutter/foundation.dart';

enum HomeTab {
  settings,
  notifications,
  dashboard,
  bus,
  freeLabs,
  calendar,
  profile,
  studentSchedule,
  examSchedule,
  seatStatus,
  degreeProgress,
  alarms,
  friendSchedule,
  campusPrinter,
  devs,
  personalSchedules,
  libSync,
  dspace,
  materials,
  wishlist,
  chat,
}

class HomeTabRegistry {
  HomeTabRegistry._();

  static final Map<HomeTab, ({bool Function() back, bool Function() nested})>
  _backHandlers = {};

  static final ValueNotifier<HomeTab> activeTab = ValueNotifier<HomeTab>(
    HomeTab.settings,
  );

  static void setActive(HomeTab tab) {
    if (activeTab.value == tab) return;
    activeTab.value = tab;
  }

  static void registerBackHandler(
    HomeTab tab,
    bool Function() handler, {
    required bool Function() nested,
  }) {
    _backHandlers[tab] = (back: handler, nested: nested);
  }

  static void unregisterBackHandler(HomeTab tab, bool Function() handler) {
    if (_backHandlers[tab]?.back == handler) {
      _backHandlers.remove(tab);
    }
  }

  static bool handleBack(HomeTab tab) => _backHandlers[tab]?.back() ?? false;

  static bool isNested(HomeTab tab) => _backHandlers[tab]?.nested() ?? false;
}

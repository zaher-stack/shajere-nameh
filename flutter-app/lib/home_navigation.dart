/// The stable order of the app's bottom-navigation tabs.
enum HomeTab { home, chat, search, tree, more }

/// Typed destination for the home-screen family-search shortcut.
void Function() familySearchAction(void Function(HomeTab) selectTab) =>
    () => selectTab(HomeTab.search);

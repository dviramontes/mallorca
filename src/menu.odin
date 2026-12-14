package main

import ObjC "core:sys/darwin/ObjectiveC"
import NS "vendor:darwin/AppKit"

// Install after karl2d creates the application menu.
//
// macOS routes close, minimize and window tiling through menu items. The
// default menu supplies only Quit.
setup_menu_bar :: proc() {
	app := NS.Application.sharedApplication()
	menu_bar := app->mainMenu()
	if menu_bar == nil {
		return
	}

	file_item := menu_bar->insertItemWithTitle(NS.AT("File"), nil, NS.AT(""), 1)
	file_menu := NS.Menu.alloc()->initWithTitle(NS.AT("File"))
	file_menu->addItemWithTitle(
		NS.AT("Close Window"),
		ObjC.sel_registerName("performClose:"),
		NS.AT("w"),
	)
	file_item->setSubmenu(file_menu)

	window_item := menu_bar->insertItemWithTitle(NS.AT("Window"), nil, NS.AT(""), 2)
	window_menu := NS.Menu.alloc()->initWithTitle(NS.AT("Window"))
	window_menu->addItemWithTitle(
		NS.AT("Minimize"),
		ObjC.sel_registerName("performMiniaturize:"),
		NS.AT("m"),
	)
	window_menu->addItemWithTitle(NS.AT("Zoom"), ObjC.sel_registerName("performZoom:"), NS.AT(""))
	full_screen_item := window_menu->addItemWithTitle(
		NS.AT("Enter Full Screen"),
		ObjC.sel_registerName("toggleFullScreen:"),
		NS.AT("f"),
	)
	full_screen_item->setKeyEquivalentModifierMask({.Command, .Control})
	window_item->setSubmenu(window_menu)

	// Registering the Window menu with AppKit (rather than just parenting it
	// under the menu bar) is what makes it list open windows and, on modern
	// macOS, gain the standard tiling/resize shortcuts.
	app->setWindowsMenu(window_menu)
}

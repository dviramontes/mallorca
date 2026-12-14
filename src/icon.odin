package main

import NS "vendor:darwin/AppKit"

// The icon bin/Mallorca.app ships in Contents/Resources, embedded so a bare
// bin/mallorca — run outside the bundle — gets the island in the Dock too.
// Inside the bundle AppKit already reads it via CFBundleIconFile; setting the
// same image again there is a no-op.
ICON_DATA :: #load("../assets/mallorca.icns")

// Must run after karl2d has created the NSApplication.
set_dock_icon :: proc() {
	data := NS.Data.alloc()->initWithBytes(raw_data(ICON_DATA), NS.UInteger(len(ICON_DATA)))
	defer data->release()

	img := NS.Image.alloc()->initWithData(data)
	if img == nil {
		return
	}
	defer img->release()

	NS.Application.sharedApplication()->setApplicationIconImage(img)
}

package main

import NS "vendor:darwin/AppKit"

ICON_DATA :: #load("../assets/mallorca.icns")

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

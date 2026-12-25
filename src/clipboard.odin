#+build darwin
package main

import "core:strings"
import NS "vendor:darwin/AppKit"

system_clipboard_read :: proc(allocator := context.allocator) -> (text: string, ok: bool) {
	pb := NS.Pasteboard.generalPasteboard()
	if pb == nil {
		return "", false
	}
	ns := pb->stringForType(NS.PasteboardTypeString)
	if ns == nil {
		return "", false
	}
	s := ns->odinString()
	if len(s) == 0 {
		return "", false
	}
	return strings.clone(s, allocator), true
}

system_clipboard_write :: proc(text: string) {
	pb := NS.Pasteboard.generalPasteboard()
	if pb == nil {
		return
	}
	pb->clearContents()
	ns := NS.String.alloc()->initWithOdinString(text)
	defer ns->release()
	pb->setString(ns, NS.PasteboardTypeString)
}

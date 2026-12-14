// UTF-8 access to the macOS general pasteboard.
#+build darwin
package main

import "core:strings"
import NS "vendor:darwin/AppKit"

// Read the general pasteboard as UTF-8 text. Returns ("", false) when it holds
// no string. The result is cloned into `allocator`; the caller owns it.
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

// Best-effort replacement of the pasteboard text.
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

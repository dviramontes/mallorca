// macOS system pasteboard access, so copy/paste round-trips through the OS
// clipboard: a block copied inside mallorca can be pasted elsewhere, and an
// Orca pattern copied from anywhere (editor, terminal, web) pastes into the
// grid.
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

// Replace the general pasteboard's contents with `text`. Best-effort: a failed
// clear/set just leaves the internal clipboard as the source of truth.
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

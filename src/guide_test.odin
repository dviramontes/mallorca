#+build darwin
package main

import "core:testing"

@(test)
test_guide_fits_every_window :: proc(t: ^testing.T) {
	entry_em, header_em: f32
	for entry in OPERATOR_OVERVIEW {
		entry_em = max(entry_em, GUIDE_TEXT_X_EM + f32(len(entry.text)) * ADVANCE_EM)
	}
	header_em = 30
	count := len(OPERATOR_OVERVIEW)

	for w := f32(40); w <= 4000; w += 45 {
		for h := f32(40); h <= 2500; h += 45 {
			g := guide_layout(w, h, entry_em, header_em, count)
			testing.expect(t, g.font_size > 0)
			testing.expect(t, g.columns * g.rows >= count)
			slack := f32(0.01) * g.font_size + 0.01
			right := g.padding + f32(g.columns - 1) * g.column_w + entry_em * g.font_size
			bottom :=
				g.padding +
				g.font_size * (GUIDE_HEADER_EM * GUIDE_HEADER_LINE + f32(g.rows) * GUIDE_LINE_EM)
			testing.expect(t, right <= w - g.padding + slack)
			testing.expect(t, bottom <= h - g.padding + slack)
			testing.expect(t, header_em * g.font_size <= w - g.padding * 2 + slack)
			testing.expect(t, g.column_w >= entry_em * g.font_size - slack)
		}
	}
}

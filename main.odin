package main

import "ui"

main :: proc() {
	app := ui.init()
	defer ui.destroy(&app)

	for !ui.should_close() {
		ui.update(&app)
		ui.draw(&app)
	}
}

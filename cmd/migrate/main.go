package main

import (
	"log"

	"septimio/internal/db"
)

func main() {
	gdb := db.MustOpen()
	if err := db.AutoMigrate(gdb); err != nil {
		log.Fatal(err)
	}
	log.Println("migrations applied")
}

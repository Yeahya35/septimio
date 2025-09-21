package main

import (
	"log"

	"github.com/gin-gonic/gin"

	"septimio/internal/db"
	"septimio/internal/repository"
	"septimio/internal/router"
	"septimio/internal/service"
)

func main() {
	gdb := db.MustOpen()

	// Run automigrations
	if err := db.AutoMigrate(gdb); err != nil {
		log.Fatalf("migrate error: %v", err)
	}

	// Wire repos & services
	userRepo := repository.NewUserRepository(gdb)
	userSvc := service.NewUserService(gdb, userRepo)

	// Router
	r := gin.Default()
	router.Register(r, userSvc)

	log.Println("listening :8080")
	if err := r.Run(":8080"); err != nil {
		log.Fatal(err)
	}
}
